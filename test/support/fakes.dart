import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart'
    show ColoredBox, Colors, Key, SizedBox, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/background/app_window.dart';
import 'package:messenger/src/emergency/emergency.dart';
import 'package:messenger/src/gif/gif_service.dart';
import 'package:messenger/src/home/phone_apps.dart';
import 'package:messenger/src/people/pictures.dart';
import 'package:messenger/src/shortcuts/global_hotkeys.dart';
import 'package:messenger/src/shortcuts/key_combo.dart';
import 'package:messenger/src/sound/sound_mixer.dart';
import 'package:messenger/src/ui/modules.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/devices/system_clipboard.dart';
import 'package:messenger/src/dock/dock_state.dart';
import 'package:messenger/src/dock/dock_window.dart';
import 'package:messenger/src/core/secret_store.dart';
import 'package:messenger/src/location/location_service.dart';
import 'package:messenger/src/lock/device_unlock.dart';
import 'package:messenger/src/meeting/meetings.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/notify/reminders.dart';
import 'package:messenger/src/payment/payment_providers.dart';
import 'package:messenger/src/plugin/api.dart'
    show ServiceAnswer, ServiceException, ServiceRequest, SimulPlugin;
import 'package:messenger/src/plugin/area_accounts.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/services/service_client.dart';
import 'package:messenger/src/services/service_setup.dart';
import 'package:messenger/src/services/services.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/video/video_files.dart';
import 'package:messenger/src/voice/voice_audio.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_areas.dart';
import 'fake_emergency.dart';
import 'fake_together.dart';

const anna = SessionInfo(
  userId: '@anna:matrix.test',
  deviceId: 'TESTGERAET',
  homeserver: 'http://127.0.0.1:6167',
);

/// Ein eigenes Konto für einen Bereich.
const second = SessionInfo(
  userId: '@zweit:matrix.test',
  deviceId: 'ZWEITGERAET',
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
  List<String> pinned = const [],
  int? vanishMs,
  bool encrypted = true,
  bool favourite = false,
  bool markedUnread = false,
  Notify notify = Notify.all,
  String? peer,
  String? picture,
  bool forum = false,
  bool voice = false,
  AreaRoomInfo? area,
  int? at,
}) => RoomInfo(
  id: id,
  name: name,
  isDirect: direct,
  peer: peer,
  picture: picture,
  isEncrypted: encrypted,
  isForum: forum,
  isVoice: voice,
  isInvite: invite,
  unread: BigInt.from(unread),
  lastActivityMs: at == null ? null : BigInt.from(at),
  hasCall: call,
  preview: preview,
  pinned: pinned,
  vanishMs: vanishMs == null ? null : BigInt.from(vanishMs),
  favourite: favourite,
  markedUnread: markedUnread,
  notify: notify,
  area: area,
  origin: 'matrix',
);

/// Angaben eines Raums, der einem Plugin gehört. Ohne [access] ein Gespräch.
AreaRoomInfo areaRoom(
  String area, {
  BoardAccessInfo? access,
  String? kind,
  String topic = '',
  String? about = '{}',
  bool moderate = false,
  bool founder = false,
  bool group = false,
  String? creator,
  List<WaitingInfo> waiting = const [],
}) => AreaRoomInfo(
  area: area,
  access: access,
  isGroup: group,
  boardKind: kind,
  topic: topic,
  members: BigInt.two,
  creator: creator,
  canModerate: moderate,
  isFounder: founder,
  about: about,
  waiting: waiting,
);

CommunityInfo community(
  String id,
  String name, {
  bool invite = false,
  bool manage = false,
  List<String> rooms = const [],
}) => CommunityInfo(
  id: id,
  name: name,
  memberCount: BigInt.two,
  isInvite: invite,
  canManage: manage,
  canInvite: manage,
  rooms: rooms,
);

ChannelGroupInfo channelGroup(
  String id,
  String? name,
  List<ChannelInfo> channels, {
  bool manage = false,
}) =>
    ChannelGroupInfo(id: id, name: name, canManage: manage, channels: channels);

ChannelInfo channel(
  String id,
  String name, {
  bool joined = true,
  bool forum = false,
  bool voice = false,
  List<CallerInfo> callers = const [],
}) => ChannelInfo(
  id: id,
  name: name,
  memberCount: BigInt.from(5),
  isJoined: joined,
  isForum: forum,
  isVoice: voice,
  callers: callers,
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
  bool edited = false,
  MessageKind kind = MessageKind.text,
  SendState state = SendState.sent,
  ReplyInfo? replyTo,
  List<ReactionInfo> reactions = const [],
  AttachmentInfo? attachment,
  PaymentInfo? payment,
  PollInfo? poll,
  MeetingInfo? meeting,
  HelperListInfo? helpers,
  PostInfo? post,
  LocationInfo? place,
  CardInfo? card,
  TogetherInfo? together,
  EmergencyInfo? emergency,
  String? threadRoot,
  int threadReplies = 0,
  String? formatted,
  bool mentionsMe = false,
  List<String> readBy = const [],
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
  senderPicture: null,
  body: body,
  formatted: formatted,
  mentionsMe: mentionsMe,
  readBy: readBy,
  timestampMs: BigInt.from(1797750000000 + minute * 60000),
  isOwn: own,
  edited: edited,
  sendState: state,
  replyTo: replyTo,
  reactions: reactions,
  attachment: attachment,
  payment: payment,
  poll: poll,
  meeting: meeting,
  helpers: helpers,
  post: post,
  place: place,
  card: card,
  together: together,
  emergency: emergency,
  threadRoot: threadRoot,
  threadReplies: threadReplies,
);

