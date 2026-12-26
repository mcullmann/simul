import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../plugin/area_accounts.dart';
import '../settings/settings.dart';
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
    this.connected = false,
    this.muted = false,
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

  /// Die Verbindung zum Medienserver steht.
  final bool connected;
  final bool muted;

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

  bool get camera => videos.any((v) => v.own && !v.screen);
  bool get sharing => videos.any((v) => v.own && v.screen);

  /// Ein Hinweis für die Anrufleiste, zum Beispiel zum Mikrofon.
  final String? notice;

  /// Wessen Ton gerade mit dem Bildschirm geteilt wird. `null`: keiner.
  final SharedSound? sharedSound;

  CallSession copyWith({
    bool? connected,
    bool? muted,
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
    connected: connected ?? this.connected,
    muted: muted ?? this.muted,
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

  /// Läuft, solange das Freizeichen zu hören ist.
  Timer? _ringback;

  @override
  CallSession? build() {
    // Wer sich abmeldet, legt auf.
    ref.listen(sessionProvider, (_, next) {
      if (next.value == null && state != null) hangUp();
    });
    final ringer = ref.read(ringerProvider);
    ref.onDispose(() {
      if (_ringback != null) {
        _ringback?.cancel();
        ringer.stop();
      }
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

  /// Beginnt den Anruf im Raum oder tritt ihm bei.
  Future<void> start(String roomId) async {
    final current = state;
    if (current != null) {
      if (current.roomId == roomId) return;
      throw const CallException('Du bist schon in einem Anruf');
    }
    final media = ref.read(callMediaProvider);
    final core = ref.read(coreProvider);
    if (!await media.requestMicrophone()) {
      throw const CallException('Ohne Mikrofon ist kein Anruf möglich');
    }
    state = CallSession(roomId: roomId);

    final CallAccessInfo access;
    try {
      access = await core.joinCall(roomId);
    } on CoreException catch (e) {
      state = null;
      throw CallException(e.message);
    }
    try {
      final connection = await media.connect(
        url: access.sfuUrl,
        token: access.token,
        identity: access.identity,
        key: access.key,
        keyIndex: access.keyIndex,
      );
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
      await _end(roomId);
      throw CallException(e.message);
    } catch (_) {
      await _end(roomId);
      throw const CallException('Der Anruf konnte nicht verbunden werden');
    }
    // Inzwischen aufgelegt (zum Beispiel abgemeldet)?
    if (state?.roomId != roomId) return;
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
    // Ohne nutzbares Mikrofon bleibt man im Anruf und hört stumm mit.
    final volume = ref.read(settingsProvider).callVolume;
    if (volume != 1) await _quietly(() => _connection?.setVolume(volume));
    final microphone = await _microphone(true);
    if (state?.roomId != roomId) return;
    state = state?.copyWith(
      connected: true,
      muted: !microphone,
      notice: () => microphone ? null : _noMicrophone,
    );
    _states = core.watchCall(roomId).listen(_onState, onError: (_) {});
    _reactions = core
        .watchCallReactions(roomId)
        .listen((r) => _signal(r.userId, r.emoji), onError: (_) {});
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
    if (session.others.isNotEmpty && others.isEmpty) {
      // Alle anderen haben aufgelegt.
      await hangUp();
      return;
    }
    if (state?.roomId != session.roomId) return;
    if (others.isNotEmpty) {
      _stopRingback();
    } else if (session.answeredAt == null &&
        !session.noAnswer &&
        _ringback == null) {
      _startRingback();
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
    await _quietly(
      () => _connection?.setVolume(ref.read(settingsProvider).callVolume),
    );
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
    final connection = _connection;
    if (session == null || connection == null) return;
    final wanted = session.muted;
    final ok = await _microphone(wanted);
    if (state?.roomId != session.roomId) return;
    state = state?.copyWith(
      muted: ok ? !wanted : session.muted,
      notice: () => ok ? null : _noMicrophone,
    );
  }

  /// Schaltet das Mikrofon. `false` heißt: Es ging nicht.
  Future<bool> _microphone(bool enabled) async {
    try {
      await _connection?.setMicrophone(enabled);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> hangUp() async {
    final session = state;
    if (session == null) return;
    await _end(session.roomId);
  }

  Future<void> _end(String roomId) async {
    state = null;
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
