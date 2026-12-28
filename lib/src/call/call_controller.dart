import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../plugin/area_accounts.dart';
import '../settings/settings.dart';
import '../shortcuts/global_hotkeys.dart';
import '../sound/sound_mixer.dart';
import 'call_media.dart';
import 'ringer.dart';

/// Fehler rund um einen Anruf mit einem Text für die Anzeige.
class CallException implements Exception {
  const CallException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Etwas, das alle im Anruf kurz sehen: eine Reaktion oder eine neue Meldung.
class CallSignal {
  const CallSignal(this.id, this.userId, this.emoji, {this.hand = false});

  final int id;
  final String userId;
  final String emoji;

  /// Jemand hat die Hand gehoben.
  final bool hand;
}

/// Der Anruf, in dem dieses Gerät gerade ist.
class CallSession {
  const CallSession({
    required this.roomId,
    this.voice = false,
    this.connected = false,
    this.muted = false,
    this.deafened = false,
    this.talking = false,
    this.others = const [],
    this.answeredAt,
    this.noAnswer = false,
    this.videos = const [],
    this.people = const {},
    this.hands = const [],
    this.signals = const [],
    this.notice,
    this.sharedSound,
  });

  final String roomId;

  /// Ein Sprachkanal: Man sitzt darin, auch allein, und nichts klingelt.
  final bool voice;

  /// Die Verbindung zum Medienserver steht.
  final bool connected;
  final bool muted;

  /// Nichts hören und nicht zu hören sein.
  final bool deafened;

  /// Die Sprechtaste ist gerade gedrückt.
  final bool talking;

  /// Matrix-IDs der anderen Teilnehmer.
  final List<String> others;

  /// Seit wann jemand anderes im Anruf ist.
  final DateTime? answeredAt;

  /// Es hat lange genug geklingelt, und niemand ist gekommen.
  final bool noAnswer;

  /// Alle laufenden Bilder, die eigenen eingeschlossen.
  final List<CallVideo> videos;

  /// Was bei wem zu hören ist, nach Matrix-ID.
  final Map<String, CallPerson> people;

  /// Wer die Hand gehoben hat, die erste Meldung zuerst.
  final List<String> hands;

  /// Was gerade kurz eingeblendet ist, das Neueste zuletzt.
  final List<CallSignal> signals;

  /// Man ist für die anderen gerade nicht zu hören, weil man es so will.
  bool get silent => muted || deafened;

  bool get camera => videos.any((v) => v.own && !v.screen);
  bool get sharing => videos.any((v) => v.own && v.screen);

  /// Ein Hinweis für die Anrufleiste, zum Beispiel zum Mikrofon.
  final String? notice;

  /// Wessen Ton gerade mit dem Bildschirm geteilt wird. `null`: keiner.
  final SharedSound? sharedSound;