MessageInfo _with(MessageInfo m, List<ReactionInfo> reactions) => MessageInfo(
  id: m.id,
  eventId: m.eventId,
  kind: m.kind,
  sender: m.sender,
  senderName: m.senderName,
  senderPicture: m.senderPicture,
  body: m.body,
  formatted: m.formatted,
  mentionsMe: m.mentionsMe,
  readBy: m.readBy,
  timestampMs: m.timestampMs,
  isOwn: m.isOwn,
  edited: m.edited,
  sendState: m.sendState,
  replyTo: m.replyTo,
  reactions: reactions,
  attachment: m.attachment,
  payment: m.payment,
  poll: m.poll,
  meeting: m.meeting,
  helpers: m.helpers,
  post: m.post,
  place: m.place,
  card: m.card,
  together: m.together,
  emergency: m.emergency,
  threadRoot: m.threadRoot,
  threadReplies: m.threadReplies,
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

/// Attrappe der Entsperrung des Geräts.
class FakeUnlock implements DeviceUnlock {
  FakeUnlock({this.supported = true});

  @override
  final bool supported;
  Unlock answer = Unlock.done;
  int asked = 0;
  bool hidden = false;

  @override
  Future<Unlock> ask(String reason) async {
    asked++;
    return answer;
  }

  @override
  Future<void> hideFromRecents(bool hide) async => hidden = hide;
}

/// Zwischenablage im Speicher. [copy] spielt eine andere App.
class FakeClipboard implements SystemClipboard {
  FakeClipboard({
    this.onPhone = false,
    this.asksBeforeReading = false,
    this.count = 1,
  });

  @override
  final bool onPhone;
  @override
  final bool asksBeforeReading;

  int count;
  var _content = const ClipboardContent(text: 'von vorher');
  int reads = 0;

  /// Eine andere App hält die Zwischenablage gerade offen.
  bool busy = false;

  String? get text => _content.text;

  void copy(String? text, {bool secret = false}) {
    count++;
    _content = ClipboardContent(text: text, secret: secret);
  }

  @override
  Future<int?> change() async => count;

  @override
  Future<ClipboardContent?> read() async {
    if (busy) return null;
    reads++;
    return _content;
  }

  @override
  Future<bool> write(String text) async {
    if (busy) return false;
    copy(text);
    return true;
  }

  @override
  Future<bool> writeSecret(String text) async {
    if (busy) return false;
    copy(text, secret: true);
    return true;
  }
}

/// Attrappe des Fensters: merkt sich, was die App von ihm will.
class FakeWindow implements AppWindow {
  FakeWindow({
    this.supported = true,
    this.canAutostart = true,
    this.onPhone = false,
  });

  @override
  final bool supported;
  @override
  final bool canAutostart;
  @override
  final bool onPhone;
  bool limited = false;
  bool inCall = false;
  bool keepRunning = false;
  bool works = true;
  bool onStart = false;
  int shown = 0;
  int quits = 0;

  /// Was das Schließen des Fensters auslöst, wenn Simul weiterläuft.
  void Function() close = () {};
  void Function(String roomId) openRoom = (_) {};

  @override
  Future<void> setKeepRunning(
    bool keep, {
    required void Function() onHidden,
    required void Function(String roomId) onOpenRoom,
  }) async {
    keepRunning = keep;
    close = onHidden;
    openRoom = onOpenRoom;
  }

  @override
  Future<void> setInCall(bool inCall) async => this.inCall = inCall;

  @override
  Future<bool> batteryLimited() async => limited;

  @override
  Future<void> allowBattery() async => limited = false;

  @override
  Future<void> show() async => shown++;

  @override
  Future<void> quit() async => quits++;

  @override
  Future<bool> autostart() async => onStart;

  @override
  Future<bool> setAutostart(bool on) async {
    if (works) onStart = on;
    return works;
  }
}

/// Attrappe des Bildschirmrands.
class FakeDockWindow implements DockWindow {
  FakeDockWindow({
    this.supported = true,
    this.can = const DockAbilities(dock: true, reserve: true),
  });

  @override
  final bool supported;
  final DockAbilities can;

  /// Wie das Fenster gerade hängt, sonst `null`.
  ({DockEdge edge, bool reserve, double list, double total})? place;
  int closed = 0;
  int resizes = 0;

  /// Was der Nutzer mit dem Fenster macht.
  void Function(DockEdge? edge, double width) move = (_, _) {};

  @override
  Future<DockAbilities> abilities() async => can;

  @override
  Future<bool> dock({
    required DockEdge edge,
    required bool reserve,
    required double listWidth,
    required double totalWidth,
  }) async {
    place = (edge: edge, reserve: reserve, list: listWidth, total: totalWidth);
    return true;
  }

  @override
  Future<void> undock() async => place = null;

  @override
  Future<void> close() async => closed++;

  @override
  Future<void> resize() async => resizes++;

  @override
  void onMoved(void Function(DockEdge? edge, double width) moved) =>
      move = moved;
}

/// Attrappe der Ortung: steht am Brandenburger Tor oder meldet einen Fehler.
class FakeLocation implements LocationService {
  LocationException? error;

  @override
  Future<DevicePosition> current() async {
    if (error case final error?) throw error;
    return (place: (lat: 52.516275, lon: 13.377704), accuracy: 20);
  }
}

/// Attrappe statt Rust-Kern: kennt genau ein Testkonto und hält alles im Speicher.
class FakeCore
    with FakeAreas, FakeTogether, FakeEmergency
    implements MessengerCore {
  int loginCalls = 0;
  bool loggedOut = false;
  List<RoomInfo> rooms = [];
  final Map<String, List<MessageInfo>> messages = {};
  final List<String> markedRead = [];
  final List<String> recoveryKeys = [];
  RecoveryStatus recovery = RecoveryStatus.complete;

  /// Gesendete Dateien als (Raum, Pfad, Breite, Höhe).
  final List<(String, String, int?, int?)> sentFiles = [];

  /// Dieselben Dateien mit allem, was über sie bekannt war, und ihrem Text.
  final List<(PickedFile, String?)> sentMedia = [];

  /// Worauf sie antworten.
  final List<String?> fileReplies = [];

  /// Gesendete Sprachnachrichten als (Raum, Pfad, Verlauf, Antwort auf).
  final List<(String, String, List<int>, String?)> sentVoices = [];

  /// Ist dies gesetzt, scheitert das Senden von Sprachnachrichten.
  String? voiceError;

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
  final clipboardItems = StreamController<ClipboardItemInfo>.broadcast();
  final List<String> sharedClipboards = [];

  /// Geräte, die eine gesendete Zwischenablage übernehmen.
  List<String> clipboardDevices = ['Laptop'];
  String? clipboardError;
  bool acceptsClipboard = false;
  final incomingCalls = StreamController<IncomingCallInfo>.broadcast();
  final Map<String, CallStateInfo> _calls = {};
  final _callUpdates = StreamController<String>.broadcast();

  /// Setzt, wer im Anruf ist und welche Schlüssel angekommen sind.
  void setCall(
    String roomId,
    List<String> participants, {
    List<CallKeyInfo> keys = const [],
    List<String> hands = const [],
  }) {
    _calls[roomId] = CallStateInfo(
      participants: participants,
      keys: keys,
      hands: hands,
    );
    _callUpdates.add(roomId);
  }

  final _roomUpdates = StreamController<void>.broadcast();
  List<CommunityInfo> communities = [];
  final Map<String, List<ChannelGroupInfo>> channels = {};
  final _communityUpdates = StreamController<void>.broadcast();

  /// Eingeladene als (Raum, Matrix-ID).
  final List<(String, String)> invited = [];

  /// Beigetretene Kanäle als (Community, Kanal).
  final List<(String, String)> joinedChannels = [];

  void setCommunities(
    List<CommunityInfo> value, {
    Map<String, List<ChannelGroupInfo>> channels = const {},
  }) {
    communities = value;
    this.channels.addAll(channels);
    _communityUpdates.add(null);
  }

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
    String? area,
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  }) async {
    loginCalls++;
    if (area != null && username == 'zweit' && password == 'richtig') {
      runningAreas.add(area);
      return const LoginResult(session: second, sessionJson: 'sitzung-zweit');
    }
    if (username == 'anna' && password == 'richtig') {
      return const LoginResult(session: anna, sessionJson: 'sitzung-anna');
    }
    throw const CoreException('Benutzername oder Passwort falsch');
  }

  @override
  Future<SessionInfo> restore({
    String? area,
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  }) async {
    if (area != null && sessionJson == 'sitzung-zweit') {
      runningAreas.add(area);
      return second;
    }
    if (sessionJson == 'sitzung-anna') return anna;
    throw const CoreException('Die gespeicherte Sitzung ist ungültig.');
  }

  @override
  Future<void> logout({String? area}) async {
    if (area == null) {
      loggedOut = true;
    } else {
      runningAreas.remove(area);
      reservedAreas.remove(area);
    }
  }

  @override
  Future<void> reserveAreaAccount(String area) async => reservedAreas.add(area);

  @override
  Future<void> suspendAreaAccount(String area) async =>
      runningAreas.remove(area);

  @override
  Stream<List<RoomInfo>> watchRooms({String? area}) async* {
    List<RoomInfo> current() =>
        area == null ? rooms : areaRooms[area] ?? const [];
    yield current();
    await for (final _ in _roomUpdates.stream) {
      yield current();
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
  Future<bool> loadOlder(String roomId) async {
    final rest = older[roomId];
    if (rest == null || rest.isEmpty) return true;
    // Zwanzig auf einmal, wie vom Server.
    final from = rest.length > 20 ? rest.length - 20 : 0;
    messages[roomId]!.insertAll(0, rest.sublist(from));
    rest.removeRange(from, rest.length);
    _messageUpdates.add(roomId);
    return rest.isEmpty;
  }

  @override
  Future<void> sendText(
    String roomId,
    String text, {
    List<MentionInfo> mentions = const [],
  }) async {
    _mention(mentions);
    final count = messages[roomId]?.length ?? 0;
    addMessage(roomId, message('eigene-$count', text, own: true));
  }

  @override
  Future<void> sendReply(
    String roomId,
    String eventId,
    String text, {
    List<MentionInfo> mentions = const [],
  }) async {
    _mention(mentions);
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

  /// Ist dies gesetzt, scheitert das Bearbeiten mit diesem Text.
  String? editError;

  /// Noch nicht geladene ältere Nachrichten, älteste zuerst.
  final Map<String, List<MessageInfo>> older = {};

  @override
  Future<void> editText(
    String roomId,
    String eventId,
    String text, {
    List<MentionInfo> mentions = const [],
  }) async {
    _mention(mentions);
    if (editError case final error?) throw CoreException(error);
    final list = messages[roomId]!;
    final i = list.indexWhere((m) => m.eventId == eventId);
    list[i] = message(list[i].id, text, own: true, edited: true);
    _messageUpdates.add(roomId);
  }

  @override
  Future<void> deleteMessage(String roomId, String eventId) async {
    final list = messages[roomId]!;
    final i = list.indexWhere((m) => m.eventId == eventId);
    list[i] = message(list[i].id, '', own: true, kind: MessageKind.redacted);
    _messageUpdates.add(roomId);
  }

  @override
  Future<List<SearchHitInfo>> searchMessages(String query) async => [
    for (final MapEntry(key: roomId, value: list) in messages.entries)
      for (final m in [...?older[roomId], ...list])
        if (m.body.toLowerCase().contains(query))
          SearchHitInfo(
            roomId: roomId,
            eventId: m.eventId!,
            sender: m.sender,
            senderName: m.senderName,
            isOwn: m.isOwn,
            body: m.body,
            timestampMs: m.timestampMs,
          ),
  ];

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
          ReactionInfo(
            key: key,
            count: r.count - BigInt.one,
            mine: false,
            senders: [...r.senders]..remove(anna.userId),
          )
        else if (!mine)
          ReactionInfo(
            key: key,
            count: r.count + BigInt.one,
            mine: true,
            senders: [...r.senders, anna.userId],
          ),
    ];
    if (!old.any((r) => r.key == key)) {
      others.add(
        ReactionInfo(
          key: key,
          count: BigInt.one,
          mine: true,
          senders: [anna.userId],
        ),
      );
    }
    list[i] = _with(list[i], others);
    _messageUpdates.add(roomId);
  }

  @override
  Future<void> sendFile(
    String roomId,
    PickedFile file, {
    String? caption,
    String? replyTo,
  }) async {
    if (file.path.contains('kaputt')) {
      throw const CoreException('Die Datei lässt sich nicht lesen');
    }
    sentFiles.add((roomId, file.path, file.width, file.height));
    sentMedia.add((file, caption));
    fileReplies.add(replyTo);
  }

  /// Gesendete Sticker als (Chat, Pfad, Text, Breite, Höhe).
  final List<(String, String, String, int?, int?)> sentStickers = [];

  @override
  Future<void> sendSticker(
    String roomId,
    String path,
    String body, {
    int? width,
    int? height,
  }) async => sentStickers.add((roomId, path, body, width, height));

  @override
  Future<void> sendVoice(
    String roomId,
    String path, {
    required Duration duration,
    required List<int> waveform,
    String? replyTo,
  }) async {
    if (voiceError case final error?) throw CoreException(error);
    sentVoices.add((roomId, path, waveform, replyTo));
  }

  /// Videos ohne Vorschaubild.
  final Set<String> withoutPreview = {};

  @override
  Future<Uint8List> attachmentBytes(
    String roomId,
    String eventId, {
    required bool preview,
  }) async {
    loaded.add((eventId, preview));
    if (preview && withoutPreview.contains(eventId)) {
      throw const CoreException('Dieses Video hat kein Vorschaubild');
    }
    return png;
  }

  @override
  Future<void> saveAttachment(
    String roomId,
    String eventId,
    String targetPath,
  ) async => saved.add((eventId, targetPath));

  @override
  Stream<HintInfo> watchHints({String? area}) =>
      area == null ? hints.stream : areaHints.stream;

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
    const empty = CallStateInfo(participants: [], keys: [], hands: []);
    yield _calls[roomId] ?? empty;
    await for (final id in _callUpdates.stream) {
      if (id == roomId) yield _calls[roomId] ?? empty;
    }
  }

  final callReactions = StreamController<CallReactionInfo>.broadcast();

  /// Ist dies gesetzt, scheitern Melden und Reagieren im Anruf.
  String? signalError;

  @override
  Stream<CallReactionInfo> watchCallReactions(String roomId) =>
      callReactions.stream;

  @override
  Future<void> setCallHand(String roomId, bool raised) async {
    if (signalError case final error?) throw CoreException(error);
    final call = _calls[roomId]!;
    setCall(
      roomId,
      call.participants,
      keys: call.keys,
      hands: [
        for (final id in call.hands)
          if (id != anna.userId) id,
        if (raised) anna.userId,
      ],
    );
  }

  @override
  Future<void> sendCallReaction(String roomId, String emoji) async {
    if (signalError case final error?) throw CoreException(error);
    callReactions.add(CallReactionInfo(userId: anna.userId, emoji: emoji));
  }

  @override
  Stream<IncomingCallInfo> watchIncomingCalls({String? area}) =>
      area == null ? incomingCalls.stream : areaCalls.stream;

  @override
  Future<List<String>> shareClipboard(String text) async {
    if (clipboardError case final error?) throw CoreException(error);
    sharedClipboards.add(text);
    return clipboardDevices;
  }

  @override
  Future<void> acceptClipboard(bool accept) async => acceptsClipboard = accept;

  @override
  Stream<ClipboardItemInfo> watchClipboard() => clipboardItems.stream;

  @override
  Future<void> markRead(String roomId, {bool tell = true}) async {
    markedRead.add(roomId);
    toldRead = tell;
  }

  /// Ob das letzte Lesen den anderen gemeldet wurde.
  bool? toldRead;

  /// Mögliche Erwähnungen der letzten Nachricht als `Name=Matrix-ID`.
  List<String> mentioned = [];

  void _mention(List<MentionInfo> mentions) =>
      mentioned = [for (final m in mentions) '${m.name}=${m.userId}'];

  final typing = StreamController<List<String>>.broadcast();

  /// Was die App den anderen über das Schreiben gesagt hat.
  final List<bool> toldTyping = [];

  @override
  Future<void> setTyping(String roomId, bool typing) async =>
      toldTyping.add(typing);

  @override
  Stream<List<String>> watchTyping(String roomId) => typing.stream;

  /// Ist dies gesetzt, scheitert das Anheften mit diesem Text.
  String? pinError;

  void _changeRoom(String roomId, RoomInfo Function(RoomInfo old) change) =>
      setRooms([for (final r in rooms) r.id == roomId ? change(r) : r]);

  RoomInfo _copy(
    RoomInfo r, {
    List<String>? pinned,
    bool? favourite,
    bool? markedUnread,
    Notify? notify,
  }) => room(
    r.id,
    r.name,
    direct: r.isDirect,
    peer: r.peer,
    encrypted: r.isEncrypted,
    unread: r.unread.toInt(),
    pinned: pinned ?? r.pinned,
    favourite: favourite ?? r.favourite,
    markedUnread: markedUnread ?? r.markedUnread,
    notify: notify ?? r.notify,
  );

  @override
  Future<void> setPinned(String roomId, String eventId, bool pinned) async {
    if (pinError case final error?) throw CoreException(error);
    _changeRoom(
      roomId,
      (r) => _copy(
        r,
        pinned: [
          for (final id in r.pinned)
            if (id != eventId) id,
          if (pinned) eventId,
        ],
      ),
    );
  }

  @override
  Future<void> setNotify(String roomId, Notify notify) async =>
      _changeRoom(roomId, (r) => _copy(r, notify: notify));

  @override
  Future<void> setFavourite(String roomId, bool favourite) async =>
      _changeRoom(roomId, (r) => _copy(r, favourite: favourite));

  @override
  Future<void> markUnread(String roomId) async =>
      _changeRoom(roomId, (r) => _copy(r, markedUnread: true));

  final List<ScheduledInfo> scheduled = [];

  @override
  Future<void> scheduleText(
    String chat,
    String text,
    DateTime at, {
    List<MentionInfo> mentions = const [],
  }) async => scheduled.add(
    ScheduledInfo(
      id: BigInt.from(scheduled.length),
      chat: chat,
      textBody: text,
      atMs: BigInt.from(at.millisecondsSinceEpoch),
    ),
  );

  @override
  Future<List<ScheduledInfo>> scheduledTexts() async =>
      [...scheduled]..sort((a, b) => a.atMs.compareTo(b.atMs));

  @override
  Future<void> cancelScheduled(BigInt id) async =>
      scheduled.removeWhere((s) => s.id == id);

  @override
  Future<int> sendScheduled(BigInt nowMs) async {
    final due = scheduled.where((s) => s.atMs <= nowMs).toList();
    for (final s in due) {
      scheduled.remove(s);
      await sendText(s.chat, s.textBody);
    }
    return due.length;
  }

  List<SharedFileInfo> files = [];

  @override
  Future<List<SharedFileInfo>> sharedFiles(String roomId) async => files;

  List<PlannedMeetingInfo> planned = [];

  /// Die Zeit in Worten aus der letzten geplanten Besprechung.
  String? plannedWhen;

  @override
  Future<void> planMeeting(
    String roomId,
    MeetingInfo meeting,
    String when,
  ) async {
    if (extrasError case final error?) throw CoreException(error);
    plannedWhen = when;
    addMessage(
      roomId,
      message(
        'termin',
        'Besprechung: ${meeting.title}',
        own: true,
        kind: MessageKind.meeting,
        meeting: meeting,
      ),
    );
  }

  @override
  Future<List<PlannedMeetingInfo>> meetings() async => planned;

  @override
  Future<void> sendLocation(String roomId, LocationInfo place) async {
    if (extrasError case final error?) throw CoreException(error);
    addMessage(
      roomId,
      message(
        'ort',
        'Standort',
        own: true,
        kind: MessageKind.location,
        place: place,
      ),
    );
  }

  @override
  Future<void> sendHelperList(String roomId, HelperListInfo list) async {
    if (extrasError case final error?) throw CoreException(error);
    addMessage(
      roomId,
      message(
        'helfer',
        'Helferliste: ${list.title}',
        own: true,
        kind: MessageKind.helpers,
        helpers: HelperListInfo(
          title: list.title,
          note: list.note,
          tasks: [
            // Die Zeichen vergibt sonst der Kern.
            for (final (i, task) in list.tasks.indexed)
              HelperTaskInfo(
                key: '${i + 1}\uFE0F\u20E3',
                name: task.name,
                wanted: task.wanted,
              ),
          ],
        ),
      ),
    );
  }

  /// Neue Foren als (Community, Kategorie, Name, verschlüsselt).
  final List<(String, String, String, bool)> newForums = [];

  @override
  Future<String> createForum(
    String communityId,
    String groupId,
    String name, {
    required bool encrypted,
  }) async {
    if (extrasError case final error?) throw CoreException(error);
    newForums.add((communityId, groupId, name, encrypted));
    const id = '!neues-forum:matrix.test';
    setRooms([
      ...rooms,
      room(id, name, direct: false, forum: true, encrypted: encrypted),
    ]);
    return id;
  }

  ForumInfo forumInfo = const ForumInfo(
    about: '',
    topics: [],
    rules: [],
    locked: [],
    canManage: false,
    canPin: false,
    canDelete: false,
  );

  ForumInfo _forum({
    String? about,
    List<String>? topics,
    List<String>? rules,
    List<String>? locked,
  }) => ForumInfo(
    about: about ?? forumInfo.about,
    address: forumInfo.address,
    topics: topics ?? forumInfo.topics,
    rules: rules ?? forumInfo.rules,
    locked: locked ?? forumInfo.locked,
    canManage: forumInfo.canManage,
    canPin: forumInfo.canPin,
    canDelete: forumInfo.canDelete,
  );

  @override
  Future<ForumInfo> forum(String roomId) async => forumInfo;

  @override
  Future<void> setUpForum(
    String roomId, {
    required String about,
    required List<String> topics,
    required List<String> rules,
  }) async {
    if (extrasError case final error?) throw CoreException(error);
    forumInfo = _forum(about: about, topics: topics, rules: rules);
  }

  @override
  Future<void> lockPost(String roomId, String eventId, bool locked) async {
    if (extrasError case final error?) throw CoreException(error);
    forumInfo = _forum(
      locked: [
        for (final id in forumInfo.locked)
          if (id != eventId) id,
        if (locked) eventId,
      ],
    );
  }

  /// Gemerktes, das Neueste hinten.
  final List<SavedInfo> bookmarks = [];

  @override
  Future<void> savePost(String roomId, String eventId, bool wanted) async {
    if (extrasError case final error?) throw CoreException(error);
    bookmarks.removeWhere((s) => s.eventId == eventId);
    if (!wanted) return;
    final found = messages.values
        .expand((all) => all)
        .where((m) => m.eventId == eventId)
        .firstOrNull;
    bookmarks.add(
      SavedInfo(
        roomId: roomId,
        eventId: eventId,
        postId: found?.threadRoot,
        title: found?.post?.title ?? found?.body,
        roomName: rooms.where((r) => r.id == roomId).firstOrNull?.name,
      ),
    );
  }

  @override
  Future<List<String>> savedIds() async => [
    for (final s in bookmarks) s.eventId,
  ];

  @override
  Future<List<SavedInfo>> savedPosts() async => bookmarks.reversed.toList();

  /// Öffentliche Foren je Server, `null` ist der eigene.
  final Map<String?, List<FoundForumInfo>> publicForums = {};

  /// Beitritte zu öffentlichen Foren als (Raum, Server).
  final List<(String, String?)> publicJoins = [];

  @override
  Future<List<FoundForumInfo>> findForums(
    String query, {
    String? server,
  }) async {
    if (extrasError case final error?) throw CoreException(error);
    return [
      for (final f in publicForums[server] ?? const <FoundForumInfo>[])
        if (f.name.toLowerCase().contains(query.toLowerCase())) f,
    ];
  }

  @override
  Future<void> joinPublicForum(String roomId, {String? server}) async {
    if (extrasError case final error?) throw CoreException(error);
    publicJoins.add((roomId, server));
    final found = publicForums[server]!.firstWhere((f) => f.id == roomId);
    setRooms([
      ...rooms,
      room(roomId, found.name, direct: false, forum: true, encrypted: false),
    ]);
  }

  /// Ob der eigene Server neue Foren ins Verzeichnis aufnimmt.
  bool listsForums = true;

  @override
  Future<PublicForumInfo> createPublicForum(String name, String about) async {
    if (extrasError case final error?) throw CoreException(error);
    const id = '!offen:matrix.test';
    forumInfo = _forum(about: about);
    setRooms([
      ...rooms,
      room(id, name, direct: false, forum: true, encrypted: false),
    ]);
    return PublicForumInfo(
      id: id,
      address: '#offen:matrix.test',
      isListed: listsForums,
    );
  }

  /// Meldungen an den Server als (Raum, Nachricht, Grund).
  final List<(String, String, String)> reports = [];

  @override
  Future<void> reportMessage(
    String roomId,
    String eventId,
    String reason,
  ) async {
    if (extrasError case final error?) throw CoreException(error);
    reports.add((roomId, eventId, reason));
  }

  final List<String?> postImages = [];

  @override
  Future<void> sendPost(
    String roomId,
    PostInfo post, {
    PickedFile? media,
  }) async {
    if (extrasError case final error?) throw CoreException(error);
    postImages.add(media?.path);
    addMessage(
      roomId,
      message(
        'beitrag-${messages[roomId]?.length ?? 0}',
        post.title,
        own: true,
        kind: MessageKind.post,
        post: post,
        minute: 59,
      ),
    );
  }

  @override
  Future<void> editPost(String roomId, String eventId, PostInfo post) async {
    if (extrasError case final error?) throw CoreException(error);
    final list = messages[roomId]!;
    final i = list.indexWhere((m) => m.eventId == eventId);
    list[i] = message(
      list[i].id,
      post.title,
      own: true,
      edited: true,
      kind: MessageKind.post,
      post: post,
    );
    _messageUpdates.add(roomId);
  }

  @override
  Future<void> voteMessage(String chat, String eventId, VoteKind vote) async {
    if (extrasError case final error?) throw CoreException(error);
    final now = messages[chat]!.firstWhere((m) => m.eventId == eventId);
    for (final (key, wanted) in [
      ('⬆️', vote == VoteKind.up),
      ('⬇️', vote == VoteKind.down),
    ]) {
      if (now.reactions.any((r) => r.key == key && r.mine) != wanted) {
        await toggleReaction(chat, eventId, key);
      }
    }
  }

  final Map<String, StatusInfo> statuses = {};

  @override
  Future<StatusInfo?> status(String userId) async => statuses[userId];

  @override
  Future<void> setStatus(String emoji, String text) async {
    if (extrasError case final error?) throw CoreException(error);
    if (emoji.isEmpty && text.isEmpty) {
      statuses.remove(anna.userId);
    } else {
      statuses[anna.userId] = StatusInfo(emoji: emoji, text: text);
    }
  }

  final Map<String, String> drafts = {};

  @override
  Future<String?> draft(String roomId) async => drafts[roomId];

  @override
  Future<void> setDraft(String roomId, String text) async =>
      text.isEmpty ? drafts.remove(roomId) : drafts[roomId] = text;

  /// Weitergeleitetes als (Ereignis, Ziel).
  final List<(String, String)> forwarded = [];

  /// Ist dies gesetzt, scheitern Weiterleiten und Umfragen mit diesem Text.
  String? extrasError;

  @override
  Future<void> forward(String roomId, String eventId, String target) async {
    if (extrasError case final error?) throw CoreException(error);
    forwarded.add((eventId, target));
  }

  @override
  Future<void> createPoll(
    String roomId,
    String question,
    List<String> answers, {
    bool multiple = false,
    bool hidden = false,
  }) async {
    if (extrasError case final error?) throw CoreException(error);
    addMessage(
      roomId,
      message(
        'umfrage',
        question,
        own: true,
        kind: MessageKind.poll,
        poll: PollInfo(
          question: question,
          answers: [
            for (final (i, text) in answers.indexed)
              PollAnswerInfo(id: '$i', text: text, voters: const []),
          ],
          maxSelections: multiple ? answers.length : 1,
          hidden: hidden,
          ended: false,
        ),
      ),
    );
  }

  void _changePoll(
    String roomId,
    String eventId,
    PollInfo Function(PollInfo) f,
  ) {
    final list = messages[roomId]!;
    final i = list.indexWhere((m) => m.eventId == eventId);
    final old = list[i];
    list[i] = message(
      old.id,
      old.body,
      own: old.isOwn,
      kind: old.kind,
      poll: f(old.poll!),
    );
    _messageUpdates.add(roomId);
  }

  @override
  Future<void> vote(String roomId, String eventId, List<String> answers) async {
    if (extrasError case final error?) throw CoreException(error);
    _changePoll(
      roomId,
      eventId,
      (p) => PollInfo(
        question: p.question,
        answers: [
          for (final a in p.answers)
            PollAnswerInfo(
              id: a.id,
              text: a.text,
              voters: [
                for (final v in a.voters)
                  if (v != anna.userId) v,
                if (answers.contains(a.id)) anna.userId,
              ],
            ),
        ],
        maxSelections: p.maxSelections,
        hidden: p.hidden,
        ended: p.ended,
      ),
    );
  }

  @override
  Future<void> endPoll(String roomId, String eventId) async => _changePoll(
    roomId,
    eventId,
    (p) => PollInfo(
      question: p.question,
      answers: p.answers,
      maxSelections: p.maxSelections,
      hidden: p.hidden,
      ended: true,
    ),
  );

  @override
  Future<List<MessageInfo>> pinnedMessages(String roomId) async {
    final ids = rooms.firstWhere((r) => r.id == roomId).pinned;
    return [
      for (final m in messages[roomId] ?? const <MessageInfo>[])
        if (ids.contains(m.eventId)) m,
    ];
  }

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
    if (communities.any((c) => c.id == roomId)) {
      setCommunities([
        for (final c in communities)
          c.id == roomId ? community(c.id, c.name, rooms: c.rooms) : c,
      ]);
    }
    setRooms([
      for (final r in rooms)
        if (r.id == roomId) room(r.id, r.name) else r,
    ]);
  }

  @override
  Future<void> leaveRoom(String roomId) async {
    setCommunities(communities.where((c) => c.id != roomId).toList());
    setRooms(rooms.where((r) => r.id != roomId).toList());
  }

  @override
  Stream<List<CommunityInfo>> watchCommunities() async* {
    yield communities;
    await for (final _ in _communityUpdates.stream) {
      yield communities;
    }
  }

  @override
  Stream<List<ChannelGroupInfo>> watchChannels(String communityId) async* {
    yield channels[communityId] ?? const [];
    await for (final _ in _communityUpdates.stream) {
      yield channels[communityId] ?? const [];
    }
  }

  @override
  Future<void> joinChannel(String communityId, String channelId) async {
    if (channelId.contains('zu')) throw const CoreException('Kein Zutritt');
    joinedChannels.add((communityId, channelId));
    setCommunities(
      communities,
      channels: {
        communityId: [
          for (final g in channels[communityId]!)
            channelGroup(g.id, g.name, [
              for (final c in g.channels)
                c.id == channelId ? channel(c.id, c.name) : c,
            ], manage: g.canManage),
        ],
      },
    );
  }

  @override
  Future<String> createCommunity(String name) async {
    const id = '!neue-community:matrix.test';
    setCommunities([...communities, community(id, name, manage: true)]);
    return id;
  }

  @override
  Future<String> createCategory(String communityId, String name) async {
    const id = '!neue-kategorie:matrix.test';
    setCommunities(
      communities,
      channels: {
        communityId: [
          ...?channels[communityId],
          channelGroup(id, name, const [], manage: true),
        ],
      },
    );
    return id;
  }

  @override
  Future<String> createVoiceChannel(
    String communityId,
    String groupId,
    String name,
  ) => _addChannel(communityId, groupId, name, voice: true);

  @override
  Future<String> createChannel(
    String communityId,
    String groupId,
    String name,
  ) => _addChannel(communityId, groupId, name);

  Future<String> _addChannel(
    String communityId,
    String groupId,
    String name, {
    bool voice = false,
  }) async {
    const id = '!neuer-kanal:matrix.test';
    setCommunities(
      communities,
      channels: {
        communityId: [
          for (final g in channels[communityId]!)
            g.id == groupId
                ? channelGroup(g.id, g.name, [
                    ...g.channels,
                    channel(id, name, voice: voice),
                  ], manage: true)
                : g,
        ],
      },
    );
    setRooms([...rooms, room(id, name, direct: false, voice: voice)]);
    return id;
  }

  @override
  Future<void> invite(String roomId, String userId) async {
    if (!userId.startsWith('@')) {
      throw const CoreException('Ungültige Matrix-ID');
    }
    invited.add((roomId, userId));
  }

  @override
  Future<void> leaveCommunity(String communityId) async =>
      setCommunities(communities.where((c) => c.id != communityId).toList());

  List<MemberInfo> members = [
    MemberInfo(userId: anna.userId, name: 'Anna', isOwn: true),
    const MemberInfo(userId: '@bert:matrix.test', name: 'Bert', isOwn: false),
  ];
  PaymentProfileInfo profile = const PaymentProfileInfo(
    name: '',
    iban: '',
    links: [],
  );
  PayeeTrust trust = PayeeTrust.known;
  LedgerInfo ledgerInfo = const LedgerInfo(
    entries: [],
    people: [],
    transfers: [],
    unreadable: 0,
  );

  /// Ist dies gesetzt, scheitern Zahlungsaufrufe mit diesem Text.
  String? paymentError;

  /// Zahlungsaufrufe in Kurzform.
  final List<String> payments = [];

  void _pay(String what) {
    if (paymentError case final error?) throw CoreException(error);
    payments.add(what);
  }

  @override
  Future<List<MemberInfo>> roomMembers(String roomId) async => members;

  /// Wer in jedem Raum ist.
  PeopleInfo roomPeople = const PeopleInfo(
    people: [],
    canInvite: false,
    canRename: false,
    canSetPicture: false,
    canSetVanishing: false,
  );

  /// Was an Leuten und Gruppen geändert wurde, in Worten.
  final List<String> peopleLog = [];
  String? peopleError;
  ProfileInfo profileInfo = ProfileInfo(userId: anna.userId, name: 'Anna');
  final Set<String> blocked = {};

  Future<void> _change(String what) async {
    if (peopleError case final error?) throw CoreException(error);
    peopleLog.add(what);
  }

  @override
  Future<PeopleInfo> people(String roomId) async => roomPeople;

  @override
  Future<void> setRole(String roomId, String userId, Role role) =>
      _change('${role.name} $userId');

  @override
  Future<void> removeMember(String roomId, String userId) =>
      _change('remove $userId');

  @override
  Future<void> banMember(String roomId, String userId) =>
      _change('ban $userId');

  @override
  Future<void> unbanMember(String roomId, String userId) =>
      _change('unban $userId');

  @override
  Future<String> createGroup(String name, List<String> invite) async {
    await _change('group $name ${invite.join(' ')}');
    const id = '!gruppe:matrix.test';
    setRooms([room(id, name, direct: false), ...rooms]);
    return id;
  }

  int sweeps = 0;

  @override
  Future<void> setVanishing(String roomId, int? lifetimeMs) =>
      _change('vanish $lifetimeMs');

  @override
  Future<int> sweepVanished() async {
    sweeps++;
    return 0;
  }

  @override
  Future<void> renameRoom(String roomId, String name) =>
      _change('rename $name');

  @override
  Future<void> setRoomPicture(String roomId, String? path) =>
      _change('picture $path');

  @override
  Future<ProfileInfo> ownProfile({String? area}) async => area == null
      ? profileInfo
      : ProfileInfo(userId: second.userId, name: 'Zweit');

  @override
  Future<void> setDisplayName(String name, {String? area}) =>
      _change('name $name');

  @override
  Future<void> setOwnPicture(String? path, {String? area}) =>
      _change('me $path');

  @override
  Future<Uint8List> picture(String url) async => png;

  @override
  Future<void> setBlocked(String userId, bool block, {String? area}) async =>
      block ? blocked.add(userId) : blocked.remove(userId);

  @override
  Future<List<String>> blockedUsers({String? area}) async => blocked.toList();

  @override
  Future<PaymentProfileInfo> paymentProfile() async => profile;

  @override
  Future<void> setPaymentProfile(PaymentProfileInfo profile) async {
    if (profile.iban.contains('falsch')) {
      throw const CoreException('Die IBAN stimmt nicht');
    }
    this.profile = profile;
  }

  @override
  Future<void> requestPayment(
    String roomId,
    String to,
    int cents,
    String purpose, {
    bool inLedger = false,
  }) async => _pay('request $to $cents $purpose $inLedger');

  @override
  Future<void> markPaid(String roomId, String eventId) async =>
      _pay('paid $eventId');

  @override
  Future<void> confirmPayment(String roomId, String eventId) async =>
      _pay('confirm $eventId');

  @override
  Future<PayeeTrust> payeeTrust(String roomId, String eventId) async => trust;

  @override
  Future<void> addExpense(
    String roomId,
    int cents,
    String purpose,
    List<String> users,
  ) async => _pay('expense $cents $purpose ${users.join(',')}');

  @override
  Future<void> settleDebt(String roomId, String from, int cents) async =>
      _pay('settle $from $cents');

  @override
  Future<LedgerInfo> ledger(String roomId) async => ledgerInfo;

  @override
  Future<RecoveryStatus> recoveryStatus({String? area}) async => recovery;

  @override
  Future<void> recover(String recoveryKey, {String? area}) async {
    if (recoveryKey != 'richtiger-schluessel') {
      throw const CoreException('Der Sicherheitsschlüssel ist falsch');
    }
    recoveryKeys.add(recoveryKey);
    recovery = RecoveryStatus.complete;
  }

  @override
  Future<String> setUpRecovery() async {
    recovery = RecoveryStatus.complete;
    return 'EsTe stT est KEYx';
  }

  Connection _connection = Connection.online;
  final _connections = StreamController<Connection>.broadcast();

  void setConnection(Connection value) {
    _connection = value;
    _connections.add(value);
  }

  @override
  Stream<Connection> watchConnection() async* {
    yield _connection;
    yield* _connections.stream;
  }

  /// Noch einmal gesendete und verworfene Nachrichten.
  final List<String> resent = [];
  final List<String> discarded = [];

  @override
  Future<void> resendMessage(String roomId, String id) async => resent.add(id);

  @override
  Future<void> discardMessage(String roomId, String id) async {
    discarded.add(id);
    messages[roomId]!.removeWhere((m) => m.id == id);
    _messageUpdates.add(roomId);
  }
}

