import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'sound_mixer.dart';

/// Wählt, wessen Ton beim Teilen mitgeht: alles oder einzelne Programme.
class SharedSoundChoice extends ConsumerWidget {
  const SharedSoundChoice({
    super.key,
    required this.sound,
    required this.onChanged,
  });

  final SharedSound sound;
  final ValueChanged<SharedSound> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final apps = ref.watch(soundAppsProvider).value ?? const <SoundApp>[];
    final hint = TextStyle(color: skin.textMuted, fontSize: 13);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('sound-everything'),
              label: const Text('Alles außer dem Anruf'),
              selected: sound.everything,
              onSelected: (_) => onChanged(const SharedSound.everything()),
            ),
            ChoiceChip(
              key: const Key('sound-only'),
              label: const Text('Nur bestimmte Programme'),
              selected: !sound.everything,
              onSelected: (_) {
                if (sound.everything) onChanged(const SharedSound.only({}));
              },
            ),
          ],
        ),
        if (!sound.everything) ...[
          for (final app in [
            ...apps,
            // Wer gerade Pause macht, bleibt ausgewählt und sichtbar.
            for (final id in sound.apps)
              if (!apps.any((a) => a.id == id)) SoundApp(id, id),
          ])
            CheckboxListTile(
              key: Key('sound-app-${app.id}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(app.name),
              value: sound.apps.contains(app.id),
              onChanged: (on) => onChanged(
                SharedSound.only({
                  for (final id in sound.apps)
                    if (id != app.id) id,
                  if (on ?? false) app.id,
                }),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            apps.isEmpty
                ? 'Gerade gibt kein Programm Ton aus. Starte es, dann '
                      'erscheint es hier.'
                : sound.apps.isEmpty
                ? 'Noch nichts ausgewählt, die anderen hören keinen Ton.'
                : 'Alles andere bleibt bei dir.',
            style: hint,
          ),
        ],
      ],
    );
  }
}