  CallSession copyWith({
    bool? connected,
    bool? muted,
    bool? deafened,
    bool? talking,
    List<String>? others,
    DateTime? answeredAt,
    bool? noAnswer,
    List<CallVideo>? videos,
    Map<String, CallPerson>? people,
    List<String>? hands,
    List<CallSignal>? signals,
    String? Function()? notice,
    SharedSound? Function()? sharedSound,
  }) => CallSession(
    roomId: roomId,
    voice: voice,
    connected: connected ?? this.connected,
    muted: muted ?? this.muted,
    deafened: deafened ?? this.deafened,
    talking: talking ?? this.talking,
    others: others ?? this.others,
    answeredAt: answeredAt ?? this.answeredAt,
    noAnswer: noAnswer ?? this.noAnswer,
    videos: videos ?? this.videos,
    people: people ?? this.people,
    hands: hands ?? this.hands,
    signals: signals ?? this.signals,
    notice: notice != null ? notice() : this.notice,
    sharedSound: sharedSound != null ? sharedSound() : this.sharedSound,
  );
}

const _noCamera = 'Die Kamera lässt sich nicht einschalten';
const _noScreen = 'Der Bildschirm lässt sich nicht teilen';
const _noHand = 'Das Melden hat nicht geklappt';
const _noReaction = 'Die Reaktion ist nicht angekommen';
const _noMicrophone = 'Das Mikrofon lässt sich nicht einschalten';

/// So lange klingelt ein Anruf höchstens, auf beiden Seiten.
const callRingTime = Duration(seconds: 30);

/// So lange bleibt eine Reaktion stehen (Wert wie bei Element Call).
const callSignalTime = Duration(seconds: 3);

/// So lange bleibt das Mikrofon nach dem Loslassen der Sprechtaste noch offen,
/// sonst fehlt die letzte Silbe.
const talkTail = Duration(milliseconds: 200);

/// Ob gerade nur die Sprechtaste das Mikrofon öffnet. Auf Geräten ohne Tasten
/// gibt es das nicht, dort bliebe man sonst stumm.
final pushToTalkProvider = Provider<bool>(
  (ref) =>
      ref.watch(globalHotkeysProvider).available &&
      ref.watch(settingsProvider.select((s) => s.pushToTalk)),
);

/// Führt höchstens einen Anruf zur selben Zeit.
class CallController extends Notifier<CallSession?> {
  CallConnection? _connection;
  StreamSubscription<CallStateInfo>? _states;
  StreamSubscription<List<CallVideo>>? _videos;
  StreamSubscription<Map<String, CallPerson>>? _people;
  StreamSubscription<CallReactionInfo>? _reactions;
  final Set<Timer> _signalTimers = {};
  int _nextSignal = 0;
  final Set<String> _knownKeys = {};

  /// Zählt die Versuche zu verbinden. Ein überholter räumt hinter sich auf.
  int _attempt = 0;

  /// Schaltet das Mikrofon eins nach dem anderen, damit nach schnellem Drücken
  /// und Loslassen der letzte Wunsch gilt.
  Future<bool> _microphoneTurn = Future.value(true);
  bool _microphoneOn = false;
  Timer? _talkEnd;

  /// Läuft, solange das Freizeichen zu hören ist.
  Timer? _ringback;

  @override
  CallSession? build() {
    // Wer sich abmeldet, legt auf.
    ref.listen(sessionProvider, (_, next) {
      if (next.value == null && state != null) hangUp();
    });
    ref.listen(pushToTalkProvider, (_, _) {
      if (state != null) unawaited(_applyMicrophone());
    });
    final ringer = ref.read(ringerProvider);
    ref.onDispose(() {
      if (_ringback != null) {
        _ringback?.cancel();
        ringer.stop();
      }
      _talkEnd?.cancel();
      _states?.cancel();
      _videos?.cancel();
      _people?.cancel();
      _reactions?.cancel();
      for (final timer in _signalTimers) {
        timer.cancel();
      }
      _connection?.close();
    });
    return null;
  }