/// Prüft neue Dienste, ohne ins Netz zu gehen.
class FakeServiceSetup implements ServiceSetup {
  ServiceFindings findings = const ServiceFindings();
  ServiceException? error;
  String? warning;
  final List<ServiceAccess> verified = [];

  @override
  Future<List<InternetAddress>> Function(String host) get lookup =>
      (_) async => const [];

  @override
  Future<ServiceFindings> inspect(Uri address) async => findings;

  @override
  Future<(ServiceAccess, String?)> verify(ServiceAccess access) async {
    if (error case final error?) throw error;
    verified.add(access);
    return (access, warning);
  }
}

/// Ein Dienst ohne Netz.
class FakeServiceClient implements ServiceClient {
  FakeServiceClient(this.access, this._app);

  @override
  final ServiceAccess access;
  final TestApp _app;

  @override
  Future<ServiceAnswer> send(
    ServiceRequest request, {
    bool canWrite = false,
    bool checked = true,
  }) async {
    _app.serviceRequests.add(request);
    return _app.serviceAnswer(request);
  }

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

const savedSecond =
    '{"session":"sitzung-zweit","dataDir":"/nicht/vorhanden","passphrase":"x"}';

class FakeFileService implements FileService {
  List<PickedFile> toPick = [];
  String? saveTarget = '/tmp/ziel';
  final List<String> suggested = [];

