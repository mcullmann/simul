import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import 'call_media.dart';

/// Fehler rund um einen Anruf mit einem Text für die Anzeige.
class CallException implements Exception {
  const CallException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Der Anruf, in dem dieses Gerät gerade ist.
class CallSession {
  const CallSession({
    required this.roomId,
    this.connected = false,
    this.muted = false,
    this.others = const [],
    this.answeredAt,
    this.notice,
  });

  final String roomId;

  /// Die Verbindung zum Medienserver steht.
  final bool connected;
  final bool muted;

  /// Matrix-IDs der anderen Teilnehmer.
  final List<String> others;

  /// Seit wann jemand anderes im Anruf ist.
  final DateTime? answeredAt;

  /// Ein Hinweis für die Anrufleiste, zum Beispiel zum Mikrofon.
  final String? notice;

  CallSession copyWith({
    bool? connected,
    bool? muted,
    List<String>? others,
    DateTime? answeredAt,
    String? Function()? notice,
  }) => CallSession(
    roomId: roomId,
    connected: connected ?? this.connected,
    muted: muted ?? this.muted,
    others: others ?? this.others,
    answeredAt: answeredAt ?? this.answeredAt,
    notice: notice != null ? notice() : this.notice,
  );
}

const _noMicrophone = 'Das Mikrofon lässt sich nicht einschalten';

/// Führt höchstens einen Anruf zur selben Zeit.
class CallController extends Notifier<CallSession?> {
  CallConnection? _connection;
  StreamSubscription<CallStateInfo>? _states;
  final Set<String> _knownKeys = {};

  @override
  CallSession? build() {
    // Wer sich abmeldet, legt auf.
    ref.listen(sessionProvider, (_, next) {
      if (next.value == null && state != null) hangUp();
    });
    ref.onDispose(() {
      _states?.cancel();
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
    // Ohne nutzbares Mikrofon bleibt man im Anruf und hört stumm mit.
    final microphone = await _microphone(true);
    if (state?.roomId != roomId) return;
    state = state?.copyWith(
      connected: true,
      muted: !microphone,
      notice: () => microphone ? null : _noMicrophone,
    );
    _states = core.watchCall(roomId).listen(_onState, onError: (_) {});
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
    final own = ref.read(sessionProvider).value?.userId;
    final others = call.participants.where((id) => id != own).toList();
    if (session.others.isNotEmpty && others.isEmpty) {
      // Alle anderen haben aufgelegt.
      await hangUp();
      return;
    }
    if (state?.roomId != session.roomId) return;
    state = state?.copyWith(
      others: others,
      answeredAt: others.isNotEmpty && session.answeredAt == null
          ? DateTime.now()
          : null,
    );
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
    _knownKeys.clear();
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
  return ref.watch(coreProvider).watchIncomingCalls();
});