  /// Beginnt den Anruf im Raum oder tritt ihm bei. Aus einem Sprachkanal
  /// wechselt man dabei einfach weiter.
  Future<void> start(String roomId, {bool? voice}) async {
    final current = state;
    if (current != null) {
      if (current.roomId == roomId) return;
      if (!current.voice) {
        throw const CallException('Du bist schon in einem Anruf');
      }
    }
    final attempt = ++_attempt;
    if (current != null) await _end(current.roomId);
    final media = ref.read(callMediaProvider);
    final core = ref.read(coreProvider);
    if (!await media.requestMicrophone()) {
      throw const CallException('Ohne Mikrofon ist kein Anruf möglich');
    }
    if (attempt != _attempt) return;
    // Gleich nach dem Beitritt kennt die Chatliste den Raum noch nicht.
    final inVoice = voice ?? ref.read(roomProvider(roomId))?.isVoice ?? false;
    state = CallSession(roomId: roomId, voice: inVoice);

    final CallAccessInfo access;
    try {
      access = await core.joinCall(roomId);
    } on CoreException catch (e) {
      if (attempt != _attempt) return;
      state = null;
      throw CallException(e.message);
    }
    if (_overtaken(attempt, roomId)) return _abandon(roomId);
    try {
      final connection = await media.connect(
        url: access.sfuUrl,
        token: access.token,
        identity: access.identity,
        key: access.key,
        keyIndex: access.keyIndex,
      );
      if (_overtaken(attempt, roomId)) {
        await _quietly(connection.close);
        await _abandon(roomId);
        return;
      }
      _connection = connection;
      _videos = connection.videos.listen(
        (videos) => state = state?.copyWith(videos: videos),
      );
      _people = connection.people.listen(
        (people) => state = state?.copyWith(people: people),
      );
      unawaited(
        connection.closed.then((_) {
          if (identical(_connection, connection)) hangUp();
        }),
      );
    } on CallMediaException catch (e) {
      if (_overtaken(attempt, roomId)) return _abandon(roomId);
      await _end(roomId);
      throw CallException(e.message);
    } catch (_) {
      if (_overtaken(attempt, roomId)) return _abandon(roomId);
      await _end(roomId);
      throw const CallException('Der Anruf konnte nicht verbunden werden');
    }
    final settings = ref.read(settingsProvider);
    if (settings.microphone case final id?) {
      await _quietly(() => _connection?.selectMicrophone(id));
    }
    if (settings.speaker case final id?) {
      await _quietly(() => _connection?.selectSpeaker(id));
    }
    if (settings.camera case final id?) {
      await _quietly(() => _connection?.selectCamera(id));
    }
    if (settings.callVolume != 1) await _applyVolume();
    for (final MapEntry(:key, :value) in settings.personVolumes.entries) {
      await _quietly(() => _connection?.setPersonVolume(key, value));
    }
    // Ohne nutzbares Mikrofon bleibt man im Anruf und hört stumm mit.
    final microphone = await _applyMicrophone();
    if (_overtaken(attempt, roomId)) return;
    state = state?.copyWith(
      connected: true,
      muted: microphone ? null : true,
      notice: () => microphone ? null : _noMicrophone,
      // Im Sprachkanal zählt die Zeit, seit man selbst darin sitzt.
      answeredAt: inVoice ? DateTime.now() : null,
    );
    if (inVoice) _cue(CallCue.joined);
    _states = core.watchCall(roomId).listen(_onState, onError: (_) {});
    _reactions = core
        .watchCallReactions(roomId)
        .listen((r) => _signal(r.userId, r.emoji), onError: (_) {});
  }

  /// Ob inzwischen aufgelegt oder ein anderer Anruf begonnen wurde.
  bool _overtaken(int attempt, String roomId) =>
      attempt != _attempt || state?.roomId != roomId;

  void _cue(CallCue cue) {
    if (ref.read(settingsProvider).callCues) {
      unawaited(ref.read(ringerProvider).cue(cue));
    }
  }

  Future<void> _onState(CallStateInfo call) async {
    final session = state;
    final connection = _connection;
    if (session == null || connection == null) return;
    for (final key in call.keys) {
      // Derselbe Schlüssel kommt mit jeder neuen Fassung wieder.
      final mark = '${key.identity}#${key.index}#${Object.hashAll(key.key)}';
      if (_knownKeys.add(mark)) {
        await connection.setKey(key.identity, key.index, key.key);
      }
    }
    final own = ref.read(ownIdProvider(session.roomId));
    final others = call.participants.where((id) => id != own).toList();
    if (!session.voice && session.others.isNotEmpty && others.isEmpty) {
      // Alle anderen haben aufgelegt.
      await hangUp();
      return;
    }
    if (state?.roomId != session.roomId) return;
    if (others.isNotEmpty) {
      _stopRingback();
    } else if (!session.voice &&
        session.answeredAt == null &&
        !session.noAnswer &&
        _ringback == null) {
      _startRingback();
    }
    if (session.voice) {
      final known = state?.others ?? const [];
      if (!_sawVoiceState) {
        // Wer schon da war, kommt nicht gerade erst.
        _sawVoiceState = true;
      } else if (others.any((id) => !known.contains(id))) {
        _cue(CallCue.joined);
      } else if (known.any((id) => !others.contains(id))) {
        _cue(CallCue.left);
      }
    }
    final before = state?.hands ?? const [];
    state = state?.copyWith(
      others: others,
      hands: call.hands,
      answeredAt: others.isNotEmpty && session.answeredAt == null
          ? DateTime.now()
          : null,
    );
    for (final user in call.hands) {
      if (user != own && !before.contains(user)) {
        _signal(user, '🖐️', hand: true);
      }
    }
  }

