import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'prompts.dart';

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

  /// Wem ein Buch gehört. Bevor die Angaben geladen sind, verrät es das Recht
  /// zur Aufsicht, das nur der Besitzer hat.
  String? ownerOf(PluginBoard board) {
    final owner = board.data.text('owner', 255);
    if (owner.isNotEmpty) return owner;
    return board.canModerate ? host.me.id : null;
  }

  /// Meist eins. Zwei entstehen, wenn zwei Geräte gleichzeitig beginnen; sie
  /// werden dann wie eins gezeigt.
  List<PluginBoard> get mine => [
    for (final board in boards)
      if (ownerOf(board) == host.me.id) board,
  ];

  /// Bücher, in denen man mitliest.
  List<PluginBoard> get shared => [
    for (final board in boards)
      if (ownerOf(board) != host.me.id) board,
  ];

  int get readers =>
      mine.fold(0, (sum, board) => sum + (board.members - 1).clamp(0, 9999));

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

  Future<void> tell(Story story) async => publish(
    await _book(),
    storyKind,
    story.toData(),
    text: story.text,
    images: story.images,
  );

  Future<void> change(Entry<Story> entry, Story story) =>
      revise(entry, story.toData(), text: story.text, images: story.images);

  Future<void> ask(PluginBoard book, String text) =>
      publish(book.id, wishKind, {'text': text}, text: text);

  /// Das eigene Buch. Es entsteht mit der ersten Geschichte.
  Future<String> _book() async {
    // Sonst bekäme man ein zweites, nur weil das erste noch lädt.
    if (!ready || boards.any((b) => !b.isLoaded)) {
      throw const PluginException(
        'Dein Lebensbuch lädt noch. Versuch es gleich noch einmal.',
      );
    }
    if (mine.firstOrNull case final book?) return book.id;
    final making = _making ??= host.createBoard(
      'Lebensbuch von ${shortName(host.me)}',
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

  static String asText(List<Entry<Story>> stories) => [
    for (final (chapter, part) in inOrder(stories)) ...[
      (chapter?.label ?? 'Weiteres').toUpperCase(),
      for (final story in part) story.value.asText,
    ],
  ].join('\n\n');
}
