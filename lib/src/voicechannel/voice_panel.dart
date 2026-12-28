import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../call/audio_devices.dart';
import '../call/call_controller.dart';
import '../call/call_media.dart';
import '../call/call_widgets.dart';
import '../chat/chat_providers.dart';
import '../community/community_providers.dart';
import '../emoji/emoji_text.dart';
import '../settings/settings.dart';
import '../shortcuts/key_button.dart';
import '../shortcuts/key_combo.dart';
import '../skin/skin.dart';
import '../sound/sound_dialog.dart';
import 'voice_people.dart';

/// Ob gerade irgendwo Platz für die Sprachleiste unter der Liste ist. Sonst
/// steht oben die gewöhnliche Anrufleiste.
class VoicePanelPlaces extends Notifier<bool> {
  int _places = 0;

  @override
  bool build() => false;

  void add(int by) {
    if (!ref.mounted) return;
    _places += by;
    state = _places > 0;
  }
}

final voicePanelProvider = NotifierProvider<VoicePanelPlaces, bool>(
  VoicePanelPlaces.new,
);

/// Zeigt unter der Chat- oder Kanalliste die Sprachleiste, solange man in einem
/// Sprachkanal sitzt.
class VoicePanelHost extends ConsumerStatefulWidget {
  const VoicePanelHost({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  ConsumerState<VoicePanelHost> createState() => _VoicePanelHostState();
}

class _VoicePanelHostState extends ConsumerState<VoicePanelHost> {
  late final _places = ref.read(voicePanelProvider.notifier);

  /// Während des Aufbaus darf sich nichts ändern, deshalb gleich danach.
  void _tell(int by) => scheduleMicrotask(() => _places.add(by));

  @override
  void initState() {
    super.initState();
    _places;
    if (widget.enabled) _tell(1);
  }

  @override
  void didUpdateWidget(VoicePanelHost old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) _tell(widget.enabled ? 1 : -1);
  }

  @override
  void dispose() {
    if (widget.enabled) _tell(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final voice = ref.watch(callProvider.select((s) => s?.voice ?? false));
    return Column(
      children: [
        Expanded(child: widget.child),
        if (widget.enabled && voice) const VoicePanel(),
      ],
    );
  }
}

/// Der laufende Sprachkanal: wo man ist, und alles zum Umschalten.
class VoicePanel extends ConsumerWidget {
  const VoicePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(callProvider);
    if (session == null) return const SizedBox.shrink();
    final skin = context.skin;
    final calls = ref.read(callProvider.notifier);
    final channel = ref.watch(roomProvider(session.roomId))?.name ?? '';
    final community = ref.watch(
      communitiesProvider.select(
        (all) => all.value
            ?.where((c) => c.rooms.contains(session.roomId))
            .firstOrNull
            ?.name,
      ),
    );
    final hint = _hint(ref, session);
    final muted = TextStyle(color: skin.textMuted, fontSize: 12);

    Widget button({
      required String id,
      required IconData icon,
      required String label,
      required VoidCallback onPressed,
      bool off = false,
      bool on = false,
    }) => IconButton(
      key: Key(id),
      tooltip: label,
      visualDensity: VisualDensity.compact,
      color: off
          ? skin.danger
          : on
          ? voiceGreen
          : skin.text,
      onPressed: session.connected ? onPressed : null,
      icon: Icon(icon, size: 20),
    );

    return Material(
      key: const Key('voice-panel'),
      color: skin.surfaceRaised,
      shape: Border(top: BorderSide(color: skin.divider)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const Key('voice-panel-open'),
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                      onTap: () => context.go(
                        '/room/${Uri.encodeComponent(session.roomId)}',
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.graphic_eq,
                                size: 16,
                                color: session.connected
                                    ? voiceGreen
                                    : skin.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  session.connected
                                      ? 'Verbunden'
                                      : 'Verbinde …',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: skin.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          EmojiText(
                            [channel, ?community].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('call-hangup'),
                    tooltip: 'Sprachkanal verlassen',
                    color: skin.danger,
                    onPressed: calls.hangUp,
                    icon: const Icon(Icons.call_end),
                  ),
                ],
              ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      hint,
                      key: const Key('voice-panel-hint'),
                      style: muted,
                    ),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  button(
                    id: 'call-mute',
                    icon: session.silent ? Icons.mic_off : Icons.mic,
                    label: session.silent
                        ? 'Mikrofon einschalten'
                        : 'Mikrofon ausschalten',
                    off: session.silent,
                    on: session.talking,
                    onPressed: calls.toggleMute,
                  ),
                  button(
                    id: 'call-deafen',
                    icon: session.deafened ? Icons.headset_off : Icons.headset,
                    label: session.deafened
                        ? 'Wieder hören'
                        : 'Nichts mehr hören',
                    off: session.deafened,
                    onPressed: calls.toggleDeafen,
                  ),
                  if (ref.watch(callMediaProvider).canShareScreen)
                    button(
                      id: 'call-screen',
                      icon: session.sharing
                          ? Icons.stop_screen_share
                          : Icons.screen_share_outlined,
                      label: session.sharing
                          ? 'Bildschirm nicht mehr teilen'
                          : 'Bildschirm teilen',
                      on: session.sharing,
                      onPressed: () => toggleScreenShare(context, ref),
                    ),
                  button(
                    id: 'call-camera',
                    icon: session.camera ? Icons.videocam : Icons.videocam_off,
                    label: session.camera
                        ? 'Kamera ausschalten'
                        : 'Kamera einschalten',
                    on: session.camera,
                    onPressed: calls.toggleCamera,
                  ),
                  if (ref.watch(settingsProvider.select((s) => s.soundMixer)))
                    button(
                      id: 'call-mixer',
                      icon: Icons.tune,
                      label: 'Ton-Mischer',
                      onPressed: () => toggleSoundDialog(context),
                    ),
                  button(
                    id: 'voice-settings',
                    icon: Icons.settings_outlined,
                    label: 'Sprechen einstellen',
                    onPressed: () => showVoiceSettings(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Was man wissen muss, um gehört zu werden.
  static String? _hint(WidgetRef ref, CallSession session) {
    if (session.notice case final notice?) return notice;
    if (!ref.watch(pushToTalkProvider) || session.silent) return null;
    final key = ref.watch(
      settingsProvider.select((s) => s.shortcuts[QuickAction.talk]),
    );
    return key == null
        ? 'Keine Sprechtaste festgelegt, niemand hört dich.'
        : 'Zum Sprechen ${key.label} halten';
  }
}

Future<void> showVoiceSettings(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _VoiceSettingsDialog(),
);

/// Wann das Mikrofon offen ist, die Tasten dazu und die Geräte.
class _VoiceSettingsDialog extends ConsumerWidget {
  const _VoiceSettingsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final keys = ref.watch(hasGlobalKeysProvider);
    void change(AppSettings next) =>
        ref.read(settingsProvider.notifier).change(next);
    final hint = TextStyle(color: skin.textMuted, fontSize: 13);
    return AlertDialog(
      key: const Key('voice-settings-dialog'),
      title: const Text('Sprechen'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (keys) ...[
                SwitchListTile(
                  key: const Key('push-to-talk'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Nur mit Sprechtaste'),
                  subtitle: Text(
                    settings.pushToTalk
                        ? 'Das Mikrofon ist nur offen, solange du die Taste '
                              'hältst. Gilt in jedem Anruf.'
                        : 'Das Mikrofon ist offen, bis du es ausschaltest.',
                  ),
                  value: settings.pushToTalk,
                  onChanged: (value) =>
                      change(settings.copyWith(pushToTalk: value)),
                ),
                for (final action in voiceActions)
                  if (action != QuickAction.talk || settings.pushToTalk)
                    KeyChoice(action: action),
                const SizedBox(height: 4),
                Text(
                  'Die Tasten wirken auch, während ein Spiel vorne ist. Das '
                  'Spiel bekommt sie dann nicht, nimm also eine, die es nicht '
                  'braucht. Unter Linux mit Wayland geht das nur bei Spielen, '
                  'die über XWayland laufen, zum Beispiel über Proton.',
                  style: hint,
                ),
                const SizedBox(height: 8),
              ],
              SwitchListTile(
                key: const Key('call-cues'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Kurze Töne'),
                subtitle: const Text(
                  'Wenn jemand kommt oder geht und wenn du dich stumm '
                  'schaltest.',
                ),
                value: settings.callCues,
                onChanged: (value) =>
                    change(settings.copyWith(callCues: value)),
              ),
              ListTile(
                key: const Key('voice-devices'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Mikrofon, Lautsprecher und Kamera'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAudioDevicesDialog(context),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
