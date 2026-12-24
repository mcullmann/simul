import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../call/audio_devices.dart';
import '../payment/profile_dialog.dart';
import '../skin/skin.dart';
import '../ui/modules.dart';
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
    final chosen = ref.watch(chosenSkinProvider);
    final modules = ref.watch(uiModulesProvider);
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
              heading('AUFBAU'),
              Text(
                'Jeder Skin bringt einen Aufbau mit. Hier lässt er sich '
                'überstimmen.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              for (final (slot, title, options) in [
                ('message', 'Nachrichten', modules.labels('message')),
                ('chatTile', 'Chatliste', modules.labels('chatTile')),
                ('composer', 'Eingabefeld', modules.labels('composer')),
                ('shell', 'Rahmen', modules.labels('shell')),
                (
                  'communityBar',
                  'Community-Leiste',
                  modules.labels('communityBar'),
                ),
                ('channel', 'Kanäle', modules.labels('channel')),
                ('listSide', 'Seite der Chatliste', _sides),
              ])
                _LayoutChoice(
                  slot: slot,
                  title: title,
                  options: options,
                  fromSkin: chosen.layout.toJson()[slot] as String,
                  chosen: settings.layout[slot] as String?,
                  onChanged: (value) => change(
                    settings.copyWith(
                      layout: {
                        for (final e in settings.layout.entries)
                          if (e.key != slot) e.key: e.value,
                        slot: ?value,
                      },
                    ),
                  ),
                ),
              heading('COMMUNITIES'),
              SwitchListTile(
                key: const Key('channels-in-chats-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Kanäle auch in der Chatliste zeigen'),
                value: settings.channelsInChats,
                onChanged: (value) =>
                    change(settings.copyWith(channelsInChats: value)),
              ),
              heading('EIGENE GERÄTE'),
              SwitchListTile(
                key: const Key('read-receipts-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Lesebestätigungen senden'),
                subtitle: const Text(
                  'Andere sehen, bis wohin du gelesen hast.',
                ),
                value: settings.readReceipts,
                onChanged: (value) =>
                    change(settings.copyWith(readReceipts: value)),
              ),
              SwitchListTile(
                key: const Key('typing-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Zeigen, dass ich schreibe'),
                value: settings.typingNotices,
                onChanged: (value) =>
                    change(settings.copyWith(typingNotices: value)),
              ),
              SwitchListTile(
                key: const Key('share-clipboard-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Zwischenablage austauschen'),
                subtitle: const Text(
                  'Im Menü erscheint „Zwischenablage senden“, und dieses Gerät '
                  'übernimmt, was deine anderen Geräte senden. Nur zwischen '
                  'Geräten mit Sicherheitsschlüssel.',
                ),
                value: settings.shareClipboard,
                onChanged: (value) =>
                    change(settings.copyWith(shareClipboard: value)),
              ),
              heading('BEZAHLEN'),
              SwitchListTile(
                key: const Key('payments-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Geld anfordern und Gruppenkasse'),
                subtitle: const Text(
                  'In verschlüsselten Chats erscheint oben ein Geldsymbol. '
                  'Bezahlt wird immer in der Banking-App oder beim Anbieter, '
                  'nie in Simul.',
                ),
                value: settings.payments,
                onChanged: (value) =>
                    change(settings.copyWith(payments: value)),
              ),
              if (settings.payments)
                ListTile(
                  key: const Key('payment-profile'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Meine IBAN und Links'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showPaymentProfileDialog(context),
                ),
              heading('ANRUFE'),
              SwitchListTile(
                key: const Key('ringtone-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Bei Anrufen klingeln'),
                value: settings.ringtone,
                onChanged: (value) =>
                    change(settings.copyWith(ringtone: value)),
              ),
              ListTile(
                key: const Key('audio-devices'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Mikrofon, Lautsprecher und Kamera'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAudioDevicesDialog(context),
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

const _sides = {'left': 'Links', 'right': 'Rechts'};

/// Auswahl einer Variante für einen Baustein. „Wie im Skin“ hebt die eigene
/// Wahl wieder auf.
class _LayoutChoice extends StatelessWidget {
  const _LayoutChoice({
    required this.slot,
    required this.title,
    required this.options,
    required this.fromSkin,
    required this.chosen,
    required this.onChanged,
  });

  final String slot;
  final String title;
  final Map<String, String> options;

  /// Was der Skin vorgibt.
  final String fromSkin;

  /// Was der Nutzer gewählt hat, sonst `null`.
  final String? chosen;
  final void Function(String? value) onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: skin.text, fontSize: 14)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: Key('layout-$slot-skin'),
                label: Text(
                  'Wie im Skin (${options[fromSkin] ?? options.values.first})',
                ),
                selected: chosen == null,
                onSelected: (_) => onChanged(null),
              ),
              for (final option in options.entries)
                ChoiceChip(
                  key: Key('layout-$slot-${option.key}'),
                  label: Text(option.value),
                  selected: chosen == option.key,
                  onSelected: (_) => onChanged(option.key),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
