import 'dart:async';
import 'dart:typed_data';

import 'package:messenger/src/core/messenger_core.dart';

/// Der Teil der Kern-Attrappe, den die Bereiche der Plugins benutzen.
mixin FakeAreas implements MessengerCore {
  /// Was die Suche nach Tafeln findet.
  List<BoardInfo> boards = [];
  final List<String> joinedBoards = [];

  /// Angelegte Tafeln als (Bereich, Name, Zugang, Art).
  final List<(String, String, BoardAccessInfo, String?)> createdBoards = [];
  bool boardsAreListed = true;

  /// Bereiche, deren eigenes Konto läuft, und die für eines vorgemerkten.
  final Set<String> runningAreas = {};
  final Set<String> reservedAreas = {};

  /// Was die eigenen Konten der Bereiche an Räumen haben.
  final Map<String, List<RoomInfo>> areaRooms = {};
  final areaHints = StreamController<HintInfo>.broadcast();
  final areaCalls = StreamController<IncomingCallInfo>.broadcast();

  /// Begonnene Gespräche als (Bereich, Matrix-ID, Angaben).
  final List<(String, String, String)> startedChats = [];
  AreaChatInfo areaChat = const AreaChatInfo(id: '!neu', isNew: true);

  /// Gesendete Karten als (Raum, ersetzte Nachricht, Karte, Text).
  final List<(String, String?, CardInfo, String)> cards = [];
  int uploads = 0;
  final Map<String, List<SignalInfo>> signals = {};
  final _signalUpdates = StreamController<String>.broadcast();

  /// Gesendete Zeichen als (Bereich, Matrix-ID, Art, Angaben).
  final List<(String, String, String, String)> sentSignals = [];
  final Map<(String, String), String> areaValues = {};

  /// Die Ablage lässt sich nicht lesen.
  CoreException? areaError;

  void setSignals(String area, List<SignalInfo> value) {
    signals[area] = value;
    _signalUpdates.add(area);
  }

  @override
  Future<NewBoardInfo> createBoard({
    required String area,
    String? kind,
    required BoardAccessInfo access,
    required String name,
    required String topic,
    required String about,
  }) async {
    createdBoards.add((area, name, access, kind));
    return NewBoardInfo(
      id: '!tafel',
      address: '#tafel:matrix.test',
      isListed: boardsAreListed && access != BoardAccessInfo.closed,
    );
  }

  @override
  Future<List<BoardInfo>> findBoards(
    String area,
    String query, {
    String? server,
    String? kind,
  }) async => boards;

  @override
  Future<void> joinBoard(String area, String roomId, {String? server}) async =>
      joinedBoards.add(roomId);

  /// Anfragen als (Bereich, Tafel, Text).
  final List<(String, String, String)> asked = [];

  /// Auf Anfrage umgestellte Tafeln.
  final List<String> onRequest = [];
  final List<String> restricted = [];

  @override
  Future<void> askToJoin(
    String area,
    String roomId, {
    String? server,
    required String reason,
  }) async => asked.add((area, roomId, reason));

  @override
  Future<void> requireRequest(String roomId) async => onRequest.add(roomId);

  @override
  Future<void> restrictInvites(String roomId) async => restricted.add(roomId);

  @override
  Future<AreaChatInfo> startAreaChat(
    String area,
    String userId,
    String about,
  ) async {
    startedChats.add((area, userId, about));
    return areaChat;
  }

  /// Angelegte Gruppen als (Bereich, Name, Angaben, Eingeladene).
  final List<(String, String, String, List<String>)> createdGroups = [];

  @override
  Future<String> createAreaGroup(
    String area,
    String name,
    String about,
    List<String> invite, {
    required bool membersInvite,
  }) async {
    createdGroups.add((area, name, about, invite));
    return '!gruppe';
  }

  @override
  Future<CardImageInfo> uploadCardImage(
    String roomId,
    Uint8List bytes, {
    int? width,
    int? height,
  }) async =>
      CardImageInfo(source: 'bild-${uploads++}', width: width, height: height);

  @override
  Future<Uint8List> cardImage(
    String area,
    String source, {
    required bool preview,
  }) async => throw const CoreException('Kein Bild');

  /// Hochgeladene Aufnahmen als (Raum, Inhalt).
  final List<(String, Uint8List)> uploadedSounds = [];

  /// Geladene Aufnahmen als (Bereich, Quelle).
  final List<(String, String)> loadedSounds = [];

  @override
  Future<String> uploadCardSound(String roomId, Uint8List bytes) async {
    uploadedSounds.add((roomId, bytes));
    return 'ton-${uploadedSounds.length}';
  }

  @override
  Future<Uint8List> cardSound(String area, String source) async {
    loadedSounds.add((area, source));
    return Uint8List.fromList('OggS1234'.codeUnits);
  }

  @override
  Future<void> postCard(String roomId, CardInfo card, String text) async =>
      cards.add((roomId, null, card, text));

  @override
  Future<void> editCard(
    String roomId,
    String eventId,
    CardInfo card,
    String text,
  ) async => cards.add((roomId, eventId, card, text));

  @override
  Future<void> sendSignal(
    String area,
    String userId,
    String kind,
    String data,
  ) async => sentSignals.add((area, userId, kind, data));

  @override
  Stream<List<SignalInfo>> watchSignals(String area) async* {
    yield [...?signals[area]];
    await for (final changed in _signalUpdates.stream) {
      if (changed == area) yield [...?signals[area]];
    }
  }

  @override
  Future<void> forgetSignal(String area, String id) async => setSignals(area, [
    for (final signal in signals[area] ?? const <SignalInfo>[])
      if (signal.id != id) signal,
  ]);

  @override
  Future<String?> areaValue(String area, String key) async {
    if (areaError case final error?) throw error;
    return areaValues[(area, key)];
  }

  @override
  Future<void> setAreaValue(String area, String key, String? value) async {
    if (value == null) {
      areaValues.remove((area, key));
    } else {
      areaValues[(area, key)] = value;
    }
  }

  @override
  Future<List<PlaceInfo>> places(String query) async => const [
    PlaceInfo(
      postcode: '31785',
      name: 'Hameln',
      region: 'Niedersachsen',
      country: 'DE',
      lat: 52.1,
      lon: 9.36,
    ),
  ];
}
