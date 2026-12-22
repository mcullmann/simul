import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/ui/modules.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/core/secret_store.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/settings/settings.dart';

const anna = SessionInfo(
  userId: '@anna:matrix.test',
  deviceId: 'TESTGERAET',
  homeserver: 'http://127.0.0.1:6167',
);

RoomInfo room(
  String id,
  String name, {
  bool invite = false,
  bool direct = true,
  int unread = 0,
  bool call = false,
  PreviewInfo? preview,
}) => RoomInfo(
  id: id,
  name: name,
  isDirect: direct,
  isEncrypted: true,
  isInvite: invite,
  unread: BigInt.from(unread),
  lastActivityMs: null,
  hasCall: call,
  preview: preview,
  origin: 'matrix',
);

PreviewInfo preview(
  String text, {
  String? sender = 'Bert',
  bool own = false,
  MessageKind kind = MessageKind.text,
  SendState state = SendState.sent,
}) => PreviewInfo(
  kind: kind,
  text: text,
  senderName: sender,
  isOwn: own,
  sendState: state,
);

MessageInfo message(
  String id,
  String body, {
  bool own = false,
  MessageKind kind = MessageKind.text,
  SendState state = SendState.sent,
  ReplyInfo? replyTo,
  List<ReactionInfo> reactions = const [],
  AttachmentInfo? attachment,
  String? sender,
  int minute = 0,
}) => MessageInfo(
  id: id,
  eventId: state == SendState.sent ? '\$$id' : null,
  kind: kind,
  sender: own
      ? '@anna:matrix.test'
      : '@${(sender ?? 'Bert').toLowerCase()}:matrix.test',
  senderName: own ? 'Anna' : (sender ?? 'Bert'),
  body: body,
  timestampMs: BigInt.from(1797750000000 + minute * 60000),
  isOwn: own,
  edited: false,
  sendState: state,
  replyTo: replyTo,
  reactions: reactions,
  attachment: attachment,
);

MessageInfo _with(MessageInfo m, List<ReactionInfo> reactions) => MessageInfo(
  id: m.id,
  eventId: m.eventId,
  kind: m.kind,
  sender: m.sender,
  senderName: m.senderName,
  body: m.body,
  timestampMs: m.timestampMs,
  isOwn: m.isOwn,
  edited: m.edited,
  sendState: m.sendState,
  replyTo: m.replyTo,
  reactions: reactions,
  attachment: m.attachment,
);

