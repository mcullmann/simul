import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../settings/settings.dart';
import '../shortcuts/key_button.dart';
import '../shortcuts/key_combo.dart';
import '../skin/skin.dart';
import 'shared_sound_choice.dart';
import 'sound_mixer.dart';

/// Das offene Fenster zum Ton, damit dieselbe Taste es wieder schließt.
Route<void>? _shown;

bool get _open => _shown?.isActive ?? false;

Future<void> _show(BuildContext context, Widget dialog) {
  final route = DialogRoute<void>(context: context, builder: (_) => dialog);
  _shown = route;
  return Navigator.of(context, rootNavigator: true).push(route);
}

/// Öffnet den Ton-Mischer oder schließt ihn wieder.
Future<void> toggleSoundDialog(BuildContext context) async {
  if (!_open) return _show(context, const _SoundDialog());
  // Darüber kann noch die Auswahl der Tasten liegen.
  Navigator.of(context, rootNavigator: true)
    ..popUntil((route) => route == _shown)
    ..pop();
}

/// Wessen Ton beim laufenden Teilen mitgeht.
Future<void> chooseSharedSound(BuildContext context, WidgetRef ref) async {
  final session = ref.read(callProvider);
  if (_open || !ref.read(soundMixerProvider).canChooseShared) return;
  if (session == null || !session.sharing || session.sharedSound == null) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Das geht, sobald du einen Bildschirm mit Ton teilst.'),
        ),
      );
    return;
  }
  await _show(context, const _SharedSoundDialog());
}

class _SoundDialog extends ConsumerWidget {
  const _SoundDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final mixer = ref.watch(soundMixerProvider);
    final volume = ref.watch(settingsProvider.select((s) => s.callVolume));
    final apps = ref.watch(soundAppsProvider).value;
    final hint = TextStyle(color: skin.textMuted, fontSize: 13);

    return AlertDialog(
      key: const Key('sound-dialog'),
      title: const Text('Ton-Mischer'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VolumeSlider(
                key: const Key('volume-call'),
                icon: Icons.call,
                label: 'Stimmen im Anruf',
                volume: volume,
                // Leise Mikrofone lassen sich auch lauter stellen.
                max: 2,
                onChanged: ref.read(callProvider.notifier).setVolume,
              ),
              if (mixer.available) ...[
                for (final app in apps ?? const <SoundApp>[])
                  VolumeSlider(
                    key: Key('volume-${app.id}'),
                    icon: app.muted ? Icons.volume_off : Icons.volume_up,
                    label: app.name,
                    volume: app.muted ? 0 : app.volume.clamp(0, 1),
                    onIcon: () => mixer.setMuted(app.id, !app.muted),
                    onChanged: (value) async {
                      if (app.muted) await mixer.setMuted(app.id, false);
                      await mixer.setVolume(app.id, value);
                    },
                  ),
                const SizedBox(height: 4),
                Text(
                  apps == null
                      ? 'Suche Programme mit Ton …'
                      : apps.isEmpty
                      ? 'Spiele und andere Programme erscheinen hier, sobald '
                            'sie Ton ausgeben.'
                      : mixer.canChooseShared
                      ? 'Die Regler ändern nur, was du selbst hörst.'
                      : 'Teilst du Ton, kann er damit auch für die anderen '
                            'leiser werden.',
                  style: hint,
                ),
              ] else
                Text(
                  'Andere Programme regelst du auf diesem Gerät im System.',
                  style: hint,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('sound-keys'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const _KeysDialog(),
          ),
          child: const Text('Tasten'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

/// Ein Regler mit Symbol, Name und Prozentwert. Während des Ziehens zählt der
/// Finger, nicht der gemeldete Stand.
class VolumeSlider extends StatefulWidget {
  const VolumeSlider({
    super.key,
    required this.icon,
    required this.label,
    required this.volume,
    required this.onChanged,
    this.onIcon,
    this.max = 1,
  });

  final IconData icon;
  final String label;
  final double volume;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback? onIcon;

  @override
  State<VolumeSlider> createState() => _VolumeSliderState();
}

class _VolumeSliderState extends State<VolumeSlider> {
  double? _dragged;
  Timer? _release;

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = (_dragged ?? widget.volume).clamp(0.0, widget.max);
    return Row(
      children: [
        IconButton(
          tooltip: widget.onIcon == null ? null : 'Stumm',
          onPressed: widget.onIcon,
          icon: Icon(widget.icon, color: skin.textMuted),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.text, fontSize: 14),
              ),
              Slider(
                value: value,
                max: widget.max,
                label: widget.label,
                semanticFormatterCallback: (v) => '${(v * 100).round()} %',
                onChanged: (v) {
                  _release?.cancel();
                  setState(() => _dragged = v);
                  widget.onChanged(v);
                },
                onChangeEnd: (_) {
                  // Bis das System den neuen Wert meldet, vergeht ein Moment.
                  _release = Timer(const Duration(milliseconds: 1500), () {
                    if (mounted) setState(() => _dragged = null);
                  });
                },
              ),
            ],
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            '${(value * 100).round()} %',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: skin.textMuted,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _KeysDialog extends ConsumerWidget {
  const _KeysDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AlertDialog(
    title: const Text('Tasten für den Ton'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const KeyChoice(action: QuickAction.soundMixer),
            for (final action in QuickAction.values)
              if (action.repeats) KeyChoice(action: action),
            const SizedBox(height: 8),
            Text(
              ref.watch(hasGlobalKeysProvider)
                  ? 'Lauter und leiser wirken auch, während ein Spiel vorne '
                        'ist. Unter Linux mit Wayland gilt das nur für Spiele, '
                        'die über XWayland laufen, zum Beispiel über Proton.'
                  : 'Auf diesem Gerät wirken die Tasten nur, während Simul '
                        'vorne ist.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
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

class _SharedSoundDialog extends ConsumerWidget {
  const _SharedSoundDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sound = ref.watch(callProvider.select((s) => s?.sharedSound));
    return AlertDialog(
      title: const Text('Welcher Ton geht mit?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: sound == null
              ? const Text('Du teilst gerade keinen Ton.')
              : SharedSoundChoice(
                  sound: sound,
                  onChanged: ref.read(callProvider.notifier).changeSharedSound,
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