  bool _sawVoiceState = false;

  /// Blendet etwas kurz ein.
  void _signal(String userId, String emoji, {bool hand = false}) {
    final session = state;
    if (session == null) return;
    final signal = CallSignal(_nextSignal++, userId, emoji, hand: hand);
    state = session.copyWith(signals: [...session.signals, signal]);
    late final Timer timer;
    timer = Timer(callSignalTime, () {
      _signalTimers.remove(timer);
      state = state?.copyWith(
        signals: [
          for (final s in state?.signals ?? const <CallSignal>[])
            if (s.id != signal.id) s,
        ],
      );
    });
    _signalTimers.add(timer);
  }

  /// Hebt die eigene Hand oder senkt sie wieder.
  Future<void> toggleHand() async {
    final session = state;
    if (session == null) return;
    final own = ref.read(ownIdProvider(session.roomId));
    if (own == null) return;
    await _tell(
      (core) => core.setCallHand(session.roomId, !session.hands.contains(own)),
      _noHand,
    );
  }

  Future<void> react(String emoji) async {
    final session = state;
    if (session == null) return;
    await _tell(
      (core) => core.sendCallReaction(session.roomId, emoji),
      _noReaction,
    );
  }

  /// Sagt den anderen etwas. Geht es nicht, steht der Grund in der Leiste.
  Future<void> _tell(
    Future<void> Function(MessengerCore) action,
    String error,
  ) async {
    final connection = _connection;
    String? notice;
    try {
      await action(ref.read(coreProvider));
    } on CoreException {
      notice = error;
    }
    if (connection == null || !identical(_connection, connection)) return;
    state = state?.copyWith(notice: () => notice);
  }

  void _startRingback() {
    unawaited(ref.read(ringerProvider).play(CallTone.ringback));
    _ringback = Timer(callRingTime, () {
      _stopRingback();
      state = state?.copyWith(noAnswer: true);
    });
  }

  void _stopRingback() {
    if (_ringback == null) return;
    _ringback?.cancel();
    _ringback = null;
    unawaited(ref.read(ringerProvider).stop());
  }

  /// Merkt sich das Mikrofon und wechselt sofort, wenn ein Anruf läuft.
  Future<void> chooseMicrophone(String? id) async {
    await _remember((s) => s.copyWith(microphone: () => id));
    await _quietly(() => _connection?.selectMicrophone(id));
  }

  /// Merkt sich den Lautsprecher und wechselt sofort, wenn ein Anruf läuft.
  Future<void> chooseSpeaker(String? id) async {
    await _remember((s) => s.copyWith(speaker: () => id));
    await _quietly(() => _connection?.selectSpeaker(id));
  }

  /// Merkt sich die Kamera und wechselt sofort, wenn ein Anruf läuft.
  Future<void> chooseCamera(String? id) async {
    await _remember((s) => s.copyWith(camera: () => id));
    await _quietly(() => _connection?.selectCamera(id));
  }

  Future<void> toggleCamera() async {
    final session = state;
    if (session == null) return;
    final wanted = !session.camera;
    if (wanted && !await ref.read(callMediaProvider).requestCamera()) {
      state = state?.copyWith(notice: () => _noCamera);
      return;
    }
    await _switch((c) => c.setCamera(wanted), _noCamera);
  }

