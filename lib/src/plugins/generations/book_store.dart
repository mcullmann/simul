import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'prompts.dart';
import 'store.dart';

/// Lebensbücher. Jedes ist ein eigener verschlüsselter Raum, in dem anfangs nur
/// sein Besitzer ist. So übersteht es einen Gerätewechsel, und wer mitlesen
/// soll, wird eingeladen. Nur was der Besitzer schreibt, gehört ins Buch;
/// Mitlesende können Fragen stellen.
class BookStore extends AreaStore {
  BookStore(super.host);

  static final slot = StoreSlot(BookStore.new);
  static BookStore of(PluginHost host) => slot.of(host);

  @override
  bool covers(PluginBoard board) => board.kind == bookKind;
  @override
  String get sharedKey => 'book.shared';
  @override
  bool get watchesChats => false;

  /// Ein Lebensbuch läuft nicht ab und soll ganz da sein.
  @override
  Duration get life => const Duration(days: 365 * 150);
  @override
  int get maxLoads => 200;

  @override
  bool keepsAlive(PluginCard card) =>
      card.kind == storyKind || card.kind == wishKind;

  Future<String>? _making;

  /// Eigene Bücher. Es zählt nur, wer den Raum angelegt hat: Alles andere, auch
  /// den genannten Besitzer und die Aufsicht, kann jemand anderes setzen und
  /// sich so ein Buch unterschieben, in das man dann hineinschreibt.
  ///
  /// Meist ist es eins. Zwei entstehen, wenn zwei Geräte gleichzeitig beginnen;
  /// sie werden dann wie eins gezeigt.
  List<PluginBoard> get mine => [
    for (final board in boards)
      if (board.isFounder) board,
  ];

  /// Bücher, in denen man mitliest.
  List<PluginBoard> get shared => [
    for (final board in boards)
      if (!board.isFounder) board,
  ];

  /// Wem ein Buch nach eigener Angabe gehört. Ins Buch kommt nur, was wirklich
  /// von dieser Person stammt.
  String? ownerOf(PluginBoard board) {
    if (board.isFounder) return host.me.id;
    final owner = board.data.text('owner', 255);
    return owner.isEmpty || owner == host.me.id ? null : owner;
  }

  String ownerName(PluginBoard board) {
    final owner = ownerOf(board);
    if (owner == null) return 'jemandem';
    final known = cards.where((c) => c.sender.id == owner).firstOrNull;
    return shortName(known?.sender ?? PluginUser(id: owner, name: ''));
  }

  int get readers =>
      mine.fold(0, (sum, board) => sum + (board.members - 1).clamp(0, 9999));

  /// Alle, die in den eigenen Büchern lesen oder eingeladen sind.
  List<PluginMember> get people {
    final all = <String, PluginMember>{};
    for (final member in _members.values.expand((m) => m)) {
      if (!member.isOwn) all[member.user.id] ??= member;
    }
    return all.values.toList();
  }

  final _members = <String, List<PluginMember>>{};
  final _watched = <String, StreamSubscription<List<PluginMember>>>{};