  @override
  Future<List<PickedFile>> pickFiles() async => toPick;

  @override
  bool hasGallery = false;
  PickedFile? photo;

  @override
  Future<List<PickedFile>> pickMedia() async => toPick;

  @override
  Future<PickedFile?> takePhoto() async => photo;

  /// Was in der Zwischenablage liegt, wenn es kein Text ist.
  List<PickedFile> clipboard = [];
  final List<PickedFile> discarded = [];

  @override
  Future<List<PickedFile>> fromPaths(List<String> paths) async => [
    for (final path in paths)
      if (!path.endsWith('/')) PickedFile(path: path),
  ];

  @override
  Future<List<PickedFile>> fromClipboard() async => clipboard;

  @override
  Future<void> discard(PickedFile file) async => discarded.add(file);

  @override
  Future<String?> pickSaveTarget(String suggestedName) async {
    suggested.add(suggestedName);
    return saveTarget;
  }
}

/// Legt nichts auf die Platte und merkt sich, was offen ist.
class FakeVideoFiles implements VideoFiles {
  final List<String> opened = [];
  final List<String> closed = [];
  Object? error;

  @override
  Future<File> open(String roomId, String eventId, String name) async {
    if (error case final error?) throw error;
    opened.add(eventId);
    return File('/tmp/$eventId.webm');
  }