  Future<void> shareScreen(ScreenShare share) async {
    await _switch((c) => c.setScreenShare(share), _noScreen);
    if (state?.notice == null) {
      state = state?.copyWith(sharedSound: () => share.sound);
    }
  }

  /// Ändert während des Teilens, wessen Ton mitgeht.
  Future<void> changeSharedSound(SharedSound sound) async {
    if (state?.sharedSound == null) return;
    await ref.read(soundMixerProvider).updateShare(sound);
    state = state?.copyWith(sharedSound: () => sound);
  }

  /// Merkt sich die Lautstärke der anderen und stellt sie sofort ein.
  Future<void> setVolume(double volume) async {
    await _remember((s) => s.copyWith(callVolume: volume.clamp(0, 2)));
    await _applyVolume();
  }

  /// Wer nichts hören will, hört auch nach dem Verstellen nichts.
  Future<void> _applyVolume() => _quietly(
    () => _connection?.setVolume(
      (state?.deafened ?? false) ? 0 : ref.read(settingsProvider).callVolume,
    ),
  );

  /// Merkt sich, wie laut ein Einzelner sein soll, und stellt es sofort ein.
  Future<void> setPersonVolume(String userId, double volume) async {
    final value = volume.clamp(0.0, 2.0);
    await _remember(
      (s) => s.copyWith(
        personVolumes: {
          for (final e in s.personVolumes.entries)
            if (e.key != userId) e.key: e.value,
          if (value != 1) userId: value,
        },
      ),
    );
    await _quietly(() => _connection?.setPersonVolume(userId, value));
  }

  Future<void> stopScreenShare() async {
    await _switch((c) => c.setScreenShare(null), _noScreen);
    state = state?.copyWith(sharedSound: () => null);
  }

  /// Schaltet ein Bild. Geht es nicht, steht der Grund in der Leiste.
  Future<void> _switch(
    Future<void> Function(CallConnection) action,
    String error,
  ) async {
    final connection = _connection;
    if (connection == null) return;
    String? notice;
    try {
      await action(connection);
    } on CallMediaException catch (e) {
      notice = e.message;
    } catch (_) {
      notice = error;
    }
    if (!identical(_connection, connection)) return;
    state = state?.copyWith(notice: () => notice);
  }

  Future<void> _remember(AppSettings Function(AppSettings) change) => ref
      .read(settingsProvider.notifier)
      .change(change(ref.read(settingsProvider)));

  /// Ein Gerät, das sich nicht einschalten lässt, beendet keinen Anruf.
  Future<void> _quietly(Future<void>? Function() action) async {
    try {
      await action();
    } catch (_) {
      // Es bleibt beim bisherigen Gerät.
    }
  }

  Future<void> toggleMute() async {
    final session = state;
    if (session == null || !session.connected) return;
    // Wer wieder sprechen will, will auch wieder hören.
    if (session.deafened) return _deafen(false, muted: false);
    state = session.copyWith(muted: !session.muted);
    await _tellMicrophone(session.muted ? CallCue.unmuted : CallCue.muted);
  }

  /// Schaltet Ton und Mikrofon zusammen aus. Danach ist das Mikrofon wieder,
  /// wie es war.
  Future<void> toggleDeafen() async {
    final session = state;
    if (session == null || !session.connected) return;
    await _deafen(!session.deafened);
  }

  Future<void> _deafen(bool deafened, {bool? muted}) async {
    state = state?.copyWith(deafened: deafened, muted: muted);
    await _applyVolume();
    await _tellMicrophone(deafened ? CallCue.muted : CallCue.unmuted);
  }

