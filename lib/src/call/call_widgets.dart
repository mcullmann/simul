import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/area_accounts.dart';
import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../lock/app_lock.dart';
import '../core/messenger_core.dart';
import '../notify/notifier.dart';
import '../settings/settings.dart';
import '../plugin/areas.dart';
import '../skin/skin.dart';
import '../sound/sound_dialog.dart';
import '../sound/sound_mixer.dart';
import 'audio_devices.dart';
import 'call_controller.dart';
import 'call_media.dart';
import 'call_people.dart';
import 'call_stage.dart';
import 'screen_share_dialog.dart';
import 'ringer.dart';
import '../voicechannel/voice_panel.dart';
import '../voicechannel/voice_stage.dart';

/// Rahmen um die Startseite: zeigt oben die Anrufleiste, solange ein Anruf
/// läuft, und meldet eingehende Anrufe.
class CallHost extends ConsumerStatefulWidget {
  const CallHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CallHost> createState() => _CallHostState();
}

class _CallHostState extends ConsumerState<CallHost> {
  bool _ringing = false;

  Future<void> _onRing(IncomingCallInfo call) async {
    // Nicht doppelt klingeln, und nicht für den Anruf, in dem man schon ist.
    // In einem Sprachkanal sitzt man oft stundenlang, da soll es klingeln.
    if (_ringing) return;
    final current = ref.read(callProvider);
    if (current != null && (!current.voice || current.roomId == call.roomId)) {
      return;
    }
    final room = ref.read(roomProvider(call.roomId));
    if (!mayRing(ref, room)) return;
    _ringing = true;
    // Hinter der Sperre bleibt auch der Name verborgen.
    final locked = ref.read(appLockProvider).locked;
    if (room?.area?.area case final area?) {
      unawaited(
        ref
            .read(areaNotesProvider)
            .show(
              area,
              payload: call.roomId,
              title: call.roomName,
              text: 'Eingehender Anruf',
              call: true,
            ),
      );
    } else if (ref.read(settingsProvider).notifications) {
      unawaited(
        ref
            .read(systemNotifierProvider)
            .show(
              roomId: call.roomId,
              title: locked ? 'Simul' : call.roomName,
              body: 'Eingehender Anruf',
              call: true,
            ),
      );
    }
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _IncomingCallDialog(call: call),
    );
    _ringing = false;
    if (accepted != true || !mounted) return;
    try {
      await ref.read(callProvider.notifier).start(call.roomId);
    } on CallException catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(e.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(incomingCallsProvider, (_, next) {
      final call = next.value;
      if (call != null && !next.isLoading) _onRing(call);
    });
    final session = ref.watch(callProvider);
    final members = session == null
        ? const <MemberInfo>[]
        : ref.watch(membersProvider(session.roomId)).value ??
              const <MemberInfo>[];
    final voice = session?.voice ?? false;
    // Im Sprachkanal übernimmt das die Leiste unter der Liste, wenn sie da ist.
    final bar = session != null && !(voice && ref.watch(voicePanelProvider));
    final expanded = ref.watch(stageExpandedProvider);
    // Die Startseite bleibt immer an derselben Stelle im Baum, sonst ginge
    // beim Ein- und Ausblenden der Leiste ihr Zustand verloren.
    return Column(
      children: [
        if (bar) _CallBar(session: session),
        Expanded(
          key: const ValueKey('call-host-content'),
          child: LayoutBuilder(
            builder: (context, box) {
              final stage =
                  session != null && !voice && session.videos.isNotEmpty;
              final height = expanded ? box.maxHeight : box.maxHeight * 0.45;
              return Stack(
                children: [
                  Positioned.fill(
                    key: const ValueKey('call-host-page'),
                    // Ganz groß verdeckt das Bild die Seite, sie behält
                    // darunter aber ihre Größe.
                    top: stage ? box.maxHeight * 0.45 : 0,
                    // Die Leiste liegt schon unter der Statuszeile.
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: bar,
                      child: widget.child,
                    ),
                  ),
                  if (stage)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: height,
                      child: CallStage(
                        videos: session.videos,
                        nameOf: (video) =>
                            callName(members, video.userId, own: video.own),
                        people: session.people,
                        hands: session.hands,
                        expanded: expanded,
                        onToggleExpanded: ref
                            .read(stageExpandedProvider.notifier)
                            .toggle,
                      ),
                    ),
                  if (voice && expanded)
                    Positioned.fill(child: VoiceStage(roomId: session!.roomId)),
                  if (session != null)
                    Positioned(
                      left: 16,
                      top: 12,
                      child: CallSignalsOverlay(session: session),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Beginnt mit dem Teilen des Bildschirms oder hört damit auf.
Future<void> toggleScreenShare(BuildContext context, WidgetRef ref) async {
  final session = ref.read(callProvider);
  if (session == null) return;
  final calls = ref.read(callProvider.notifier);
  if (session.sharing) return calls.stopScreenShare();
  final share = await showScreenShareDialog(
    context,
    strangers: ref.read(roomProvider(session.roomId))?.area != null,
  );
  if (share != null) await calls.shareScreen(share);
}

class _CallBar extends ConsumerWidget {
  const _CallBar({required this.session});

  final CallSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final room = ref.watch(roomProvider(session.roomId));
    final name = room?.name ?? '';
    final heading = session.voice
        ? 'Sprachkanal $name'
        : (room?.isDirect ?? true)
        ? 'Anruf mit $name'
        : 'Anruf in $name';
    final answeredAt = session.answeredAt;
    final style = TextStyle(
      color: skin.onAccent.withValues(alpha: 0.85),
      fontSize: 12,
    );

    final own = ref.watch(ownIdProvider(session.roomId));
    final raised = session.hands.contains(own);
    final title = <Widget>[
      Icon(
        session.voice ? Icons.volume_up : Icons.call,
        color: skin.onAccent,
        size: 20,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              heading,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.onAccent,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (session.notice case final notice?)
              Text(notice, style: style)
            else if (!session.connected)
              Text('Verbinde …', style: style)
            else if (answeredAt != null)
              _Duration(since: answeredAt, style: style)
            else
              Text(
                session.noAnswer ? 'Keine Antwort' : 'Es klingelt …',
                style: style,
              ),
          ],
        ),
      ),
    ];
    final buttons = <Widget>[
      IconButton(
        key: const Key('call-mute'),
        tooltip: session.silent
            ? 'Mikrofon einschalten'
            : 'Mikrofon ausschalten',
        color: skin.onAccent,
        onPressed: session.connected
            ? ref.read(callProvider.notifier).toggleMute
            : null,
        icon: Icon(session.silent ? Icons.mic_off : Icons.mic),
      ),
      if (session.voice)
        IconButton(
          key: const Key('call-deafen'),
          tooltip: session.deafened ? 'Wieder hören' : 'Nichts mehr hören',
          color: skin.onAccent,
          onPressed: session.connected
              ? ref.read(callProvider.notifier).toggleDeafen
              : null,
          icon: Icon(session.deafened ? Icons.headset_off : Icons.headset),
        ),
      IconButton(
        key: const Key('call-camera'),
        tooltip: session.camera ? 'Kamera ausschalten' : 'Kamera einschalten',
        color: skin.onAccent,
        onPressed: session.connected
            ? ref.read(callProvider.notifier).toggleCamera
            : null,
        icon: Icon(session.camera ? Icons.videocam : Icons.videocam_off),
      ),
      if (ref.watch(callMediaProvider).canShareScreen)
        IconButton(
          key: const Key('call-screen'),
          tooltip: session.sharing
              ? 'Bildschirm nicht mehr teilen'
              : 'Bildschirm teilen',
          color: skin.onAccent,
          onPressed: session.connected
              ? () => toggleScreenShare(context, ref)
              : null,
          icon: Icon(
            session.sharing
                ? Icons.stop_screen_share
                : Icons.screen_share_outlined,
          ),
        ),
      if (session.sharing &&
          session.sharedSound != null &&
          ref.watch(settingsProvider.select((s) => s.chooseSharedSound)) &&
          ref.watch(soundMixerProvider).canChooseShared)
        IconButton(
          key: const Key('call-shared-sound'),
          tooltip: 'Welcher Ton geht mit?',
          color: skin.onAccent,
          onPressed: () => chooseSharedSound(context, ref),
          icon: const Icon(Icons.speaker_group_outlined),
        ),
      if (ref.watch(settingsProvider.select((s) => s.soundMixer)))
        IconButton(
          key: const Key('call-mixer'),
          tooltip: 'Ton-Mischer',
          color: skin.onAccent,
          onPressed: () => toggleSoundDialog(context),
          icon: const Icon(Icons.tune),
        ),
      IconButton(
        key: const Key('call-devices'),
        tooltip: session.voice ? 'Sprechen einstellen' : 'Geräte auswählen',
        color: skin.onAccent,
        onPressed: session.connected
            ? () => session.voice
                  ? showVoiceSettings(context)
                  : showAudioDevicesDialog(context)
            : null,
        icon: const Icon(Icons.headset_mic_outlined),
      ),
      // Im Sprachkanal redet man einfach, und wer da ist, steht in der Ansicht.
      if (!session.voice)
        IconButton(
          key: const Key('call-hand'),
          tooltip: raised ? 'Hand senken' : 'Hand heben',
          color: skin.onAccent,
          isSelected: raised,
          onPressed: session.connected
              ? ref.read(callProvider.notifier).toggleHand
              : null,
          icon: const Icon(Icons.back_hand_outlined),
          selectedIcon: Icon(Icons.back_hand, color: skin.onAccent),
        ),
      CallReactButton(enabled: session.connected, color: skin.onAccent),
      if (!session.voice)
        IconButton(
          key: const Key('call-people'),
          tooltip: 'Teilnehmer',
          color: skin.onAccent,
          onPressed: session.connected
              ? () => showCallPeople(context, session.roomId)
              : null,
          icon: Badge(
            isLabelVisible: session.hands.isNotEmpty,
            label: Text('${session.hands.length}'),
            child: const Icon(Icons.people_outline),
          ),
        ),
    ];
    final hangUp = IconButton.filled(
      key: const Key('call-hangup'),
      tooltip: 'Auflegen',
      style: IconButton.styleFrom(
        backgroundColor: skin.danger,
        foregroundColor: Colors.white,
      ),
      onPressed: ref.read(callProvider.notifier).hangUp,
      icon: const Icon(Icons.call_end),
    );

    return Material(
      key: const Key('call-bar'),
      color: skin.accent,
      child: SafeArea(
        bottom: false,
        child: InkWell(
          onTap: () =>
              context.go('/room/${Uri.encodeComponent(session.roomId)}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: LayoutBuilder(
              builder: (context, box) {
                // Schmal bekommen die Knöpfe eine eigene Zeile.
                final narrow = box.maxWidth < 620;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [...title, if (!narrow) ...buttons, hangUp]),
                    if (narrow)
                      Wrap(alignment: WrapAlignment.center, children: buttons),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Die Gesprächsdauer, jede Sekunde neu.
class _Duration extends StatefulWidget {
  const _Duration({required this.since, required this.style});

  final DateTime since;
  final TextStyle style;

  @override
  State<_Duration> createState() => _DurationState();
}

class _DurationState extends State<_Duration> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = DateTime.now().difference(widget.since).inSeconds;
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = seconds ~/ 3600;
    final rest = '${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
    return Text(
      hours > 0 ? '$hours:$rest' : rest,
      key: const Key('call-duration'),
      style: widget.style,
    );
  }
}

final _callStateProvider = StreamProvider.autoDispose
    .family<CallStateInfo, String>(
      (ref, roomId) => ref.watch(coreProvider).watchCall(roomId),
    );

class _IncomingCallDialog extends ConsumerStatefulWidget {
  const _IncomingCallDialog({required this.call});

  final IncomingCallInfo call;

  @override
  ConsumerState<_IncomingCallDialog> createState() =>
      _IncomingCallDialogState();
}

class _IncomingCallDialogState extends ConsumerState<_IncomingCallDialog> {
  late final Timer _timeout;
  late final Ringer _ringer;
  bool _sawCall = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(callRingTime, () => _close(false));
    _ringer = ref.read(ringerProvider);
    if (ref.read(settingsProvider).ringtone) {
      unawaited(_ringer.play(CallTone.ringtone));
    }
  }

  @override
  void dispose() {
    _timeout.cancel();
    unawaited(_ringer.stop());
    super.dispose();
  }

  void _close(bool accepted) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(accepted);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final call = widget.call;
    final running = ref.watch(roomProvider(call.roomId))?.hasCall ?? false;
    if (running) {
      _sawCall = true;
    } else if (_sawCall) {
      // Der Anrufer hat aufgelegt.
      WidgetsBinding.instance.addPostFrameCallback((_) => _close(false));
    }
    // Auf einem anderen eigenen Gerät angenommen: hier aufhören.
    ref.listen(_callStateProvider(call.roomId), (_, next) {
      final own = ref.read(ownIdProvider(call.roomId));
      if (next.value?.participants.contains(own) ?? false) _close(false);
    });
    final group = call.roomName != call.callerName;

    return AlertDialog(
      icon: Icon(Icons.call, color: skin.accent, size: 32),
      title: Text('${call.callerName} ruft an'),
      content: group ? Text(call.roomName, textAlign: TextAlign.center) : null,
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      buttonPadding: const EdgeInsets.symmetric(horizontal: 16),
      actions: [
        FilledButton.icon(
          key: const Key('call-decline'),
          style: FilledButton.styleFrom(
            backgroundColor: skin.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => _close(false),
          icon: const Icon(Icons.call_end),
          label: const Text('Ablehnen'),
        ),
        FilledButton.icon(
          key: const Key('call-accept'),
          onPressed: () => _close(true),
          icon: const Icon(Icons.call),
          label: const Text('Annehmen'),
        ),
      ],
    );
  }
}

/// Der Hörer in der Kopfzeile eines Chats.
class CallButton extends ConsumerWidget {
  const CallButton({super.key, required this.roomId, required this.running});

  final String roomId;

  /// Im Raum läuft schon ein Anruf.
  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final busy = ref.watch(callProvider) != null;
    Future<void> call() async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await ref.read(callProvider.notifier).start(roomId);
      } on CallException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    return IconButton(
      key: const Key('call-button'),
      tooltip: running ? 'Anruf beitreten' : 'Anrufen',
      color: running ? skin.accent : null,
      onPressed: busy ? null : call,
      icon: Icon(running ? Icons.phone_in_talk : Icons.call_outlined),
    );
  }
}
