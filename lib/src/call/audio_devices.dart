import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import 'call_controller.dart';
import 'call_media.dart';

/// Die Geräte für Ton und Bild, bei jedem Öffnen der Auswahl neu gelesen.
final audioDevicesProvider = FutureProvider.autoDispose<AudioDevices>(
  (ref) => ref.watch(callMediaProvider).audioDevices(),
);

Future<void> showAudioDevicesDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => const _AudioDevicesDialog(),
);

/// Auswahl von Mikrofon, Lautsprecher und Kamera. Im Anruf gilt sie sofort, sonst ab
/// dem nächsten.
class _AudioDevicesDialog extends ConsumerWidget {
  const _AudioDevicesDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final devices = ref.watch(audioDevicesProvider);
    final calls = ref.read(callProvider.notifier);

    return AlertDialog(
      title: const Text('Geräte für Anrufe'),
      content: SizedBox(
        width: 420,
        child: switch (devices) {
          AsyncData(:final value) when value.isEmpty => const Text(
            'Auf diesem Gerät gibt es nichts auszuwählen.',
          ),
          AsyncData(:final value) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value.inputs.isNotEmpty)
                  _DeviceChoice(
                    key: const Key('audio-input'),
                    label: 'Mikrofon',
                    icon: Icons.mic,
                    devices: value.inputs,
                    chosen: settings.microphone,
                    onChanged: calls.chooseMicrophone,
                  ),
                if (value.outputs.isNotEmpty)
                  _DeviceChoice(
                    key: const Key('audio-output'),
                    label: 'Lautsprecher',
                    icon: Icons.volume_up,
                    devices: value.outputs,
                    chosen: settings.speaker,
                    onChanged: calls.chooseSpeaker,
                  ),
                if (value.cameras.isNotEmpty)
                  _DeviceChoice(
                    key: const Key('video-input'),
                    label: 'Kamera',
                    icon: Icons.videocam,
                    devices: value.cameras,
                    chosen: settings.camera,
                    onChanged: calls.chooseCamera,
                  ),
              ],
            ),
          ),
          AsyncError() => Text(
            'Die Geräte lassen sich nicht abfragen.',
            style: TextStyle(color: skin.danger),
          ),
          _ => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
        },
      ),
      actions: [
        TextButton(
          key: const Key('audio-devices-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

class _DeviceChoice extends StatelessWidget {
  const _DeviceChoice({
    super.key,
    required this.label,
    required this.icon,
    required this.devices,
    required this.chosen,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final List<AudioDevice> devices;
  final String? chosen;
  final void Function(String? id) onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: DropdownButtonFormField<String?>(
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      // Ein abgezogenes Gerät steht nicht in der Liste; dann gilt das System.
      initialValue: devices.any((d) => d.id == chosen) ? chosen : null,
      items: [
        const DropdownMenuItem(child: Text('Wie im System')),
        for (final device in devices)
          DropdownMenuItem(
            value: device.id,
            child: Text(device.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
  );
}