  @override
  Future<void> close(File file) async => closed.add(file.path);

  @override
  Future<void> clear() async {}
}

/// Attrappe des Videospielers. Ein Video ist zehn Sekunden lang.
class FakeVideoPlayer extends VideoPlayerPlatform {
  /// Was gerufen wurde, etwa `play` oder `seek 5000`.
  final List<String> calls = [];

  /// Ist dies gesetzt, scheitert das Öffnen mit dieser Kennung.
  String? failWith;
  Duration position = Duration.zero;
  final Map<int, StreamController<VideoEvent>> _events = {};

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    calls.add('open ${options.dataSource.uri}');
    final id = _events.length;
    final events = _events[id] = StreamController<VideoEvent>();
    if (failWith case final code?) {
      events.addError(PlatformException(code: code, message: code));
    } else {
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(640, 360),
        ),
      );
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');

  @override
  Future<void> play(int playerId) async => calls.add('play');

  @override
  Future<void> pause(int playerId) async => calls.add('pause');

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume $volume');

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    this.position = position;
    calls.add('seek ${position.inMilliseconds}');
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand(key: Key('fake-video'));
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
    bool call = false,
  }) async => shown.add((roomId, title, body));

  @override
  bool plans = true;

  /// Was das System gerade plant.
  List<PlannedNote> planned = [];

  @override
  Future<void> plan(
    List<PlannedNote> notes, {
    Set<String> keep = const {},
  }) async => planned = [
    for (final note in planned)
      if (keep.contains(note.area)) note,
    ...notes,
  ];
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

  /// Ist dies gesetzt, dauert das Verbinden bis dahin.
  Completer<void>? gate;

  AudioDevices devices = const AudioDevices();
  bool cameraAllowed = true;

  @override
  bool canShareScreen = true;

  @override
  bool canShareAudio = true;

  List<ScreenSource> sources = const [
    ScreenSource('0', 'Bildschirm 1'),
    ScreenSource('77', 'Präsentation', window: true),
  ];

  @override
  Stream<List<ScreenSource>> screenSources() => Stream.value(sources);

  @override
  Future<bool> requestCamera() async => cameraAllowed;

  @override
  Future<AudioDevices> audioDevices() async => devices;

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
    await gate?.future;
    if (failConnect) throw Exception('keine Verbindung');
    if (connectError case final message?) throw CallMediaException(message);
    final connection = FakeCallConnection(url, token, identity)
      ..microphoneWorks = microphoneWorks;
    connections.add(connection);
    return connection;
  }
}

