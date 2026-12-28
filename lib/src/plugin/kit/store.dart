import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api.dart';
import 'data.dart';

/// Ein Eintrag auf einer Tafel: die Karte und das, was das Plugin in ihr liest.
class Entry<T> {
  const Entry(this.card, this.key, this.value, this.since);

  final PluginCard card;

  /// Kennung, die beim Erneuern bleibt. Sie gilt nur mit dem Absender.
  final String key;
  final T value;

  /// Seit wann es den Eintrag gibt, auch wenn er zwischendurch erneuert wurde.
  final DateTime since;

  PluginUser get sender => card.sender;
  bool get isOwn => card.isOwn;
  String get boardId => card.roomId;

  /// Eindeutig über alle Absender.
  String get id => entryId(sender.id, key);
}

String entryId(String owner, String key) => '$owner $key';

/// Was die Seiten eines Bereichs gemeinsam brauchen: Tafeln, ihre Karten und die
/// Gespräche. Lädt nach, übergeht Abgelaufenes und stellt eigene Einträge auf
/// verschlüsselten Tafeln neu ein, wenn jemand dazugekommen ist.
///
/// Ein Plugin leitet hiervon ab und hält je Host ein Objekt mit [StoreSlot].
abstract class AreaStore extends ChangeNotifier {
  AreaStore(this.host) {
    _subscriptions.add(host.boards().listen(_onBoards, onError: _onError));
    if (watchesChats) {
      _subscriptions.add(
        host.chats().listen((chats) {
          this.chats = chats;
          notifyListeners();
        }, onError: (Object _) {}),
      );
    }
    unawaited(_restore());
  }

  final PluginHost host;

  /// Betretene Tafeln.
  List<PluginBoard> boards = const [];

  /// Tafeln, auf die jemand eingeladen hat.
  List<PluginBoard> invitations = const [];
  List<PluginChat> chats = const [];

  /// Ob die Tafeln schon gemeldet wurden.
  bool ready = false;

  /// Ob die Ablage gelesen ist.
  bool restored = false;

  /// Ob das auch gelang.
  bool _isRead = false;
  Timer? _again;
  Duration _retry = const Duration(seconds: 2);
  String? error;

  final _subscriptions = <StreamSubscription<Object?>>[];
  final _cards = <String, List<PluginCard>>{};
  final _watching = <String, StreamSubscription<List<PluginCard>>>{};
  final _complete = <String>{};
  final _loading = <String>{};
  int _filling = 0;
  final _found = <String, List<Entry<Object?>>>{};
  bool _closed = false;

  /// Je Tafel: wie viele Mitglieder den Stand der eigenen Karten lesen können.
  final _shared = <String, ({int members, int at})>{};
  final _later = <String, Timer>{};
  final _renewing = <String, Future<void>>{};

  /// So viele Abschnitte lädt eine Tafel von selbst nach.
  int get maxLoads => 15;

  /// Älteres wird nicht geladen und nicht gezeigt.
  Duration get life => const Duration(days: 60);

  bool get watchesChats => true;

  DateTime get now => DateTime.now();

  /// Ob eine Tafel hierher gehört. Ein Plugin mit mehreren Stores teilt seine
  /// Tafeln so unter ihnen auf.
  bool takes(PluginBoard board) => true;

  /// Steht vor allen Einträgen in der Ablage, damit sich mehrere Stores eines
  /// Plugins nicht in die Quere kommen.
  String get shelf => '';

  @protected
  Future<Object?> readKept(String key) => host.read('$shelf$key');

  @protected
  Future<void> writeKept(String key, Object? value) =>
      host.write('$shelf$key', value);

  /// Liest die Ablage des Plugins.
  @protected
  Future<void> restore() async {}

  /// Ob eine eigene Karte für neue Mitglieder noch einmal gesendet werden soll.
  @protected
  bool keepsAlive(PluginCard card) => false;

  /// Nach jeder Änderung, etwa um etwas zu melden.
  @protected
  void changed() {}

  bool get isClosed => _closed;
  bool get isLoading => _loading.isNotEmpty;

  /// Ob eine Tafel noch von selbst nachlädt. Erst danach ist vollständig, was
  /// innerhalb von [life] liegt.
  bool get isFilling => !ready || _filling > 0;

  /// Ob es auf einer Tafel noch Älteres gibt.
  bool get hasOlder => boards.any((b) => !_complete.contains(b.id));

  Iterable<PluginCard> get cards => _cards.values.expand((c) => c);

  PluginBoard? board(String? id) => boards.where((b) => b.id == id).firstOrNull;

