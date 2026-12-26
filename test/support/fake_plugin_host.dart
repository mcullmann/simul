import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/theme.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/area_color.dart';
import 'package:messenger/src/plugin/card_times.dart';
import 'package:messenger/src/skin/skin.dart';

/// Ein [PluginHost] im Speicher, für Tests eines Plugins ohne Server.
class FakePluginHost implements PluginHost {
  FakePluginHost({
    this.me = const PluginUser(id: '@anna:matrix.test', name: 'Anna'),
  });

  @override
  final PluginUser me;

  @override
  bool hasOwnAccount = false;

  /// Private Kontakte je Tafel.
  final Map<String, int> contacts = {};

  /// Was [filterRequests] zuletzt bekommen hat.
  bool Function(PluginChat request)? requestFilter;

  /// Die Uhr des Servers.
  DateTime Function() clock = () => DateTime(2026, 12, 24, 12);

  final _changes = StreamController<void>.broadcast();
  int _next = 0;

  /// Betretene Tafeln.
  List<PluginBoard> joined = [];

  /// Was die Suche zusätzlich findet.
  List<PluginBoard> listed = [];
  final Map<String, List<PluginCard>> cardsIn = {};
  List<PluginChat> chatList = [];
  List<PluginSignal> signalList = [];

  /// Gesendete Zeichen als (an, Art, Angaben).
  final List<(String, String, Map<String, dynamic>)> sentSignals = [];

  /// Gesendete Texte als (Gespräch, Text).
  final List<(String, String)> sentTexts = [];

  /// Meldungen als (Karte, Grund).
  final List<(String, String)> reports = [];
  final List<String> blocked = [];
  final Map<String, String> stored = {};

  /// Was dem Menschen gehört und nicht dem Konto des Bereichs.
  final Map<String, String> personal = {};

  /// Die Ablage lässt sich gerade nicht lesen.
  bool unreadable = false;

  /// Was die Bildauswahl liefert.
  List<NewImage> images = [];
  final List<String> openedChats = [];

  /// Meldungen über das System.
  final List<String> notes = [];

  /// Eingeladene und Ausgeschlossene als (Tafel, Matrix-ID).
  final List<(String, String)> invited = [];
  final List<(String, String)> excluded = [];

  /// Gegebene und genommene Aufsicht als (Raum, Matrix-ID, Aufsicht).
  final List<(String, String, bool)> moderators = [];

  /// Wer die Aufsicht auch weitergeben darf.
  final List<(String, String)> heirs = [];

  /// Wer in einem Raum ist. Ohne Eintrag nur das eigene Konto.
  final Map<String, List<PluginMember>> membersIn = {};

  /// Geöffnete Werkzeuge als (Gruppe, Werkzeug).
  final List<(String, GroupTool)> openedTools = [];

  /// Was [places] findet, wenn Name oder Postleitzahl so beginnt.
  List<PluginPlace> knownPlaces = const [
    PluginPlace(
      postcode: '31785',
      name: 'Hameln',
      region: 'Niedersachsen',
      country: 'DE',
      lat: 52.10,
      lon: 9.36,
    ),
    PluginPlace(
      postcode: '30159',
      name: 'Hannover',
      region: 'Niedersachsen',
      country: 'DE',
      lat: 52.37,
      lon: 9.74,
    ),
    PluginPlace(
      postcode: '80331',
      name: 'München',
      region: 'Bayern',
      country: 'DE',
      lat: 48.14,
      lon: 11.57,
    ),
  ];
  final List<String> openedSections = [];

  /// Ist dies gesetzt, scheitert jeder Aufruf, der den Server braucht.
  String? error;

  /// Ohne Netz: Karten bleiben unterwegs, Entfernen scheitert.
  bool offline = false;

  /// Das Netz ist wieder da, was unterwegs war, kommt an.
  void reconnect() {
    offline = false;
    for (final cards in cardsIn.values) {
      for (final (i, card) in cards.indexed) {
        if (!card.pending) continue;
        cards[i] = PluginCard(
          id: '\$${_next++}',
          roomId: card.roomId,
          kind: card.kind,
          data: card.data,
          text: card.text,
          images: card.images,
          sender: card.sender,
          at: clock(),
          isOwn: true,
        );
      }
    }
    changed();
  }