  /// Die Sprechtaste geht herunter oder kommt hoch.
  void talk(bool pressed) {
    _talkEnd?.cancel();
    final session = state;
    if (session == null || !session.connected) return;
    if (pressed) {
      if (session.talking) return;
      state = session.copyWith(talking: true);
      unawaited(_tellMicrophone(null));
    } else {
      _talkEnd = Timer(talkTail, () {
        state = state?.copyWith(talking: false);
        unawaited(_applyMicrophone());
      });
    }
  }

  /// Schaltet das Mikrofon nach Wunsch und sagt, ob es geklappt hat.
  Future<void> _tellMicrophone(CallCue? cue) async {
    final connection = _connection;
    final ok = await _applyMicrophone();
    if (connection == null || !identical(_connection, connection)) return;
    state = state?.copyWith(
      muted: ok ? null : true,
      notice: () => ok ? null : _noMicrophone,
    );
    if (ok && cue != null) _cue(cue);
  }

  bool get _wantsMicrophone {
    final session = state;
    return session != null &&
        !session.muted &&
        !session.deafened &&
        (!ref.read(pushToTalkProvider) || session.talking);
  }

  /// Bringt das Mikrofon auf den gewünschten Stand. `false`: Es ging nicht.
  Future<bool> _applyMicrophone() =>
      _microphoneTurn = _microphoneTurn.then((_) async {
        final connection = _connection;
        final wanted = _wantsMicrophone;
        if (connection == null || wanted == _microphoneOn) return true;
        try {
          await connection.setMicrophone(wanted);
          if (identical(_connection, connection)) _microphoneOn = wanted;
          return true;
        } catch (_) {
          return false;
        }
      });

  Future<void> hangUp() async {
    final session = state;
    if (session == null) return;
    _attempt++;
    if (session.voice && session.connected) _cue(CallCue.left);
    await _end(session.roomId);
  }

  Future<void> _end(String roomId) async {
    state = null;
    _talkEnd?.cancel();
    _microphoneOn = false;
    _microphoneTurn = Future.value(true);
    _sawVoiceState = false;
    _stopRingback();
    _knownKeys.clear();
    unawaited(_videos?.cancel());
    _videos = null;
    unawaited(_people?.cancel());
    _people = null;
    unawaited(_reactions?.cancel());
    _reactions = null;
    for (final timer in _signalTimers) {
      timer.cancel();
    }
    _signalTimers.clear();
    final states = _states;
    final connection = _connection;
    _states = null;
    _connection = null;
    // Nicht darauf warten: Das Ende eines Stroms kann sich hinziehen.
    unawaited(states?.cancel());
    try {
      await connection?.close();
    } catch (_) {
      // Die Verbindung ist ohnehin weg.
    }
    await _leave(roomId);
  }

  /// Nimmt einen überholten Beitritt zurück, außer man ist schon wieder da.
  Future<void> _abandon(String roomId) async {
    if (state?.roomId != roomId) await _leave(roomId);
  }

  Future<void> _leave(String roomId) async {
    try {
      await ref.read(coreProvider).leaveCall(roomId);
    } on CoreException {
      // Ohne Netz meldet der Server die Teilnahme nach kurzer Zeit selbst ab.
    }
  }
}

final callProvider = NotifierProvider<CallController, CallSession?>(
  CallController.new,
);

/// Die Bilder des Anrufs füllen das ganze Fenster.
class StageExpanded extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(callProvider.select((s) => s?.roomId));
    return false;
  }

  void toggle() => state = !state;
}

final stageExpandedProvider = NotifierProvider<StageExpanded, bool>(
  StageExpanded.new,
);

/// Meldet sich, wenn jemand anruft.
final incomingCallsProvider = StreamProvider<IncomingCallInfo>((ref) {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return const Stream.empty();
  final core = ref.watch(coreProvider);
  return mergeAccounts(
    ref,
    watch: (account) => core.watchIncomingCalls(area: account),
    areaOf: (account, call) => ref
        .read(accountRoomsProvider(account))
        .value
        ?.where((r) => r.id == call.roomId)
        .firstOrNull
        ?.area
        ?.area,
  );
});