/// Ein gültiges PNG mit 1x1 Pixel.
final png = Uint8List.fromList(const [
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xf0,
  0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x56, 0xc7, 0x2f, 0x0d, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);

/// Attrappe statt Rust-Kern: kennt genau ein Testkonto und hält alles im Speicher.
class FakeCore implements MessengerCore {
  int loginCalls = 0;
  bool loggedOut = false;
  List<RoomInfo> rooms = [];
  final Map<String, List<MessageInfo>> messages = {};
  final List<String> markedRead = [];
  final List<String> recoveryKeys = [];
  RecoveryStatus recovery = RecoveryStatus.complete;

  /// Gesendete Dateien als (Raum, Pfad, Breite, Höhe).
  final List<(String, String, int?, int?)> sentFiles = [];

  /// Gespeicherte Anhänge als (Ereignis, Zielpfad).
  final List<(String, String)> saved = [];

  /// Geladene Anhänge als (Ereignis, Vorschau).
  final List<(String, bool)> loaded = [];
  final hints = StreamController<HintInfo>.broadcast();

  /// Räume, in denen dieses Gerät einem Anruf beigetreten ist.
  final List<String> joinedCalls = [];
  final List<String> leftCalls = [];

  /// Ist dies gesetzt, scheitert das Beitreten mit diesem Text.
  String? callError;
  final incomingCalls = StreamController<IncomingCallInfo>.broadcast();
  final Map<String, CallStateInfo> _calls = {};
  final _callUpdates = StreamController<String>.broadcast();

  /// Setzt, wer im Anruf ist und welche Schlüssel angekommen sind.
  void setCall(
    String roomId,
    List<String> participants, {
    List<CallKeyInfo> keys = const [],
  }) {
    _calls[roomId] = CallStateInfo(participants: participants, keys: keys);
    _callUpdates.add(roomId);
  }

  final _roomUpdates = StreamController<void>.broadcast();
  final _messageUpdates = StreamController<String>.broadcast();

  void setRooms(List<RoomInfo> value) {
    rooms = value;
    _roomUpdates.add(null);
  }

  void addMessage(String roomId, MessageInfo value) {
    messages.putIfAbsent(roomId, () => []).add(value);
    _messageUpdates.add(roomId);
  }

  @override
  Future<LoginResult> login({
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  }) async {
    loginCalls++;
    if (username == 'anna' && password == 'richtig') {
      return const LoginResult(session: anna, sessionJson: 'sitzung-anna');
    }
    throw const CoreException('Benutzername oder Passwort falsch');
  }

  @override
  Future<SessionInfo> restore({
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  }) async {
    if (sessionJson == 'sitzung-anna') return anna;
    throw const CoreException('Die gespeicherte Sitzung ist ungültig.');
  }

  @override
  Future<void> logout() async => loggedOut = true;

  @override
  Stream<List<RoomInfo>> watchRooms() async* {
    yield rooms;
    await for (final _ in _roomUpdates.stream) {
      yield rooms;
    }
  }

  @override
  Stream<List<MessageInfo>> watchMessages(String roomId) async* {
    yield List.of(messages[roomId] ?? const []);
    await for (final id in _messageUpdates.stream) {
      if (id == roomId) yield List.of(messages[roomId] ?? const []);
    }
  }

  @override
  Future<bool> loadOlder(String roomId) async => true;

  @override
  Future<void> sendText(String roomId, String text) async {
    final count = messages[roomId]?.length ?? 0;
    addMessage(roomId, message('eigene-$count', text, own: true));
  }

  @override
  Future<void> sendReply(String roomId, String eventId, String text) async {
    final list = messages[roomId] ?? const <MessageInfo>[];
    final target = list.firstWhere((m) => m.eventId == eventId);
    addMessage(
      roomId,
      message(
        'eigene-${list.length}',
        text,
        own: true,
        replyTo: ReplyInfo(
          eventId: eventId,
          sender: target.sender,
          senderName: target.senderName,
          body: target.body,
        ),
      ),
    );
  }

  @override
  Future<void> toggleReaction(String roomId, String eventId, String key) async {
    final list = messages[roomId]!;
    final i = list.indexWhere((m) => m.eventId == eventId);
    final old = list[i].reactions;
    final mine = old.any((r) => r.key == key && r.mine);
    final others = [
      for (final r in old)
        if (r.key != key)
          r
        else if (mine && r.count > BigInt.one)
          ReactionInfo(key: key, count: r.count - BigInt.one, mine: false)
        else if (!mine)
          ReactionInfo(key: key, count: r.count + BigInt.one, mine: true),
    ];
    if (!old.any((r) => r.key == key)) {
      others.add(ReactionInfo(key: key, count: BigInt.one, mine: true));
    }
    list[i] = _with(list[i], others);
    _messageUpdates.add(roomId);
  }

  @override
  Future<void> sendFile(
    String roomId,
    String path, {
    int? width,
    int? height,
  }) async {
    if (path.contains('kaputt')) {
      throw const CoreException('Die Datei lässt sich nicht lesen');
    }
    sentFiles.add((roomId, path, width, height));
  }

  @override
  Future<Uint8List> attachmentBytes(
    String roomId,
    String eventId, {
    required bool preview,
  }) async {
    loaded.add((eventId, preview));
    return png;
  }

  @override
  Future<void> saveAttachment(
    String roomId,
    String eventId,
    String targetPath,
  ) async => saved.add((eventId, targetPath));

  @override
  Stream<HintInfo> watchHints() => hints.stream;

  @override
  Future<CallAccessInfo> joinCall(String roomId) async {
    final error = callError;
    if (error != null) throw CoreException(error);
    joinedCalls.add(roomId);
    return CallAccessInfo(
      sfuUrl: 'ws://127.0.0.1:7880',
      token: 'test-zugang',
      identity: '${anna.userId}:${anna.deviceId}',
      key: Uint8List.fromList(List.filled(16, 1)),
      keyIndex: 0,
    );
  }

  @override
  Future<void> leaveCall(String roomId) async => leftCalls.add(roomId);

  @override
  Stream<CallStateInfo> watchCall(String roomId) async* {
    const empty = CallStateInfo(participants: [], keys: []);
    yield _calls[roomId] ?? empty;
    await for (final id in _callUpdates.stream) {
      if (id == roomId) yield _calls[roomId] ?? empty;
    }
  }

  @override
  Stream<IncomingCallInfo> watchIncomingCalls() => incomingCalls.stream;

  @override
  Future<void> markRead(String roomId) async => markedRead.add(roomId);

  @override
  Future<String> startDirectChat(String userId) async {
    if (!userId.startsWith('@') || !userId.contains(':')) {
      throw const CoreException('Ungültige Matrix-ID');
    }
    const id = '!neu:matrix.test';
    setRooms([room(id, userId), ...rooms]);
    return id;
  }

  @override
  Future<void> joinRoom(String roomId) async {
    setRooms([
      for (final r in rooms)
        if (r.id == roomId) room(r.id, r.name) else r,
    ]);
  }

  @override
  Future<void> leaveRoom(String roomId) async {
    setRooms(rooms.where((r) => r.id != roomId).toList());
  }

  @override
  Future<RecoveryStatus> recoveryStatus() async => recovery;

  @override
  Future<void> recover(String recoveryKey) async {
    if (recoveryKey != 'richtiger-schluessel') {
      throw const CoreException('Der Sicherheitsschlüssel ist falsch');
    }
    recoveryKeys.add(recoveryKey);
    recovery = RecoveryStatus.complete;
  }
}

class MemorySecretStore implements SecretStore {
  MemorySecretStore({this.value, this.isProtected = true});

  String? value;

  @override
  final bool isProtected;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> delete() async => value = null;
}

/// Gespeicherter Stand, als wäre Anna schon angemeldet.
const savedAnna =
    '{"session":"sitzung-anna","dataDir":"/nicht/vorhanden","passphrase":"x"}';

class FakeFileService implements FileService {
  List<PickedFile> toPick = [];
  String? saveTarget = '/tmp/ziel';
  final List<String> suggested = [];

  @override
  Future<List<PickedFile>> pickFiles() async => toPick;

  @override
  Future<String?> pickSaveTarget(String suggestedName) async {
    suggested.add(suggestedName);
    return saveTarget;
  }
}

class FakeNotifier implements SystemNotifier {
  /// Gezeigte Benachrichtigungen als (Raum, Titel, Text).
  final List<(String, String, String)> shown = [];
  void Function(String roomId)? onOpen;

  @override
  Future<void> init(void Function(String roomId) onOpen) async =>
      this.onOpen = onOpen;

  @override
  Future<void> show({
    required String roomId,
    required String title,
    required String body,
  }) async => shown.add((roomId, title, body));
}

/// Attrappe statt LiveKit: merkt sich, was die App mit der Verbindung tut.
class FakeCallMedia implements CallMedia {
  bool microphoneAllowed = true;

  /// Ist dies gesetzt, scheitert der Verbindungsaufbau.
  bool failConnect = false;

  /// Ist dies gesetzt, lehnt die Tonschicht mit diesem Text ab.
  String? connectError;

  /// Ist dies `false`, lässt sich das Mikrofon nicht einschalten.
  bool microphoneWorks = true;
  final List<FakeCallConnection> connections = [];

  @override
  Future<bool> requestMicrophone() async => microphoneAllowed;

  @override
  Future<CallConnection> connect({
    required String url,
    required String token,
    required String identity,
    required Uint8List key,
    required int keyIndex,
  }) async {
    if (failConnect) throw Exception('keine Verbindung');
    if (connectError case final message?) throw CallMediaException(message);
    final connection = FakeCallConnection(url, token, identity)
      ..microphoneWorks = microphoneWorks;
    connections.add(connection);
    return connection;
  }
}

class FakeCallConnection implements CallConnection {
  FakeCallConnection(this.url, this.token, this.identity);

  final String url;
  final String token;
  final String identity;
  bool? microphone;
  bool microphoneWorks = true;
  bool isClosed = false;

  /// Gesetzte Schlüssel als (Teilnehmer, Index).
  final List<(String, int)> keys = [];
  final _closed = Completer<void>();

  /// Die Verbindung bricht von außen ab.
  void drop() => _closed.complete();

  @override
  Future<void> get closed => _closed.future;

  @override
  Future<void> setKey(String identity, int index, Uint8List key) async =>
      keys.add((identity, index));

  @override
  Future<void> setMicrophone(bool enabled) async {
    if (enabled && !microphoneWorks) throw Exception('kein Mikrofon');
    microphone = enabled;
  }

  @override
  Future<void> close() async => isClosed = true;
}

class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this.value]);

  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;
}

