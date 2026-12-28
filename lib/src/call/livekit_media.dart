import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

import '../sound/sound_mixer.dart';
import 'call_media.dart';

/// Ton und Bild über LiveKit, Ende-zu-Ende verschlüsselt mit einem Schlüssel je Gerät.
class LiveKitCallMedia implements CallMedia {
  const LiveKitCallMedia([this._mixer = const NativeSoundMixer()]);

  final SoundMixer _mixer;

  @override
  Future<bool> requestMicrophone() => _request(Permission.microphone);

  @override
  Future<bool> requestCamera() => _request(Permission.camera);

  /// Nur unter Android ist vorher zu fragen. Sonst fragt das System selbst,
  /// sobald WebRTC das Gerät öffnet, oder gar nicht.
  static Future<bool> _request(Permission permission) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    return (await permission.request()).isGranted;
  }

  @override
  bool get canShareScreen => _isDesktop;

  @override
  bool get canShareAudio =>
      _isDesktop && defaultTargetPlatform != TargetPlatform.macOS;

  @override
  Stream<List<ScreenSource>> screenSources() {
    const types = [rtc.SourceType.Screen, rtc.SourceType.Window];
    final capturer = rtc.desktopCapturer;
    final sources = <String, rtc.DesktopCapturerSource>{};
    final subscriptions = <StreamSubscription<Object?>>[];
    Timer? timer;
    late final StreamController<List<ScreenSource>> controller;

    void emit([Object? _]) {
      if (controller.isClosed) return;
      controller.add([
        for (final s in sources.values)
          ScreenSource(
            s.id,
            s.name,
            window: s.type == rtc.SourceType.Window,
            thumbnail: s.thumbnail?.isNotEmpty ?? false ? s.thumbnail : null,
          ),
      ]);
    }

    controller = StreamController(
      onListen: () async {
        subscriptions.addAll([
          capturer.onAdded.stream.listen((s) {
            sources[s.id] = s;
            emit();
          }),
          capturer.onRemoved.stream.listen((s) {
            sources.remove(s.id);
            emit();
          }),
          capturer.onNameChanged.stream.listen(emit),
          capturer.onThumbnailChanged.stream.listen(emit),
        ]);
        try {
          for (final s in await capturer.getSources(types: types)) {
            sources[s.id] = s;
          }
          emit();
          if (controller.isClosed) return;
          timer = Timer.periodic(const Duration(seconds: 3), (_) async {
            try {
              await capturer.updateSources(types: types);
            } catch (_) {
              // Es bleibt bei der letzten Liste.
            }
          });
        } catch (_) {
          emit();
        }
      },
      onCancel: () {
        timer?.cancel();
        for (final s in subscriptions) {
          unawaited(s.cancel());
        }
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  @override
  Future<AudioDevices> audioDevices() async {
    // Ohne Tondienst stürzt WebRTC beim Abfragen ab.
    if (!_hasAudioSystem()) return const AudioDevices();
    List<AudioDevice> named(List<lk.MediaDevice> devices) => [
      for (final d in devices)
        if (d.deviceId.isNotEmpty)
          AudioDevice(d.deviceId, d.label.isEmpty ? d.deviceId : d.label),
    ];
    return AudioDevices(
      inputs: _canSelectInput
          ? named(await lk.Hardware.instance.audioInputs())
          : const [],
      outputs: _canSelectOutput
          ? named(await lk.Hardware.instance.audioOutputs())
          : const [],
      cameras: kIsWeb
          ? const []
          : named(await lk.Hardware.instance.videoInputs()),
    );
  }

  @override
  Future<CallConnection> connect({
    required String url,
    required String token,
    required String identity,
    required Uint8List key,
    required int keyIndex,
  }) async {
    if (!_hasAudioSystem()) {
      throw const CallMediaException(
        'Auf diesem Rechner gibt es kein Tongerät',
      );
    }
    _TolerantConnectivity.install();
    // Werte wie bei Element Call, damit beide Seiten gleich rechnen.
    final keys = await lk.BaseKeyProvider.create(
      sharedKey: false,
      ratchetWindowSize: 10,
      keyRingSize: 256,
    );
    await keys.setRawKey(key, participantId: identity, keyIndex: keyIndex);
    final room = lk.Room(
      roomOptions: lk.RoomOptions(
        encryption: lk.E2EEOptions(keyProvider: keys),
        // Nur so große Bilder laden und senden, wie jemand sie anzeigt.
        adaptiveStream: true,
        dynacast: true,
      ),
    );
    try {
      await room.connect(url, token);
    } catch (_) {
      await room.dispose();
      rethrow;
    }
    return _LiveKitConnection(room, keys, identity, _mixer);
  }
}

/// Auf dem Handy bestimmt das System das Mikrofon, auf dem iPhone auch den
/// Lautsprecher.
bool get _canSelectInput => _isDesktop;

bool get _isDesktop =>
    !kIsWeb &&
    defaultTargetPlatform != TargetPlatform.android &&
    defaultTargetPlatform != TargetPlatform.iOS;

bool get _canSelectOutput =>
    !kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;

/// Unter Linux beendet WebRTC die ganze App, wenn es weder ein Tongerät noch
/// einen Tondienst (PulseAudio, PipeWire) findet. Deshalb vorher nachsehen.
bool _hasAudioSystem() {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) return true;
  bool exists(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
  final env = Platform.environment;
  if ((env['PULSE_SERVER'] ?? '').isNotEmpty) return true;
  final runtime = env['XDG_RUNTIME_DIR'];
  if (runtime != null &&
      (exists('$runtime/pulse/native') || exists('$runtime/pipewire-0'))) {
    return true;
  }
  try {
    return Directory('/dev/snd').listSync().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}

const _noSharedSound =
    'Der Ton lässt sich nicht teilen. Ohne Ton geht es weiterhin.';

class _LiveKitConnection implements CallConnection {
  _LiveKitConnection(this._room, this._keys, this._identity, this._mixer) {
    _listener = _room.createListener()
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (!_closed.isCompleted) _closed.complete();
      })
      ..on<lk.TrackSubscribedEvent>((event) {
        _update(event);
        unawaited(
          _applyVolume(event.track, _userOf(event.participant.identity)),
        );
      })
      ..on<lk.TrackUnsubscribedEvent>(_update)
      ..on<lk.LocalTrackPublishedEvent>(_update)
      ..on<lk.LocalTrackUnpublishedEvent>((event) {
        _update(event);
        // Auch wenn das geteilte Fenster von selbst zugeht.
        if (event.publication.source == lk.TrackSource.screenShareVideo) {
          unawaited(_mixer.stopShare());
        }
      })
      ..on<lk.TrackMutedEvent>(_update)
      ..on<lk.TrackUnmutedEvent>(_update)
      ..on<lk.ParticipantDisconnectedEvent>(_update)
      ..on<lk.ParticipantConnectedEvent>(_updatePeople)
      ..on<lk.ActiveSpeakersChangedEvent>(_updatePeople);
  }

  final lk.Room _room;
  final lk.BaseKeyProvider _keys;
  final String _identity;
  final SoundMixer _mixer;
  late final lk.EventsListener<lk.RoomEvent> _listener;
  final _closed = Completer<void>();
  bool _closing = false;

  @override
  Future<void> get closed => _closed.future;

  @override
  Future<void> setKey(String identity, int index, Uint8List key) async {
    await _keys.setRawKey(key, participantId: identity, keyIndex: index);
    // Welcher Schlüssel eines anderen gilt, steht in jedem seiner Pakete.
    // Beim eigenen muss der Umstieg ausdrücklich erfolgen.
    if (identity == _identity) {
      await _room.e2eeManager?.setKeyIndex(
        index,
        participantIdentity: identity,
      );
    }
  }

  @override
  Future<void> setMicrophone(bool enabled) async {
    await _room.localParticipant?.setMicrophoneEnabled(enabled);
  }

  double _volume = 1;

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    await _applyVolumes();
  }

  final _personVolumes = <String, double>{};

  @override
  Future<void> setPersonVolume(String userId, double volume) async {
    _personVolumes[userId] = volume;
    await _applyVolumes(only: userId);
  }

  Future<void> _applyVolumes({String? only}) async {
    for (final participant in [..._room.remoteParticipants.values]) {
      final user = _userOf(participant.identity);
      if (only != null && user != only) continue;
      for (final publication in [...participant.audioTrackPublications]) {
        if (publication.track case final track?) {
          await _applyVolume(track, user);
        }
      }
    }
  }

  Future<void> _applyVolume(lk.Track track, String userId) async {
    if (track is! lk.RemoteAudioTrack) return;
    try {
      await rtc.Helper.setVolume(
        _volume * (_personVolumes[userId] ?? 1),
        track.mediaStreamTrack,
      );
    } catch (_) {
      // Die Spur ist gerade weggefallen.
    }
  }

  final _videos = StreamController<List<CallVideo>>.broadcast();

  @override
  Stream<List<CallVideo>> get videos => _videos.stream;

  final _people = StreamController<Map<String, CallPerson>>.broadcast();

  @override
  Stream<Map<String, CallPerson>> get people => _people.stream;

  void _updatePeople(Object _) {
    if (_people.isClosed) return;
    final people = <String, CallPerson>{};
    for (final participant in <lk.Participant>[
      ..._room.remoteParticipants.values,
      ?_room.localParticipant,
    ]) {
      final user = _userOf(participant.identity);
      final muted = !participant.isMicrophoneEnabled();
      final before = people[user];
      // Wer mit zwei Geräten da ist, erscheint nur einmal.
      people[user] = CallPerson(
        muted: muted && (before?.muted ?? true),
        speaking: participant.isSpeaking || (before?.speaking ?? false),
      );
    }
    _people.add(people);
  }

  void _update(Object event) {
    _updatePeople(event);
    if (_videos.isClosed) return;
    _videos.add([
      for (final participant in <lk.Participant>[
        ..._room.remoteParticipants.values,
        ?_room.localParticipant,
      ])
        for (final publication in participant.videoTrackPublications)
          if (publication.track case final lk.VideoTrack track?
              when !publication.muted)
            _LiveKitVideo(
              track,
              id: publication.sid,
              userId: _userOf(participant.identity),
              own: participant is lk.LocalParticipant,
              screen: publication.source == lk.TrackSource.screenShareVideo,
            ),
    ]);
  }

  /// Die Teilnehmerkennung ist die Matrix-ID, ein Doppelpunkt und das Gerät.
  static String _userOf(String identity) {
    final end = identity.lastIndexOf(':');
    return end < 0 ? identity : identity.substring(0, end);
  }

  @override
  Future<void> setCamera(bool enabled) async {
    await _room.localParticipant?.setCameraEnabled(enabled);
  }

  @override
  Future<void> setScreenShare(ScreenShare? share) async {
    final participant = _room.localParticipant;
    if (participant == null) return;
    if (share == null) {
      await participant.setScreenShareEnabled(false);
      await _mixer.stopShare();
      return;
    }
    final (encoding, preference) = switch (share.quality) {
      ScreenQuality.text => (
        const lk.VideoEncoding(maxBitrate: 4000000, maxFramerate: 15),
        lk.DegradationPreference.maintainResolution,
      ),
      ScreenQuality.video => (
        const lk.VideoEncoding(maxBitrate: 6000000, maxFramerate: 30),
        lk.DegradationPreference.balanced,
      ),
      ScreenQuality.game => (
        const lk.VideoEncoding(maxBitrate: 10000000, maxFramerate: 60),
        lk.DegradationPreference.maintainFramerate,
      ),
    };
    final options = lk.ScreenShareCaptureOptions(
      sourceId: share.sourceId,
      maxFrameRate: encoding.maxFramerate.toDouble(),
      params: lk.VideoParameters(
        dimensions: const lk.VideoDimensions(1920, 1080),
        encoding: encoding,
      ),
    );
    final sound = share.sound;
    final choose = sound != null && _mixer.canChooseShared;
    if (choose && !await _mixer.startShare(sound)) {
      await _mixer.stopShare();
      throw const CallMediaException(_noSharedSound);
    }
    final List<lk.LocalTrack> tracks;
    try {
      tracks = sound != null
          ? await lk.LocalVideoTrack.createScreenShareTracksWithAudio(options)
          : [await lk.LocalVideoTrack.createScreenShareTrack(options)];
    } catch (_) {
      await _mixer.stopShare();
      rethrow;
    }
    // Bis die Aufnahme umgehängt ist, hört sie alles, auch den Anruf. Vorher
    // darf davon nichts hinausgehen.
    if (choose &&
        !(tracks.any((t) => t is lk.LocalAudioTrack) &&
            await _mixer.attachShare())) {
      for (final track in tracks) {
        await track.stop();
      }
      await _mixer.stopShare();
      throw const CallMediaException(_noSharedSound);
    }
    var published = 0;
    try {
      for (final track in tracks) {
        if (track is lk.LocalVideoTrack) {
          await participant.publishVideoTrack(
            track,
            publishOptions: _room.roomOptions.defaultVideoPublishOptions
                .copyWith(
                  screenShareEncoding: encoding,
                  degradationPreference: preference,
                ),
          );
        } else if (track is lk.LocalAudioTrack) {
          await participant.publishAudioTrack(
            track,
            // Musik und Filme statt Sprache: mehr Bandbreite, keine Pausen.
            publishOptions: const lk.AudioPublishOptions(
              name: 'screenshare-audio',
              encoding: lk.AudioEncoding.presetMusicHighQualityStereo,
              dtx: false,
            ),
          );
        }
        published++;
      }
    } catch (_) {
      // Nichts darf unbemerkt weiter aufnehmen.
      for (final track in tracks.skip(published)) {
        await track.stop();
      }
      await participant.setScreenShareEnabled(false);
      await _mixer.stopShare();
      rethrow;
    }
  }

  @override
  Future<void> selectCamera(String? id) async {
    final device = _find(await lk.Hardware.instance.videoInputs(), id);
    if (device != null) await _room.setVideoInputDevice(device);
  }

  @override
  Future<void> selectMicrophone(String? id) async {
    if (!_canSelectInput) return;
    final device = _find(await lk.Hardware.instance.audioInputs(), id);
    if (device == null) return;
    await _room.setAudioInputDevice(device);
    final track = _room.localParticipant
        ?.getTrackPublicationBySource(lk.TrackSource.microphone)
        ?.track;
    // Sonst käme nach dem nächsten Stummschalten das alte Gerät zurück.
    if (track is lk.LocalAudioTrack) await track.setDeviceId(device.deviceId);
  }

  @override
  Future<void> selectSpeaker(String? id) async {
    if (!_canSelectOutput) return;
    final device = _find(await lk.Hardware.instance.audioOutputs(), id);
    if (device != null) await _room.setAudioOutputDevice(device);
  }

  /// Das gewünschte Gerät, sonst das erste: Das ist die Vorgabe des Systems.
  static lk.MediaDevice? _find(List<lk.MediaDevice> devices, String? id) =>
      devices.where((d) => d.deviceId == id).firstOrNull ?? devices.firstOrNull;

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    await _listener.dispose();
    unawaited(_videos.close());
    unawaited(_people.close());
    await _room.disconnect();
    await _room.dispose();
    await _mixer.stopShare();
  }
}

