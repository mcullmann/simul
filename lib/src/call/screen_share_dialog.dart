import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/kit/ui.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../sound/shared_sound_choice.dart';
import '../sound/sound_mixer.dart';
import 'call_media.dart';

/// Fragt, was geteilt werden soll. `null`: doch nichts. In einem Bereich hat
/// man es mit [strangers] zu tun, dann warnt der Dialog auch vor Betrug.
Future<ScreenShare?> showScreenShareDialog(
  BuildContext context, {
  bool strangers = false,
}) => showDialog<ScreenShare>(
  context: context,
  builder: (_) => _ScreenShareDialog(strangers: strangers),
);

final _sourcesProvider = StreamProvider.autoDispose<List<ScreenSource>>(
  (ref) => ref.watch(callMediaProvider).screenSources(),
);

class _ScreenShareDialog extends ConsumerStatefulWidget {
  const _ScreenShareDialog({required this.strangers});

  final bool strangers;

  @override
  ConsumerState<_ScreenShareDialog> createState() => _ScreenShareDialogState();
}

class _ScreenShareDialogState extends ConsumerState<_ScreenShareDialog> {
  bool _windows = false;
  String? _selected;
  ScreenQuality _quality = ScreenQuality.text;
  SharedSound? _sound;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final media = ref.watch(callMediaProvider);
    final mixer = ref.watch(soundMixerProvider);
    final choose =
        mixer.canChooseShared &&
        ref.watch(settingsProvider.select((s) => s.chooseSharedSound));
    final loaded = ref.watch(_sourcesProvider);
    final all = loaded.value ?? const <ScreenSource>[];
    // Ohne Liste wählt man im Fenster des Systems aus.
    final systemAsks = !loaded.isLoading && all.isEmpty;
    final shown = all.where((s) => s.window == _windows).toList();
    final selected = shown.where((s) => s.id == _selected).firstOrNull;

    return AlertDialog(
      title: const Text('Was möchtest du teilen?'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.strangers)
                const Notice(
                  key: Key('share-caution'),
                  icon: Icons.shield_outlined,
                  strong: true,
                  text:
                      'Schließ vorher Bank, Post und Passwörter. Wer dir '
                      'wirklich hilft, braucht nie einen Code, ein Passwort oder '
                      'ein Programm zur Fernwartung. Mach nichts mit Geld, '
                      'solange jemand zusieht. Du kannst jederzeit beenden.',
                )
              else
                const Notice(
                  key: Key('share-hint'),
                  text:
                      'Schließ vorher, was niemand sehen soll, etwa Bank und '
                      'Passwörter.',
                ),
              const SizedBox(height: 8),
              if (systemAsks)
                const Text(
                  'Dein System fragt gleich selbst, welchen Bildschirm oder '
                  'welches Fenster du teilen willst.',
                )
              else ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.desktop_windows_outlined),
                      label: Text('Bildschirm', key: Key('share-screens')),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.web_asset_outlined),
                      label: Text('Fenster', key: Key('share-windows')),
                    ),
                  ],
                  selected: {_windows},
                  onSelectionChanged: (value) =>
                      setState(() => _windows = value.single),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 260,
                  child: loaded.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : shown.isEmpty
                      ? Center(
                          child: Text(
                            'Nichts gefunden',
                            style: TextStyle(color: skin.textMuted),
                          ),
                        )
                      : GridView.extent(
                          maxCrossAxisExtent: 210,
                          childAspectRatio: 1.35,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          children: [
                            for (final source in shown)
                              _SourceTile(
                                key: Key('share-source-${source.id}'),
                                source: source,
                                selected: source.id == _selected,
                                onTap: () =>
                                    setState(() => _selected = source.id),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 8),
                Text(
                  _windows
                      ? 'Die anderen sehen nur dieses Fenster.'
                      : 'Die anderen sehen alles auf diesem Bildschirm, auch '
                            'Benachrichtigungen.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (quality, label) in const [
                    (ScreenQuality.text, 'Scharfer Text'),
                    (ScreenQuality.video, 'Video, 30 Bilder/s'),
                    (ScreenQuality.game, 'Spiel, 60 Bilder/s'),
                  ])
                    ChoiceChip(
                      key: Key('share-quality-${quality.name}'),
                      label: Text(label),
                      selected: _quality == quality,
                      onSelected: (_) => setState(() => _quality = quality),
                    ),
                ],
              ),
              if (media.canShareAudio) ...[
                SwitchListTile(
                  key: const Key('share-audio'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ton mitschicken'),
                  subtitle: _sound != null && choose
                      ? null
                      : Text(
                          mixer.canChooseShared || !_windows
                              ? 'Alles, was du hörst, außer dem Anruf.'
                              : 'Nur der Ton dieses Programms.',
                        ),
                  value: _sound != null,
                  onChanged: (value) => setState(
                    () =>
                        _sound = value ? const SharedSound.everything() : null,
                  ),
                ),
                if (_sound case final sound? when choose)
                  SharedSoundChoice(
                    sound: sound,
                    onChanged: (value) => setState(() => _sound = value),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('call-screen-confirm'),
          onPressed: systemAsks || selected != null
              ? () => Navigator.pop(
                  context,
                  ScreenShare(
                    sourceId: selected?.id,
                    quality: _quality,
                    sound: media.canShareAudio ? _sound : null,
                  ),
                )
              : null,
          child: const Text('Teilen'),
        ),
      ],
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final ScreenSource source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      color: selected
          ? skin.accent.withValues(alpha: 0.14)
          : skin.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? skin.accent : Colors.transparent,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: switch (source.thumbnail) {
                    final bytes? => Image.memory(
                      bytes,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => _icon(skin),
                    ),
                    null => _icon(skin),
                  },
                ),
              ),
              const SizedBox(height: 6),
              Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.text, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _icon(SkinTokens skin) => Icon(
    source.window ? Icons.web_asset_outlined : Icons.desktop_windows_outlined,
    size: 36,
    color: skin.textMuted,
  );
}