class TestApp {
  TestApp(
    this.core,
    this.secrets,
    this.files,
    this.notifier,
    this.settings,
    this.media,
  );

  final FakeCore core;
  final MemorySecretStore secrets;
  final FakeFileService files;
  final FakeNotifier notifier;
  final MemorySettingsStore settings;
  final FakeCallMedia media;
}

Future<TestApp> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  MemorySecretStore? secrets,
  MemorySettingsStore? settings,
  List<UserSkinFile> userSkins = const [],
  UiModules? modules,
}) async {
  core ??= FakeCore();
  secrets ??= MemorySecretStore();
  settings ??= MemorySettingsStore();
  final files = FakeFileService();
  final notifier = FakeNotifier();
  final media = FakeCallMedia();
  final dir = Directory.systemTemp.createTempSync('messenger-widget-test-');
  addTearDown(() => dir.deleteSync(recursive: true));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coreProvider.overrideWithValue(core),
        secretStoreProvider.overrideWith((ref) async => secrets!),
        appDirProvider.overrideWith((ref) async => dir),
        fileServiceProvider.overrideWithValue(files),
        systemNotifierProvider.overrideWithValue(notifier),
        callMediaProvider.overrideWithValue(media),
        settingsStoreProvider.overrideWith((ref) async => settings!),
        userSkinFilesProvider.overrideWith((ref) async => userSkins),
        if (modules != null) uiModulesProvider.overrideWithValue(modules),
      ],
      child: const MessengerApp(),
    ),
  );
  await tester.pumpAndSettle();
  return TestApp(core, secrets, files, notifier, settings, media);
}
