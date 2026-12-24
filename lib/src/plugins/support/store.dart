import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'post.dart';

/// Eine Meldung an die Begleitung einer Gruppe.
class Report {
  const Report(this.signal, this.board, this.card, this.reason);

  final PluginSignal signal;
  final PluginBoard board;

  /// `null`: schon entfernt oder nicht geladen.
  final PluginCard? card;
  final String reason;
}

class SupportStore extends AreaStore {
  SupportStore(super.host) {
    _signals = host.signals().listen((all) {
      _all = all;
      notifyListeners();
    }, onError: (Object _) {});
  }

  static final slot = StoreSlot(SupportStore.new);
  static SupportStore of(PluginHost host) => slot.of(host);

  late final StreamSubscription<List<PluginSignal>> _signals;
  List<PluginSignal> _all = const [];

  /// Je Gruppe der Name, unter dem man dort schreibt.
  final aliases = <String, String>{};
  HelpCountry country = HelpCountry.de;
  String? _group;

  /// Beiträge, bei denen man „Ich denke an dich“ schon gesendet hat.
  final _near = <String>{};

  // Eigene Karten werden nie erneuert: Wer neu dazukommt, soll nicht lesen, was
  // die Gruppe sich vorher anvertraut hat.

  @override
  Duration get life => const Duration(days: 90);

  @override
  Future<void> restore() async {
    if (await host.read('aliases') case final Map<String, dynamic> all) {
      aliases.addAll({
        for (final MapEntry(:key, :value) in all.entries)
          if (value is String) key: value,
      });
    }
    country =
        {'country': await host.read('country')}
            .pick('country', HelpCountry.values) ??
        country;
    if (await host.read('near') case final List<dynamic> all) {
      _near.addAll(all.whereType<String>());
    }
  }

  @override
  void dispose() {
    unawaited(_signals.cancel());
    super.dispose();
  }

  /// Die gerade gezeigte Gruppe. Gruppen werden nie vermischt.
  PluginBoard? get group => board(_group) ?? boards.firstOrNull;

  void show(String boardId) {
    _group = boardId;
    notifyListeners();
  }

  /// Offen lesbare Gruppen legt Simul nicht an. Kommt so eine von anderswo,
  /// schreibt man dort nichts.
  bool canWrite(PluginBoard board) => board.access != BoardAccess.open;

  bool isCarer(PluginBoard board, String userId) =>
      Carer.of(board)?.people.contains(userId) ?? false;

  List<Entry<Post>> posts(String boardId) => [
    for (final post in entries(postKind, Post.of))
      if (post.boardId == boardId) post,
  ];

  /// Antworten in der Reihenfolge, in der sie kamen.
  List<Entry<Reply>> replies(Entry<Post> post) => [
    for (final reply in entries(replyKind, Reply.of).reversed)
      if (reply.boardId == post.boardId && reply.value.post == post.id) reply,
  ];

  /// Der Name, mit Kennzeichen, falls sich in der Gruppe noch jemand so nennt.
  String nameOf(String boardId, String userId, String alias) {
    final same = alias.toLowerCase();
    final others = [
      for (final post in entries(postKind, Post.of))
        if (post.boardId == boardId) (post.sender.id, post.value.alias),
      for (final reply in entries(replyKind, Reply.of))
        if (reply.boardId == boardId) (reply.sender.id, reply.value.alias),
    ];
    final clash = others.any(
      (o) => o.$1 != userId && o.$2.toLowerCase() == same,
    );
    return clash ? '$alias (${markOf(userId)})' : alias;
  }

  Future<void> setAlias(String boardId, String alias) {
    aliases[boardId] = alias;
    notifyListeners();
    return host.write('aliases', aliases);
  }

  Future<void> setCountry(HelpCountry value) {
    country = value;
    notifyListeners();
    return host.write('country', value.name);
  }

  // Schreiben. Der Klartext der Karte bleibt allgemein, damit andere Clients
  // und Vorschauen nichts verraten.

  Future<void> write(String boardId, Post post) =>
      publish(boardId, postKind, post.toData(), text: 'Neuer Beitrag');

  Future<void> change(Entry<Post> entry, Post post) =>
      revise(entry, post.toData(), text: 'Neuer Beitrag');

  Future<void> answer(Entry<Post> post, String text) =>
      publish(post.boardId, replyKind, {
        'alias': aliases[post.boardId],
        'text': text,
        'post': post.key,
        'owner': post.sender.id,
      }, text: 'Neue Antwort');

  /// Entfernt alles Eigene aus einer Gruppe, auch was Simul nicht mehr zeigt.
  Future<int> removeMine(String boardId) async {
    // Endet auch, wenn der Server nichts mehr liefert.
    for (var before = -1; hasOlder && cards.length != before;) {
      before = cards.length;
      await loadOlder();
    }
    await settled(boardId);
    final own = cards.where((c) => c.isOwn && c.roomId == boardId).toList();
    for (final card in own) {
      await host.remove(boardId, card.id);
    }
    return own.length;
  }

  // Zeichen.

  bool wasNear(Entry<Post> post) => _near.contains(post.id);

  Future<void> beNear(Entry<Post> post) async {
    await host.sendSignal(post.sender.id, nearSignal, {'post': post.key});
    _near.add(post.id);
    notifyListeners();
    await host.write('near', _near.toList());
  }

  /// Ob jemand an einen eigenen Beitrag gedacht hat. Wie viele es sind, zeigt
  /// Simul nicht.
  bool someoneNear(Entry<Post> post) =>
      post.isOwn &&
      _all.any(
        (s) => s.kind == nearSignal && s.data.text('post', 40) == post.key,
      );

  /// Sendet eine Meldung an die Begleitung, sonst an den Betreiber des Servers.
  Future<void> report(PluginCard card, String reason) async {
    // Kurz nach dem Start ist der Träger noch unbekannt. Ohne zu warten ginge
    // die Meldung an ihm vorbei.
    for (var i = 0; i < 50; i++) {
      final group = board(card.roomId);
      if (group == null || Carer.isKnown(group) || isClosed) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final group = board(card.roomId);
    final people = group == null ? null : Carer.of(group)?.people;
    // Wer sich über die Begleitung beschwert, darf nicht bei ihr landen.
    if (people == null || people.isEmpty || people.contains(card.sender.id)) {
      return host.report(card.roomId, card.id, reason);
    }
    for (final person in people) {
      await host.sendSignal(person, reportSignal, {
        'board': card.roomId,
        'card': card.id,
        'reason': reason,
      });
    }
  }

  /// Meldungen aus Gruppen, die man begleitet.
  List<Report> get reports => [
    for (final signal in _all)
      if (signal.kind == reportSignal)
        if (board(signal.data.text('board', 255)) case final group?
            when group.canModerate)
          Report(
            signal,
            group,
            cards
                .where(
                  (c) =>
                      c.roomId == group.id &&
                      c.id == signal.data.text('card', 255),
                )
                .firstOrNull,
            signal.data.text('reason', 500),
          ),
  ];

  Future<String> writeTo(Entry<Post> post, String text) => host.startChat(
    post.sender.id,
    first: CardDraft(
      kind: helloKind,
      data: {'v': 1, 'alias': aliases[post.boardId] ?? '', 'text': text},
      text: text,
    ),
  );
}