  @override
  void changed() {
    final ids = {for (final book in mine) book.id};
    for (final id in _watched.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_watched.remove(id)?.cancel());
      _members.remove(id);
    }
    for (final id in ids) {
      _watched[id] ??= host.members(id).listen((members) {
        _members[id] = members;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    for (final watch in _watched.values) {
      unawaited(watch.cancel());
    }
    super.dispose();
  }

  /// Lässt jemanden mitlesen, auch wenn er früher ausgeschlossen war: Danach
  /// hat der Besitzer gerade gefragt.
  Future<void> invite(String userId) async {
    for (final book in mine) {
      final known = _members[book.id] ?? const <PluginMember>[];
      if (known.any((m) => m.user.id == userId)) continue;
      await host.inviteToBoard(book.id, userId, pardon: true);
    }
  }

  Future<void> exclude(String userId) async {
    for (final book in mine) {
      final known = _members[book.id] ?? const <PluginMember>[];
      if (known.any((m) => m.user.id == userId)) {
        await host.excludeFromBoard(book.id, userId);
      }
    }
  }

  List<Entry<Story>> storiesIn(Iterable<PluginBoard> books) {
    final owners = {for (final book in books) book.id: ownerOf(book)};
    return [
      for (final story in entries(storyKind, Story.of))
        if (owners[story.boardId] == story.sender.id) story,
    ];
  }

  List<Entry<Story>> get stories => storiesIn(mine);

  static String? _question(PluginCard card) {
    final text = card.data.text('text', Story.maxPrompt);
    return text.isEmpty ? null : text;
  }

  /// Offene Fragen der Mitlesenden. Beantwortet ist eine, sobald im Buch etwas
  /// unter ihr steht.
  List<Entry<String>> questionsIn(Iterable<PluginBoard> books) {
    final ids = {for (final book in books) book.id};
    final told = {for (final s in storiesIn(books)) s.value.prompt};
    return [
      for (final question in entries<String>(wishKind, _question))
        if (ids.contains(question.boardId) && !told.contains(question.value))
          question,
    ];
  }

  /// Fragen aus dem Vorrat, zu denen noch nichts im Buch steht.
  List<String> open([Chapter? chapter]) {
    final told = {for (final story in stories) story.value.prompt};
    return [
      for (final prompt in chapter?.prompts ?? allPrompts)
        if (!told.contains(prompt)) prompt,
    ];
  }

  Future<void> tell(Story story) async {
    final book = await _book();
    final ready = await uploaded(host, book, story);
    await publish(
      book,
      storyKind,
      ready.toData(),
      text: ready.asBody,
      images: ready.images,
    );
  }

  Future<void> change(Entry<Story> entry, Story story) async {
    final ready = await uploaded(host, entry.boardId, story);
    await revise(
      entry,
      ready.toData(),
      text: ready.asBody,
      images: ready.images,
    );
  }

  Future<void> ask(PluginBoard book, String text) =>
      publish(book.id, wishKind, {'text': text}, text: text);

  /// Das eigene Buch. Es entsteht mit der ersten Geschichte.
  Future<String> _book() async {
    // Sonst bekäme man ein zweites, nur weil das erste noch lädt.
    if (!ready || error != null) {
      throw const PluginException(
        'Dein Lebensbuch lädt noch. Versuch es gleich noch einmal.',
      );
    }
    if (mine.firstOrNull case final book?) return book.id;
    final making = _making ??= host.createBoard(
      // Den Namen liest der Server mit.
      'Buch',
      data: {'v': 1, 'owner': host.me.id},
      access: BoardAccess.closed,
      kind: bookKind,
    );
    try {
      return await making;
    } on PluginException {
      _making = null;
      rethrow;
    }
  }

  /// Löscht das eigene Buch: erst alles darin, dann den Zugang der anderen und
  /// zuletzt den eigenen.
  Future<void> removeBook() async {
    for (final book in mine) {
      await removeOwn(book.id);
      final members = await host
          .members(book.id)
          .firstWhere(
            (_) => true,
            // Der Bereich endete gerade.
            orElse: () => throw const PluginException(
              'Dein Buch ist noch nicht ganz gelöscht. Versuch es noch einmal.',
            ),
          );
      for (final member in members) {
        if (!member.isOwn) await host.excludeFromBoard(book.id, member.user.id);
      }
      await host.leaveBoard(book.id);
    }
    _making = null;
  }

  /// Nach Abschnitten, darin nach Jahr. Was keins hat, steht am Ende.
  static List<(Chapter?, List<Entry<Story>>)> inOrder(
    List<Entry<Story>> stories,
  ) => [
    for (final chapter in <Chapter?>[...Chapter.values, null])
      if ([
            for (final story in stories)
              if (story.value.chapter == chapter) story,
          ]
          case final part when part.isNotEmpty)
        (
          chapter,
          part..sort((a, b) {
            final years = (a.value.year ?? 9999).compareTo(
              b.value.year ?? 9999,
            );
            return years != 0 ? years : a.since.compareTo(b.since);
          }),
        ),
  ];

  /// Holt die eigenen Bücher ganz, bevor sie hinausgehen. `false`: Es ging nicht
  /// alles.
  Future<bool> loadAll() async {
    try {
      for (final book in mine) {
        while (!await host.loadOlder(book.id)) {
          if (isClosed) return false;
        }
        // Was gerade geladen wurde, kommt hier erst mit der nächsten Meldung an.
        final all = await latest(book.id);
        for (var i = 0; i < 100; i++) {
          final here = {for (final card in cards) card.id};
          if (all.every((card) => here.contains(card.id))) break;
          if (i == 99 || isClosed) return false;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
      return true;
    } on PluginException {
      return false;
    }
  }

  static String asText(List<Entry<Story>> stories) => [
    for (final (chapter, part) in inOrder(stories)) ...[
      (chapter?.label ?? 'Weiteres').toUpperCase(),
      for (final story in part) story.value.asText,
    ],
  ].join('\n\n');
}