class _LiveKitVideo implements CallVideo {
  const _LiveKitVideo(
    this._track, {
    required this.id,
    required this.userId,
    required this.own,
    required this.screen,
  });

  final lk.VideoTrack _track;
  @override
  final String id;
  @override
  final String userId;
  @override
  final bool own;
  @override
  final bool screen;

  @override
  Widget view() => lk.VideoTrackRenderer(
    _track,
    // Beim Bildschirm zählt jede Ecke, bei der Kamera das volle Bild.
    fit: screen ? lk.VideoViewFit.contain : lk.VideoViewFit.cover,
    mirrorMode: own && !screen
        ? lk.VideoViewMirrorMode.mirror
        : lk.VideoViewMirrorMode.off,
  );
}

/// LiveKit fragt vor dem Verbinden nach der Art des Netzes. Unter Linux geht
/// das nur mit NetworkManager; fehlt er, scheiterte sonst jeder Anruf. Dann
/// gilt das Netz einfach als vorhanden.
class _TolerantConnectivity extends ConnectivityPlatform {
  _TolerantConnectivity(this._inner);

  final ConnectivityPlatform _inner;
  bool _unavailable = false;

  static void install() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) return;
    final current = ConnectivityPlatform.instance;
    if (current is _TolerantConnectivity) return;
    ConnectivityPlatform.instance = _TolerantConnectivity(current);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    if (_unavailable) return const [ConnectivityResult.other];
    try {
      // Ohne erreichbaren System-Bus wirft die Abfrage ihren Fehler an einer
      // Stelle, an der ihn niemand fangen kann. Deshalb vorher anklopfen.
      final bus = await Socket.connect(
        InternetAddress(
          '/var/run/dbus/system_bus_socket',
          type: InternetAddressType.unix,
        ),
        0,
        timeout: const Duration(seconds: 2),
      );
      bus.destroy();
      return await _inner.checkConnectivity();
    } catch (_) {
      _unavailable = true;
      return const [ConnectivityResult.other];
    }
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _unavailable
      ? const Stream.empty()
      : _inner.onConnectivityChanged.handleError((Object _) {});
}
