import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'settings.dart';

Future<void> showSettingsDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _SettingsDialog());

class _SettingsDialog extends ConsumerWidget {
  const _SettingsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final skins = ref.watch(skinsProvider);
    final active = ref.watch(activeSkinProvider);
    final broken = (ref.watch(userSkinFilesProvider).value ?? const [])
        .where((f) => f.error != null)
        .toList();
    final skinDir = ref.watch(skinDirProvider).value?.path;
    void change(AppSettings value) =>
        ref.read(settingsProvider.notifier).change(value);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: skin.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );

    return AlertDialog(
      title: const Text('Einstellungen'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              heading('ERSCHEINUNGSBILD'),
              SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Hell')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dunkel')),
                ],
                selected: {settings.themeMode},
                onSelectionChanged: (value) =>
                    change(settings.copyWith(themeMode: value.first)),
              ),
              heading('SKIN'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in skins)
                    ChoiceChip(
                      key: Key('skin-${s.id}'),
                      label: Text(s.name),
                      selected: s.id == active.id,
                      onSelected: (_) =>
                          change(settings.copyWith(skinId: s.id)),
                    ),
                ],
              ),
              for (final file in broken)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${file.fileName}: ${file.error}',
                    style: TextStyle(color: skin.danger, fontSize: 12),
                  ),
                ),
              if (skinDir != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText(
                    'Eigene Skins als .json in diesen Ordner legen und die '
                    'App neu starten:\n$skinDir',
                    style: TextStyle(color: skin.textMuted, fontSize: 12),
                  ),
                ),
              heading('AKZENTFARBE'),
              if (active.accent != null)
                Text(
                  'Dieser Skin bringt seine eigene Akzentfarbe mit.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final color in AppSettings.accents)
                      Semantics(
                        button: true,
                        selected: color == settings.accent,
                        label: 'Akzentfarbe ${colorToHex(color)}',
                        child: InkWell(
                          key: Key('accent-${colorToHex(color)}'),
                          customBorder: const CircleBorder(),
                          onTap: () => change(settings.copyWith(accent: color)),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: color == settings.accent
                                    ? skin.text
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: color == settings.accent
                                ? Icon(
                                    Icons.check,
                                    size: 18,
                                    color: readableOn(color),
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              heading('BENACHRICHTIGUNGEN'),
              SwitchListTile(
                key: const Key('notifications-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Neue Nachrichten melden'),
                subtitle: const Text(
                  'Solange die App läuft. Der Text der Nachricht wird angezeigt.',
                ),
                value: settings.notifications,
                onChanged: (value) =>
                    change(settings.copyWith(notifications: value)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('settings-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