class FakeSoundMixer implements SoundMixer {
  @override
  bool available = true;
  @override
  bool canChooseShared = true;

  List<SoundApp> running = [];

  /// Was zuletzt zum Teilen ausgewählt war. `null`: nichts mehr.
  SharedSound? shared;

  @override
  Future<List<SoundApp>> apps() async => [...running];

  void _change(String id, SoundApp Function(SoundApp) change) => running = [
    for (final app in running)
      if (app.id == id) change(app) else app,
  ];

  @override
  Future<void> setVolume(String id, double volume) async => _change(
    id,
    (a) => SoundApp(a.id, a.name, volume: volume, muted: a.muted),
  );

  @override
  Future<void> setMuted(String id, bool muted) async => _change(
    id,
    (a) => SoundApp(a.id, a.name, volume: a.volume, muted: muted),
  );

  @override
  Future<bool> startShare(SharedSound sound) async {
    shared = sound;
    return true;
  }

  @override
  Future<bool> attachShare() async => true;

  @override
  Future<void> updateShare(SharedSound sound) async => shared = sound;

  @override
  Future<void> stopShare() async => shared = null;
}

class FakeHotkeys implements GlobalHotkeys {
  @override
  bool available = true;

  Map<QuickAction, KeyCombo> keys = {};

