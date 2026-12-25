import 'dart:async';
import 'dart:convert';

import 'package:messenger/src/core/messenger_core.dart';

/// Der Teil der Kern-Attrappe für gemeinsame Karten und offene Türen. Er kennt
/// eine Uhr, damit Tests die Zeit vorstellen können.
mixin FakeTogether implements MessengerCore {
  DateTime Function() clock = DateTime.now;

  /// Gestellte Karten als (Raum, Karte, Text für andere Clients).
  final List<(String, TogetherInfo, String)> started = [];

  /// Karten je Ereignis, wie sie nach dem Öffnen aussehen.
  final Map<String, TogetherInfo> cardsByEvent = {};
  final Map<String, List<MoveInfo>> moves = {};

  /// Wer eine Meldung bekommen sollte, mit ihrem Text.
  final List<(List<String>, String)> moveNotes = [];
  final _moveUpdates = StreamController<String>.broadcast();
  List<LetterInfo> storedLetters = [];

  /// Geöffnete Türen als (Matrix-IDs, bis, Notiz).
  final List<(List<String>, DateTime, String)> openedDoors = [];
  int closedDoors = 0;
  List<String> unreached = [];
  DoorsInfo doors = const DoorsInfo(others: []);
  final _doorUpdates = StreamController<void>.broadcast();

  void setDoors(DoorsInfo value) {
    doors = value;
    _doorUpdates.add(null);
  }

  /// Ein Zug von [sender], etwa `@bert:matrix.test`.
  void addMove(String eventId, String sender, Map<String, Object?> data) {
    final list = moves.putIfAbsent(eventId, () => []);
    list.add(
      MoveInfo(
        id: 'zug-${list.length}',
        sender: sender,
        atMs: BigInt.from(clock().millisecondsSinceEpoch),
        data: jsonEncode(data),
        sent: true,
      ),
    );
    _moveUpdates.add(eventId);
  }

  bool _sealed(TogetherInfo card) =>
      (card.opensMs?.toInt() ?? 0) > clock().millisecondsSinceEpoch;

  TogetherInfo _shown(TogetherInfo card) => TogetherInfo(
    kind: card.kind,
    title: card.title,
    data: _sealed(card) ? null : card.data,
    opensMs: card.opensMs,
  );

  @override
  Future<void> startTogether(
    String roomId,
    TogetherInfo card,
    String fallback,
  ) async => started.add((roomId, card, fallback));

  @override
  Future<TogetherInfo> together(String roomId, String eventId) async =>
      _shown(cardsByEvent[eventId]!);

  @override
  Future<String> sendMove(
    String roomId,
    String eventId,
    String data, {
    List<String> notify = const [],
    String note = '',
  }) async {
    if (note.isNotEmpty) moveNotes.add((notify, note));
    addMove(
      eventId,
      '@anna:matrix.test',
      jsonDecode(data) as Map<String, Object?>,
    );
    return moves[eventId]!.last.id;
  }

  MovesInfo _movesOf(String eventId) {
    final card = cardsByEvent[eventId];
    final sealed = card != null && _sealed(card);
    return MovesInfo(
      moves: [
        for (final m in moves[eventId] ?? const <MoveInfo>[])
          MoveInfo(
            id: m.id,
            sender: m.sender,
            atMs: m.atMs,
            data: sealed ? null : m.data,
            sent: m.sent,
          ),
      ],
      complete: true,
      unreadable: 0,
    );
  }

  @override
  Stream<MovesInfo> watchMoves(String roomId, String eventId) async* {
    yield _movesOf(eventId);
    await for (final id in _moveUpdates.stream) {
      if (id == eventId) yield _movesOf(eventId);
    }
  }

  @override
  Future<List<LetterInfo>> letters() async => [
    for (final l in storedLetters)
      LetterInfo(
        roomId: l.roomId,
        eventId: l.eventId,
        sender: l.sender,
        isOwn: l.isOwn,
        sentMs: l.sentMs,
        card: _shown(l.card),
      ),
  ];

  @override
  Future<List<String>> openDoor(
    List<String> users,
    DateTime until,
    String note,
  ) async {
    openedDoors.add((users, until, note));
    setDoors(
      DoorsInfo(
        own: OwnDoorInfo(
          untilMs: BigInt.from(until.millisecondsSinceEpoch),
          note: note,
          users: users,
        ),
        others: doors.others,
      ),
    );
    return unreached;
  }

  @override
  Future<void> closeDoor() async {
    closedDoors++;
    setDoors(DoorsInfo(others: doors.others));
  }

  @override
  Stream<DoorsInfo> watchDoors() async* {
    yield doors;
    await for (final _ in _doorUpdates.stream) {
      yield doors;
    }
  }
}