  /// Ob man fremde Karten dort entfernen darf.
  bool moderates(String boardId) => board(boardId)?.canModerate ?? false;

  @override
  void notifyListeners() {
    if (_closed) return;
    _found.clear();
    super.notifyListeners();
    changed();
  }

  @override
  void dispose() {
    _closed = true;
    _again?.cancel();
    for (final subscription in [..._subscriptions, ..._watching.values]) {
      unawaited(subscription.cancel());
    }
    for (final timer in _later.values) {
      timer.cancel();
    }
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      if (await readKept('kit.shared') case final Map<dynamic, dynamic> all) {
        for (final id in all.keys.whereType<String>()) {
          final json = all.child(id);
          if ((json.whole('members'), json.whole('at')) case (
            final members?,
            final at?,
          )) {
            _shared[id] = (members: members, at: at);
          }
        }
      }
      await restore();
    } on PluginException {
      // Solange lehnt der Host das Schreiben ab, der Bestand bleibt also heil.
      // Zeigen lässt sich trotzdem schon, was auf den Tafeln steht.
      if (_closed) return;
      restored = true;
      notifyListeners();
      _again = Timer(_retry, () => unawaited(_restore()));
      _retry *= 2;
      return;
    }
    if (_closed) return;
    _isRead = true;
    restored = true;
    notifyListeners();
    _renewAll();
  }

  void _onError(Object error) {
    this.error = '$error';
    ready = true;
    notifyListeners();
  }

  void _onBoards(List<PluginBoard> all) {
    boards = [
      for (final board in all)
        if (board.joined && !board.invited && takes(board)) board,
    ];
    invitations = [
      for (final board in all)
        if (board.invited && takes(board)) board,
    ];
    ready = true;
    error = null;
    final ids = {for (final board in boards) board.id};
    for (final id in _watching.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_watching.remove(id)?.cancel());
      _cards.remove(id);
      _complete.remove(id);
      _later.remove(id)?.cancel();
    }
    for (final id in ids) {
      if (_watching.containsKey(id)) continue;
      _watching[id] = host.cards(id).listen((cards) {
        _cards[id] = cards;
        notifyListeners();
        _renewAll();
      }, onError: _onError);
      unawaited(_fill(id));
    }
    notifyListeners();
    _renewAll();
  }

  Future<void> _fill(String id) async {
    _filling++;
    try {
      await _fillUp(id);
    } finally {
      _filling--;
      notifyListeners();
    }
  }

  Future<void> _fillUp(String id) async {
    for (var i = 0; i < maxLoads && !_closed; i++) {
      final oldest = _cards[id]?.firstOrNull;
      if (oldest != null && now.difference(oldest.at) > life) {
        _complete.add(id);
        notifyListeners();
        return;
      }
      if (!await _load(id)) return;
    }
  }

  /// `false`: Der Anfang ist erreicht oder es ging nicht.
  Future<bool> _load(String id) async {
    if (_complete.contains(id) || !_loading.add(id)) return false;
    notifyListeners();
    try {
      if (await host.loadOlder(id)) _complete.add(id);
      return !_complete.contains(id);
    } on PluginException {
      return false;
    } finally {
      _loading.remove(id);
      notifyListeners();
    }
  }

  Future<void> loadOlder() =>
      Future.wait([for (final board in boards) _load(board.id)]);

  /// Alle Einträge der Art [kind], jeder einmal in seiner jüngsten Fassung, das
  /// Neueste zuerst. Was [parse] nicht lesen kann, fehlt.
  List<Entry<T>> entries<T extends Object>(
    String kind,
    T? Function(PluginCard card) parse,
  ) => (_found[kind] ??= _collect<T>(kind, parse)) as List<Entry<T>>;

  List<Entry<T>> _collect<T extends Object>(
    String kind,
    T? Function(PluginCard card) parse,
  ) {
    final newest = <String, PluginCard>{};
    final oldest = now.subtract(life);
    for (final card in cards) {
      if (card.kind != kind || card.at.isBefore(oldest)) continue;
      final key = card.data.text('key', keyLength);
      if (key.isEmpty) continue;
      final id = entryId(card.sender.id, key);
      final known = newest[id];
      // Kommt beides im selben Augenblick, gilt das spätere.
      if (known == null || !known.at.isAfter(card.at)) newest[id] = card;
    }
    return [
      for (final card in newest.values)
        if (parse(card) case final value?)
          Entry(card, card.data.text('key', keyLength), value, _since(card)),
    ]..sort((a, b) => b.since.compareTo(a.since));
  }

  /// Der Absender nennt den Beginn selbst. In der Zukunft liegt er nie, und
  /// älter als [life] auch nicht.
  DateTime _since(PluginCard card) {
    final said = card.data.time('since');
    if (said == null || said.isAfter(card.at)) return card.at;
    return said;
  }

  // Schreiben.

  /// Stellt etwas Neues ein und liefert dessen Kennung.
  Future<String> publish(
    String boardId,
    String kind,
    Map<String, dynamic> data, {
    required String text,
    List<CardImage> images = const [],
    String? key,
  }) async {
    final id = key ?? newKey();
    // Älteres, das noch erneuert werden muss, bleibt sonst für Neue unlesbar.
    if (_live(boardId).isEmpty) _remember(boardId);
    await host.post(
      boardId,
      CardDraft(
        kind: kind,
        data: {'v': 1, ...data, 'key': id, 'since': now.millisecondsSinceEpoch},
        text: text,
        images: images,
      ),
    );
    return id;
  }

  /// Ändert einen eigenen Eintrag.
  Future<void> revise(
    Entry<Object> entry,
    Map<String, dynamic> data, {
    required String text,
    List<CardImage>? images,
  }) async {
    await settled(entry.boardId);
    final card = _versions(entry.card).lastOrNull ?? entry.card;
    await host.edit(
      entry.boardId,
      card.id,
      CardDraft(
        kind: card.kind,
        data: {
          'v': 1,
          ...data,
          'key': entry.key,
          'since': entry.since.millisecondsSinceEpoch,
        },
        text: text,
        images: images ?? card.images,
      ),
    );
  }

  /// Stellt einen eigenen Eintrag neu ein. Er steht wieder oben, seine Kennung
  /// bleibt.
  Future<void> repost(
    Entry<Object> entry,
    Map<String, dynamic> data, {
    required String text,
    List<CardImage>? images,
  }) async {
    final (board, kind, key) = (entry.boardId, entry.card.kind, entry.key);
    await _alone(board, () async {
      final old = _versions(entry.card);
      await replacing(
        board,
        kind,
        key,
        () => publish(
          board,
          kind,
          data,
          text: text,
          images: images ?? entry.card.images,
          key: key,
        ),
      );
      for (final card in old) {
        await host.remove(board, card.id);
      }
    });
  }

  /// Führt [work] aus, während [settled] für diese Tafel wartet.
  Future<void> _alone(String boardId, Future<void> Function() work) async {
    while (_renewing.containsKey(boardId)) {
      await _renewing[boardId];
    }
    final done = Completer<void>();
    _renewing[boardId] = done.future;
    try {
      await work();
    } finally {
      _renewing.remove(boardId);
      done.complete();
    }
  }

  Future<void> removeEntry(Entry<Object> entry) => removeCard(entry.card);

  /// Entfernt eine Karte, eine eigene in allen Fassungen.
  Future<void> removeCard(PluginCard card) async {
    await settled(card.roomId);
    final ids = {
      if (cards.any((c) => c.id == card.id)) card.id,
      for (final version in _versions(card)) version.id,
    };
    for (final id in ids) {
      await host.remove(card.roomId, id);
    }
  }

  /// Entfernt alles Eigene von einer Tafel, auch was noch nicht geladen ist.
  /// Danach kann man sie verlassen, ohne dass etwas zurückbleibt.
  Future<void> removeOwn(String boardId) async {
    await settled(boardId);
    while (!await host.loadOlder(boardId)) {
      if (_closed) return;
    }
    // Was gerade geladen wurde, kommt erst mit der nächsten Meldung an.
    final all = await latest(boardId);
    for (final card in all) {
      if (card.isOwn) await host.remove(boardId, card.id);
    }
  }

  /// Alle geladenen Karten, wie der Kern sie gerade kennt. Endet der Bereich
  /// währenddessen, gilt das nicht als leere Tafel.
  @protected
  Future<List<PluginCard>> latest(String boardId) async {
    if (!_closed) {
      await for (final all in host.cards(boardId)) {
        return all;
      }
    }
    throw const PluginException('Der Bereich wurde gerade geschlossen.');
  }

  /// Wartet, bis eine Tafel nicht mehr erneuert wird. Sonst käme zurück, was
  /// gerade entfernt oder geändert wurde.
  Future<void> settled(String boardId) async => _renewing[boardId];

  /// Alle Fassungen einer eigenen Karte, die jüngste zuletzt.
  List<PluginCard> _versions(PluginCard card) => card.isOwn
      ? ownVersions(card.roomId, card.kind, card.data.text('key', keyLength))
      : const [];

  @protected
  List<PluginCard> ownVersions(String boardId, String kind, String key) => [
    if (key.isNotEmpty)
      for (final c in _cards[boardId] ?? const <PluginCard>[])
        if (c.isOwn &&
            !c.pending &&
            c.kind == kind &&
            c.data.text('key', keyLength) == key)
          c,
  ];

  /// Sendet über [send] eine neue Fassung und wartet kurz, bis sie hier
  /// angekommen ist. Erst dann lässt sie sich wieder entfernen.
  @protected
  Future<void> replacing(
    String boardId,
    String kind,
    String key,
    Future<void> Function() send,
  ) async {
    final known = {for (final c in ownVersions(boardId, kind, key)) c.id};
    await send();
    for (var i = 0; i < 50 && !_closed; i++) {
      final now = ownVersions(boardId, kind, key);
      if (now.any((c) => !known.contains(c.id))) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  // Erneuern. Auf verschlüsselten Tafeln lesen neue Mitglieder nur, was nach
  // ihrem Beitritt kommt.

  void _remember(String boardId) {
    final board = this.board(boardId);
    if (board == null) return;
    _shared[boardId] = (members: board.members, at: now.millisecondsSinceEpoch);
    unawaited(_writeShared());
  }

  Future<void> _writeShared() async {
    try {
      await writeKept('kit.shared', {
        for (final MapEntry(:key, :value) in _shared.entries)
          key: {'members': value.members, 'at': value.at},
      });
    } on PluginException {
      // Dann wird schlimmstenfalls einmal zu oft erneuert.
    }
  }

  void _renewAll() {
    if (!_isRead || _closed) return;
    for (final board in boards) {
      if (board.access == BoardAccess.open) continue;
      final own = _live(board.id);
      if (own.isEmpty) continue;
      final known = _shared[board.id];
      if (known == null) {
        // Etwa nach einer neuen Anmeldung: Ab hier zählen.
        _remember(board.id);
        continue;
      }
      if (board.members <= known.members) {
        if (board.members < known.members) {
          _shared[board.id] = (members: board.members, at: known.at);
        }
        continue;
      }
      // An großen Tafeln kommen ständig Leute dazu, deshalb dort gesammelt.
      final wait =
          switch (board.members) {
            < 50 => const Duration(minutes: 1),
            < 500 => const Duration(hours: 1),
            _ => const Duration(hours: 6),
          } -
          now.difference(DateTime.fromMillisecondsSinceEpoch(known.at));
      if (wait <= Duration.zero) {
        unawaited(renew(board.id));
      } else {
        _later[board.id] ??= Timer(wait, () {
          _later.remove(board.id);
          _renewAll();
        });
      }
    }
  }

  List<PluginCard> _live(String boardId) {
    final newest = <String, PluginCard>{};
    for (final card in _cards[boardId] ?? const <PluginCard>[]) {
      if (!card.isOwn || card.pending || !keepsAlive(card)) continue;
      newest['${card.kind} ${card.data.text('key', keyLength)}'] = card;
    }
    return newest.values.toList();
  }

  /// Sendet die eigenen lebenden Karten einer Tafel noch einmal und entfernt die
  /// alten Fassungen.
  @visibleForTesting
  Future<void> renew(String boardId) async {
    if (_renewing.containsKey(boardId)) return;
    await _alone(boardId, () => _renew(boardId));
  }

  Future<void> _renew(String boardId) async {
    try {
      final own = _live(boardId);
      _remember(boardId);
      for (final card in own) {
        if (_closed) return;
        // Auch Fassungen, die ein früherer Abbruch stehen ließ.
        final old = {card.id, for (final c in _versions(card)) c.id};
        await replacing(
          boardId,
          card.kind,
          card.data.text('key', keyLength),
          () => host.post(
            boardId,
            CardDraft(
              kind: card.kind,
              data: {
                ...card.data,
                'since': _since(card).millisecondsSinceEpoch,
              },
              text: card.text,
              images: card.images,
            ),
          ),
        );
        for (final id in old) {
          await host.remove(boardId, id);
        }
      }
    } on PluginException {
      // Der nächste Beitritt versucht es wieder.
    }
  }
}

/// Hält je [PluginHost] ein Objekt, von Einschalten bis Ausschalten.
class StoreSlot<T extends AreaStore> {
  StoreSlot(this._create);

  final T Function(PluginHost host) _create;
  final _stores = Expando<T>();

  T of(PluginHost host) => _stores[host] ??= _create(host);

  void close(PluginHost host) {
    _stores[host]?.dispose();
    _stores[host] = null;
  }
}