  /// Was ein anderes Programm schon belegt.
  Set<QuickAction> taken = {};
  void Function(QuickAction action)? press;
  void Function(QuickAction action)? release;

  @override
  Future<Set<QuickAction>> set(
    Map<QuickAction, KeyCombo> keys,
    void Function(QuickAction action) onPressed, {
    void Function(QuickAction action)? onReleased,
  }) async {
    this.keys = keys;
    press = onPressed;
    release = onReleased;
    return taken.intersection(keys.keys.toSet());
  }
}

class FakeGifService implements GifService {
  /// Funde nach Suchwort. Leer steht für das Beliebte.
  Map<String, List<GifHit>> hits = {};
  GifException? error;
  final List<(GifKind, String, int)> searches = [];
  final List<Uri> loaded = [];

  @override
  Future<GifPage> search(GifKind kind, String query, {int page = 1}) async {
    searches.add((kind, query, page));
    if (error case final error?) throw error;
    return GifPage(hits[query] ?? const []);
  }

  @override
  Future<Uint8List> load(Uri file) async {
    loaded.add(file);
    return png;
  }
}

class FakeRinger implements Ringer {
  /// Was gerade zu hören ist.
  CallTone? playing;

  @override
  Future<void> play(CallTone tone) async => playing = tone;

  @override
  Future<void> stop() async => playing = null;

  /// Kurze Töne in der Reihenfolge, in der sie kamen.
  final List<CallCue> cues = [];

  @override
  Future<void> cue(CallCue cue) async => cues.add(cue);
}

class FakeCallVideo implements CallVideo {
  const FakeCallVideo(this.userId, {this.own = false, this.screen = false});

  @override
  String get id => '$userId${screen ? '-screen' : ''}';
  @override
  final String userId;
  @override
  final bool own;
  @override
  final bool screen;

  @override
  Widget view() => ColoredBox(color: screen ? Colors.teal : Colors.indigo);
}

class FakeCallConnection implements CallConnection {
  FakeCallConnection(this.url, this.token, this.identity);

  final String url;
  final String token;
  final String identity;
  bool? microphone;

  /// Was zuletzt geteilt wurde.
  ScreenShare? share;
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

  bool cameraWorks = true;
  final List<CallVideo> _running = [];
  final _videos = StreamController<List<CallVideo>>.broadcast();

  @override
  Stream<List<CallVideo>> get videos => _videos.stream;

  final peopleUpdates = StreamController<Map<String, CallPerson>>.broadcast();

  @override
  Stream<Map<String, CallPerson>> get people => peopleUpdates.stream;

  /// Ein Bild geht an oder aus.
  void show(CallVideo video, {bool on = true}) {
    _running.removeWhere((v) => v.id == video.id);
    if (on) _running.add(video);
    _videos.add([..._running]);
  }

  @override
  Future<void> setCamera(bool enabled) async {
    if (enabled && !cameraWorks) throw Exception('keine Kamera');
    show(FakeCallVideo(anna.userId, own: true), on: enabled);
  }

  @override
  Future<void> setScreenShare(ScreenShare? share) async {
    this.share = share;
    show(
      FakeCallVideo(anna.userId, own: true, screen: true),
      on: share != null,
    );
  }

  /// Zuletzt gestellte Lautstärke der anderen.
  double? volume;

  @override
  Future<void> setVolume(double volume) async => this.volume = volume;

  /// Zuletzt gestellte Lautstärke Einzelner.
  final Map<String, double> personVolumes = {};

  @override
  Future<void> setPersonVolume(String userId, double volume) async =>
      personVolumes[userId] = volume;

  final List<String?> cameras = [];

  @override
  Future<void> selectCamera(String? id) async => cameras.add(id);

  /// Gewählte Geräte, in der Reihenfolge der Wechsel.
  final List<String?> microphones = [];
  final List<String?> speakers = [];

  @override
  Future<void> selectMicrophone(String? id) async => microphones.add(id);