  /// Meldet nach direkten Änderungen an den Feldern allen Beobachtern.
  void changed() => _changes.add(null);

  /// Entscheidet je Person oder Raum, ob das Senden dorthin scheitert.
  bool Function(String to)? failing;

  void _check([String? to]) {
    if (to != null && (failing?.call(to) ?? false)) {
      throw const PluginException('Nicht erreichbar');
    }
    if (error case final message?) throw PluginException(message);
  }

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    yield* _changes.stream.map((_) => read());
  }

  /// Legt eine fremde Karte ab.
  void addCard(PluginCard card) {
    cardsIn.putIfAbsent(card.roomId, () => []).add(card);
    changed();
  }

  PluginCard _card(String roomId, CardDraft draft, {PluginCard? old}) =>
      PluginCard(
        id: old?.id ?? '\$${_next++}',
        roomId: roomId,
        kind: draft.kind,
        // Wie beim Server: Es kommt an, was sich als JSON schreiben lässt.
        data: jsonDecode(jsonEncode(draft.data)) as Map<String, dynamic>,
        text: draft.text,
        images: [
          for (final (i, image) in draft.images.indexed)
            switch (image) {
              PluginImage() => image,
              NewImage(:final width, :final height) => PluginImage(
                'bild-$i',
                width: width,
                height: height,
              ),
            },
        ],
        sender: me,
        at: old?.at ?? clock(),
        isOwn: true,
        edited: old != null,
        pending: offline,
      );

  @override
  Stream<List<PluginBoard>> boards() => _watch(() => [...joined]);

  @override
  Future<List<PluginBoard>> findBoards(
    String query, {
    String? server,
    String? kind,
  }) async {
    _check();
    final wanted = query.toLowerCase();
    return [
      for (final board in [...joined, ...listed])
        if (board.kind == kind &&
            board.access != BoardAccess.closed &&
            board.name.toLowerCase().contains(wanted))
          board,
    ];
  }

  @override
  Future<String> createBoard(
    String name, {
    String about = '',
    Map<String, dynamic> data = const {},
    BoardAccess access = BoardAccess.open,
    String? kind,
  }) async {
    _check();
    final id = '!tafel${_next++}:matrix.test';
    joined.add(
      PluginBoard(
        id: id,
        name: name,
        about: about,
        data: data,
        members: 1,
        access: access,
        kind: kind,
        canModerate: true,
        isFounder: true,
      ),
    );
    changed();
    return id;
  }

  @override
  Future<void> joinBoard(PluginBoard board) async {
    _check();
    listed.removeWhere((b) => b.id == board.id);
    joined.removeWhere((b) => b.id == board.id);
    joined.add(
      PluginBoard(
        id: board.id,
        name: board.name,
        about: board.about,
        members: board.members + 1,
        data: board.data,
        access: board.access,
        kind: board.kind,
        address: board.address,
      ),
    );
    changed();
  }

  /// Gestellte Anfragen als (Tafel, Text).
  final List<(String, String)> asked = [];

  /// Beantwortete Anfragen als (Tafel, Matrix-ID, Zusage).
  final List<(String, String, bool)> answered = [];

  /// Auf Anfrage umgestellte Tafeln.
  final List<String> onRequest = [];

  @override
  Future<void> askToJoin(PluginBoard board, {String reason = ''}) async {
    _check();
    asked.add((board.id, reason));
    _setAsked(board.id, true);
  }

  void _setAsked(String boardId, bool asked) => listed = [
    for (final b in listed)
      b.id != boardId
          ? b
          : PluginBoard(
              id: b.id,
              name: b.name,
              about: b.about,
              members: b.members,
              joined: false,
              access: b.access,
              kind: b.kind,
              asked: asked,
            ),
  ];

  @override
  Future<void> answerRequest(
    String boardId,
    String userId, {
    required bool accept,
  }) async {
    _check();
    answered.add((boardId, userId, accept));
  }

  @override
  Future<void> requireRequest(String boardId) async {
    _check();
    onRequest.add(boardId);
  }

  /// Räume, in die nur noch die Aufsicht einlädt.
  final List<String> restricted = [];

  @override
  Future<void> restrictInvites(String roomId) async {
    _check();
    restricted.add(roomId);
  }

  @override
  Future<void> leaveBoard(String boardId) async {
    _check();
    _setAsked(boardId, false);
    joined.removeWhere((b) => b.id == boardId);
    changed();
  }

  @override
  Future<void> inviteToBoard(
    String boardId,
    String userId, {
    bool pardon = false,
  }) async {
    _check();
    if (excluded.contains((boardId, userId))) {
      if (!pardon) throw const ExcludedException();
      excluded.remove((boardId, userId));
    }
    invited.add((boardId, userId));
  }

  @override
  Future<void> excludeFromBoard(String boardId, String userId) async {
    _check();
    excluded.add((boardId, userId));
  }

  @override
  Stream<List<PluginMember>> members(String roomId) => _watch(
    () => [
      ...membersIn[roomId] ??
          [PluginMember(user: me, isOwn: true, moderates: true)],
    ],
  );

  @override
  Future<int> contactsOn(String boardId) async => contacts[boardId] ?? 0;

  @override
  void filterRequests(bool Function(PluginChat request)? shows) =>
      requestFilter = shows;

  @override
  Future<void> setModerator(
    String roomId,
    String userId,
    bool moderates, {
    bool canPassOn = false,
  }) async {
    _check();
    moderators.add((roomId, userId, moderates));
    if (canPassOn) heirs.add((roomId, userId));
  }

  @override
  void notify(String text) => notes.add(text);

  /// Geplante Erinnerungen nach ihrer Kennung.
  final Map<String, (DateTime, String)> reminders = {};

  @override
  Future<void> remind(String id, DateTime at, String text) async =>
      reminders[id] = (at, text);

  @override
  Future<void> cancelReminder(String id) async => reminders.remove(id);

  @override
  Future<List<PluginPlace>> places(String query) async {
    final wanted = query.trim().toLowerCase();
    return [
      for (final place in knownPlaces)
        if (wanted.isNotEmpty &&
            (place.name.toLowerCase().startsWith(wanted) ||
                place.postcode.startsWith(wanted)))
          place,
    ];
  }

  @override
  Stream<List<PluginCard>> cards(String roomId) => _watch(() {
    // Viele Tests stellen nur eine der beiden Uhren.
    final (set, real) = (clock(), DateTime.now());
    return withPlausibleTimes([
      ...?cardsIn[roomId],
    ], set.isAfter(real) ? set : real);
  });

  @override
  Future<bool> loadOlder(String roomId) async {
    _check();
    return true;
  }

  @override
  Future<void> post(String roomId, CardDraft draft) async {
    _check(roomId);
    addCard(_card(roomId, draft));
  }

  /// Bearbeitungen, die unterwegs sind: Der Kern zeigt so lange die alte
  /// Fassung und meldet trotzdem eine Änderung. `null`: Sie kommen gleich an.
  List<CardDraft>? underway;

  @override
  Future<void> edit(String roomId, String cardId, CardDraft draft) async {
    _check();
    if (underway case final all?) {
      all.add(draft);
      Timer.run(changed);
      return;
    }
    final cards = cardsIn[roomId] ?? [];
    final index = cards.indexWhere((c) => c.id == cardId && c.isOwn);
    if (index < 0) throw const PluginException('Nachricht nicht gefunden');
    cards[index] = _card(roomId, draft, old: cards[index]);
    changed();
  }

  @override
  Future<void> remove(String roomId, String cardId) async {
    _check();
    if (offline) throw const PluginException('Keine Verbindung');
    final moderates = joined.any((b) => b.id == roomId && b.canModerate);
    cardsIn[roomId]?.removeWhere(
      (c) => c.id == cardId && (c.isOwn || moderates),
    );
    changed();
  }

  @override
  Future<void> report(String roomId, String cardId, String reason) async {
    _check();
    // Von Blockierten findet der Server nichts mehr.
    if (!(cardsIn[roomId]?.any((c) => c.id == cardId) ?? false)) {
      throw const PluginException('Nachricht nicht gefunden');
    }
    reports.add((cardId, reason));
  }

  /// Was [image] liefert. `null`: Es lässt sich nicht laden.
  Uint8List? imageBytes;

  @override
  Future<Uint8List> image(PluginImage image, {bool preview = true}) async =>
      imageBytes ?? (throw const PluginException('Kein Bild im Test'));

  @override
  Stream<List<PluginChat>> chats() => _watch(() => [...chatList]);

  @override
  Future<String> startChat(
    String userId, {
    Map<String, dynamic> about = const {},
    CardDraft? first,
  }) async {
    _check();
    final same = chatList.where(
      (c) => c.peer == userId && jsonEncode(c.about) == jsonEncode(about),
    );
    if (same.isNotEmpty) return same.first.id;
    final id = '!gespraech${_next++}:matrix.test';
    chatList.insert(
      0,
      PluginChat(
        id: id,
        name: userId,
        peer: userId,
        about: about,
        founder: me.id,
      ),
    );
    changed();
    if (first != null) await post(id, first);
    return id;
  }

  @override
  Future<String> createGroup(
    String name, {
    Map<String, dynamic> about = const {},
    List<String> invite = const [],
    bool membersInvite = false,
  }) async {
    _check();
    final id = '!gruppe${_next++}:matrix.test';
    chatList.insert(
      0,
      PluginChat(
        id: id,
        name: name,
        about: about,
        founder: me.id,
        isGroup: true,
        members: 1,
      ),
    );
    invited.addAll([for (final user in invite) (id, user)]);
    changed();
    return id;
  }

  @override
  Future<void> inviteToGroup(String chatId, String userId) =>
      inviteToBoard(chatId, userId);

  @override
  Future<void> sendText(String chatId, String text) async {
    _check();
    sentTexts.add((chatId, text));
  }

  @override
  Future<void> acceptChat(String chatId) async {
    _check();
    final index = chatList.indexWhere((c) => c.id == chatId);
    final chat = chatList[index];
    chatList[index] = PluginChat(
      id: chat.id,
      name: chat.name,
      peer: chat.isGroup ? null : chat.peer,
      about: chat.about,
      founder: chat.founder,
      isGroup: chat.isGroup,
      members: chat.members,
    );
    changed();
  }

  @override
  Future<void> leaveChat(String chatId) async {
    _check();
    chatList.removeWhere((c) => c.id == chatId);
    changed();
  }

  @override
  Future<void> block(String userId) async {
    _check();
    blocked.add(userId);
    for (final cards in cardsIn.values) {
      cards.removeWhere((c) => c.sender.id == userId);
    }
    chatList.removeWhere((c) => c.peer == userId);
    changed();
  }

  @override
  Future<void> sendSignal(
    String userId,
    String kind, [
    Map<String, dynamic> data = const {},
  ]) async {
    _check(userId);
    sentSignals.add((userId, kind, data));
  }

  @override
  Stream<List<PluginSignal>> signals() => _watch(() => [...signalList]);

  @override
  Future<void> forgetSignal(String id) async {
    signalList.removeWhere((s) => s.id == id);
    changed();
  }

  @override
  Future<Object?> read(String key, {bool personal = false}) async {
    if (unreadable) throw const PluginException('Ablage nicht lesbar');
    final value = (personal ? this.personal : stored)[key];
    return value == null ? null : jsonDecode(value);
  }

  @override
  Future<void> write(String key, Object? value, {bool personal = false}) async {
    final place = personal ? this.personal : stored;
    if (value == null) {
      place.remove(key);
    } else {
      place[key] = jsonEncode(value);
    }
  }

  @override
  Future<List<NewImage>> pickImages() async => images;

  /// Wen die Auswahl liefert, und was sie dabei sagte.
  PluginUser? picked;
  String pickNote = '';

  @override
  Future<PluginUser?> pickPerson(
    BuildContext context, {
    required String title,
    String note = '',
    Set<String> without = const {},
  }) async {
    pickNote = note;
    return without.contains(picked?.id) ? null : picked;
  }

  /// Was beim Aufnehmen herauskommt und was davor stand.
  NewSound? recording;
  final List<String> audiences = [];

  @override
  Future<NewSound?> recordSound(
    BuildContext context, {
    required String audience,
  }) async {
    audiences.add(audience);
    return recording;
  }

  @override
  Future<PluginSound> uploadSound(String roomId, NewSound sound) async {
    _check(roomId);
    return PluginSound(
      'ton-${_next++}',
      duration: sound.duration,
      wave: sound.wave,
    );
  }

  @override
  Widget sound(CardSound sound) =>
      Text('Ton ${sound.duration.inSeconds} s', key: const Key('sound'));

  @override
  Future<Uint8List> soundBytes(PluginSound sound) async =>
      Uint8List.fromList('OggS'.codeUnits);

  /// Freigegebene Dienste. [connectService] fügt [connects] hinzu.
  List<PluginService> serviceList = [];
  PluginService? connects;

  /// Gestellte Anfragen und was darauf kommt.
  final List<(String, ServiceRequest)> requests = [];
  Future<ServiceAnswer> Function(ServiceRequest request) answer = (_) async =>
      ServiceAnswer(200, Uint8List(0));

  @override
  Stream<List<PluginService>> services() => _watch(() => [...serviceList]);

  @override
  Future<PluginService?> connectService(
    BuildContext context,
    ServiceKind kind,
  ) async {
    if (connects case final service?) serviceList = [...serviceList, service];
    changed();
    return connects;
  }

  @override
  Future<ServiceAnswer> request(String serviceId, ServiceRequest request) {
    requests.add((serviceId, request));
    return answer(request);
  }

  /// Was die Dateiauswahl liefert.
  PluginFile? file;
  final List<(String, List<int>)> savedFiles = [];
  final List<String> openedMaps = [];

  /// `false`: Der Nutzer bricht das Speichern ab.
  bool savesFiles = true;
  final List<String> dialled = [];

  @override
  Future<PluginFile?> pickFile(List<String> extensions) async => file;

  @override
  bool canSaveFile = true;

  @override
  Future<String?> saveFile(String name, List<int> bytes) async {
    if (!savesFiles) return null;
    savedFiles.add((name, bytes));
    return '/tmp/$name';
  }

  @override
  Future<bool> openMap(String address) async {
    openedMaps.add(address);
    return true;
  }

  @override
  Future<bool> dial(String number) async {
    dialled.add(number);
    return true;
  }

  @override
  Widget picture(PluginImage image, {BoxFit fit = BoxFit.cover}) =>
      const ColoredBox(color: Color(0xFFB0BEC5), child: SizedBox.expand());

  @override
  Widget avatar(PluginUser user, {double size = 44}) => CircleAvatar(
    radius: size / 2,
    child: Text(user.name.isEmpty ? '?' : user.name[0]),
  );

  @override
  void openChat(String chatId) => openedChats.add(chatId);

  @override
  Future<void> openTool(
    BuildContext context,
    String chatId,
    GroupTool tool,
  ) async => openedTools.add((chatId, tool));

  @override
  Widget toolList(String chatId, GroupTool tool) =>
      Text('Liste ${tool.name}', key: Key('tools-${tool.name}'));

  @override
  void openSection(String sectionId) => openedSections.add(sectionId);

  /// Vertraulich Kopiertes. [canCopy] `false`: Es geht gerade nicht.
  final List<String> copied = [];
  bool canCopy = true;

  @override
  Future<bool> copyPrivate(String text) async {
    if (canCopy) copied.add(text);
    return canCopy;
  }

  int leftArea = 0;

  @override
  void leaveArea() => leftArea++;
}

/// Eine Seite des Plugins in den Farben von Simul, zum Testen.
Widget pluginApp(
  SimulPlugin plugin,
  PluginHost host, {
  String? section,
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  theme: buildTheme(
    Skin.klar,
    areaColorFor(brightness, plugin.color),
    brightness,
  ),
  home: Scaffold(
    body: Builder(
      builder: (context) => plugin.sections
          .firstWhere((s) => section == null || s.id == section)
          .build(context, host),
    ),
  ),
);