  @override
  Future<void> selectSpeaker(String? id) async => speakers.add(id);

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

class FakeVoiceRecorder implements VoiceRecorder {
  FakeVoiceRecorder(this.error);

  final String? error;
  final levels = StreamController<double>.broadcast();
  final List<String> discarded = [];
  bool stopped = false;
  bool disposed = false;

  @override
  Future<Stream<double>> start() async {
    if (error case final message?) throw VoiceException(message);
    return levels.stream;
  }

  @override
  Future<String> stop() async {
    stopped = true;
    return '/tmp/aufnahme.ogg';
  }

  @override
  Future<void> discard(String path) async => discarded.add(path);

  @override
  Future<void> dispose() async => disposed = true;
}

class FakeVoicePlayer implements VoicePlayer {
  FakeVoicePlayer(this.error);

  final String? error;
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final ends = StreamController<void>.broadcast();
  final List<Duration> seeks = [];
  double speed = 1;
  bool playing = false;
  bool disposed = false;

  @override
  Future<void> load(Uint8List bytes, String? mime) async {
    if (error case final message?) throw VoiceException(message);
  }

  @override
  Future<void> play() async => playing = true;

  @override
  Future<void> pause() async => playing = false;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Stream<Duration> get position => positions.stream;

  @override
  Stream<Duration> get duration => durations.stream;

  @override
  Stream<void> get completed => ends.stream;

  @override
  Future<void> dispose() async {
    playing = false;
    disposed = true;
  }
}

/// Merkt sich alle erzeugten Rekorder und Abspieler.
class FakeVoice {
  final List<FakeVoiceRecorder> recorders = [];
  final List<FakeVoicePlayer> players = [];

  /// Ist dies gesetzt, scheitern Aufnahme und Wiedergabe mit diesem Text.
  String? error;

  VoiceRecorder recorder() {
    recorders.add(FakeVoiceRecorder(error));
    return recorders.last;
  }

  VoicePlayer player() {
    players.add(FakeVoicePlayer(error));
    return players.last;
  }
}

class TestApp {
  TestApp(
    this.core,
    this.secrets,
    this.files,
    this.notifier,
    this.settings,
    this.media,
    this.voice,
    this.ringer,
    this.mixer,
    this.hotkeys,
    this.gifs,
    this.gifKey,
    this.videoFiles,
    this.video,
  );

  final FakeCore core;
  final MemorySecretStore secrets;
  final FakeFileService files;
  final FakeNotifier notifier;
  final MemorySettingsStore settings;
  final FakeCallMedia media;
  final FakeVoice voice;
  final FakeRinger ringer;
  final FakeSoundMixer mixer;
  final FakeHotkeys hotkeys;
  final FakeGifService gifs;

  /// Der KLIPY-Schlüssel.
  final MemorySecretStore gifKey;

  final FakeVideoFiles videoFiles;
  final FakeVideoPlayer video;

  /// Geöffnete Zahlungslinks.
  final List<String> openedLinks = [];

  /// Der Schlüsselbund der externen Dienste.
  final Map<String, MemorySecretStore> serviceStores = {};
  final FakeServiceSetup serviceSetup = FakeServiceSetup();

  /// Anfragen an externe Dienste und was darauf kommt.
  final List<ServiceRequest> serviceRequests = [];
  ServiceAnswer Function(ServiceRequest request) serviceAnswer = (_) =>
      ServiceAnswer(200, Uint8List(0));

  final FakeLocation location = FakeLocation();
  final NoBluetooth bluetooth = NoBluetooth();
  late final FakeUnlock unlock;
  late final FakeWindow window;
}

Future<TestApp> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  MemorySecretStore? secrets,
  MemorySettingsStore? settings,
  List<UserSkinFile> userSkins = const [],
  UiModules? modules,
  DateTime Function()? clock,
  FakeGifService? gifs,
  FakeUnlock? unlock,
  FakeWindow? window,
  DockWindow? dock,
  FakeNotifier? notifier,
  bool startedHidden = false,
  List<SimulPlugin>? plugins,
  bool areas = true,
  Map<String, MemorySecretStore>? areaSecrets,
  PhoneHome? phone,
  SystemClipboard? clipboard,
  List<Override> overrides = const [],
}) async {
  unlock ??= FakeUnlock(supported: false);
  window ??= FakeWindow(supported: false);
  dock ??= FakeDockWindow(supported: false);
  core ??= FakeCore();
  secrets ??= MemorySecretStore();
  settings ??= MemorySettingsStore();
  final files = FakeFileService();
  notifier ??= FakeNotifier();
  final media = FakeCallMedia();
  final voice = FakeVoice();
  final ringer = FakeRinger();
  final mixer = FakeSoundMixer();
  final hotkeys = FakeHotkeys();
  gifs ??= FakeGifService();
  final gifKey = MemorySecretStore();
  final app = TestApp(
    core,
    secrets,
    files,
    notifier,
    settings,
    media,
    voice,
    ringer,
    mixer,
    hotkeys,
    gifs,
    gifKey,
    FakeVideoFiles(),
    FakeVideoPlayer(),
  );
  app.unlock = unlock;
  app.window = window;
  VideoPlayerPlatform.instance = app.video;
  final dir = Directory.systemTemp.createTempSync('messenger-widget-test-');
  addTearDown(() => dir.deleteSync(recursive: true));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coreProvider.overrideWithValue(core),
        dockWindowProvider.overrideWithValue(dock),
        secretStoreProvider.overrideWith((ref) async => secrets!),
        if (phone != null) phoneHomeProvider.overrideWithValue(phone),
        areaSecretProvider.overrideWith(
          (ref, area) async =>
              (areaSecrets ??= {}).putIfAbsent(area, MemorySecretStore.new),
        ),
        serviceStoreProvider.overrideWith(
          (ref, name) async =>
              app.serviceStores.putIfAbsent(name, MemorySecretStore.new),
        ),
        serviceSetupProvider.overrideWithValue(app.serviceSetup),
        serviceClientProvider.overrideWithValue(
          (access) => FakeServiceClient(access, app),
        ),
        appDirProvider.overrideWith((ref) async => dir),
        fileServiceProvider.overrideWithValue(files),
        videoFilesProvider.overrideWithValue(app.videoFiles),
        systemNotifierProvider.overrideWithValue(notifier),
        callMediaProvider.overrideWithValue(media),
        ringerProvider.overrideWithValue(ringer),
        soundMixerProvider.overrideWithValue(mixer),
        globalHotkeysProvider.overrideWithValue(hotkeys),
        gifServiceProvider.overrideWithValue(app.gifs),
        // Bilder zuschneiden geht nicht in der angehaltenen Zeit der Tests.
        cutPictureProvider.overrideWithValue((path) async => path),
        gifKeyStoreProvider.overrideWith((ref) async => gifKey),
        locationServiceProvider.overrideWithValue(app.location),
        deviceUnlockProvider.overrideWithValue(unlock),
        appWindowProvider.overrideWithValue(window),
        if (clipboard != null)
          systemClipboardProvider.overrideWithValue(clipboard),
        bluetoothRadioProvider.overrideWithValue(app.bluetooth),
        startedHiddenProvider.overrideWithValue(startedHidden),
        linkOpenerProvider.overrideWithValue((url) async {
          app.openedLinks.add(url);
          return true;
        }),
        voiceRecorderProvider.overrideWithValue(voice.recorder),
        voicePlayerProvider.overrideWithValue(voice.player),
        settingsStoreProvider.overrideWith((ref) async => settings!),
        if (userSkins.isNotEmpty)
          userSkinFilesProvider.overrideWith((ref) async => userSkins),
        if (clock != null) clockProvider.overrideWithValue(clock),
        showAreasProvider.overrideWithValue(areas),
        if (plugins != null) bundledPluginsProvider.overrideWithValue(plugins),
        if (modules != null) uiModulesProvider.overrideWithValue(modules),
        ...overrides,
      ],
      child: const MessengerApp(),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}
