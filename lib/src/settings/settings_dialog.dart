import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../background/app_window.dart';
import '../background/background_settings.dart';
import '../call/audio_devices.dart';
import '../devices/auto_clipboard_switch.dart';
import '../dock/dock_section.dart';
import '../dock/dock_window.dart';
import '../gif/gif_key_dialog.dart';
import '../home/start_settings.dart';
import '../lock/device_unlock.dart';
import '../lock/lock_gate.dart';
import '../payment/profile_dialog.dart';
import '../plugin/registry.dart';
import '../shortcuts/key_button.dart';
import '../shortcuts/key_combo.dart';
import '../services/service_dialogs.dart';
import '../skin/skin.dart';
import '../voicechannel/voice_panel.dart';
import '../skin/skin_dialogs.dart';
import '../sound/sound_mixer.dart';
import '../ui/modules.dart';
import 'settings.dart';

/// Die Seiten der Einstellungen.
enum _Page {
  notifications('Benachrichtigungen', Icons.notifications_outlined),
  appearance('Aussehen', Icons.palette_outlined),
  privacy('Privatsphäre', Icons.lock_outline),
  chats('Chats', Icons.chat_bubble_outline),
  calls('Anrufe und Ton', Icons.call_outlined),
  devices('Dieses Gerät', Icons.devices_outlined),
  services('Dienste und Bezahlen', Icons.payments_outlined);

  const _Page(this.title, this.icon);

  final String title;
  final IconData icon;
}

/// Ab dieser Breite stehen Seiten und Inhalt nebeneinander.
const _wide = 720.0;

Future<void> showSettingsDialog(BuildContext context) {
  // Dateien, die jemand von Hand in den Ordner gelegt hat, gelten sofort.
  ProviderScope.containerOf(
    context,
    listen: false,
  ).invalidate(userSkinFilesProvider);
  return showDialog<void>(
    context: context,
    builder: (_) => const _SettingsDialog(),
  );
}

class _SettingsDialog extends ConsumerStatefulWidget {
  const _SettingsDialog();

  @override
  ConsumerState<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<_SettingsDialog> {
  /// Was aus dem letzten Import oder Speichern geworden ist. Steht im
  /// Dialog, denn ein Hinweis am unteren Rand läge dahinter.
  String? _skinNote;

  /// `null` auf schmalen Fenstern: Die Liste der Seiten ist zu sehen.
  _Page? _page;

  Future<void> _tell(Future<String?> action) async {
    final note = await action;
    if (mounted && note != null) setState(() => _skinNote = note);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _wide;
    final page = _page ?? (wide ? _Page.values.first : null);

    final showAreas = ref.watch(showAreasProvider);
    // Dienste brauchen nur die Bereiche.
    String titleOf(_Page p) =>
        p == _Page.services && !showAreas ? 'Bezahlen' : p.title;

    Widget entry(_Page p) => ListTile(
      key: Key('settings-${p.name}'),
      leading: Icon(
        p.icon,
        size: 22,
        color: wide && p == page ? skin.accent : skin.textMuted,
      ),
      title: Text(titleOf(p)),
      titleTextStyle: Theme.of(context).textTheme.bodyLarge?.copyWith(
        color: skin.text,
        fontSize: 15,
        fontWeight: wide && p == page ? FontWeight.w600 : FontWeight.w500,
      ),
      trailing: wide ? null : const Icon(Icons.chevron_right),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      horizontalTitleGap: 12,
      dense: wide,
      selected: wide && p == page,
      selectedTileColor: skin.accent.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(skin.controlRadius),
      ),
      onTap: () => setState(() => _page = p),
    );

    Widget content(_Page p) => SingleChildScrollView(
      key: PageStorageKey(p),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _children(p),
      ),
    );

    final title = TextStyle(
      color: skin.text,
      fontSize: 22,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
    );

    if (!wide) {
      return PopScope(
        canPop: page == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _page = null);
        },
        child: Dialog.fullscreen(
          backgroundColor: skin.background,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        key: Key(
                          page == null ? 'settings-close' : 'settings-back',
                        ),
                        tooltip: page == null ? 'Schließen' : 'Zurück',
                        onPressed: () => page == null
                            ? Navigator.pop(context)
                            : setState(() => _page = null),
                        icon: Icon(
                          page == null ? Icons.close : Icons.arrow_back,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          page == null ? 'Einstellungen' : titleOf(page),
                          style: title,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: page == null
                      ? ListView(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          children: [for (final p in _Page.values) entry(p)],
                        )
                      : content(page),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 780,
        height: (size.height - 80).clamp(360, 620).toDouble(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 236,
              child: Material(
                color: skin.surface,
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                      child: Text('Einstellungen', style: title),
                    ),
                    for (final p in _Page.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: entry(p),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            titleOf(page!),
                            style: title.copyWith(fontSize: 17),
                          ),
                        ),
                        IconButton(
                          key: const Key('settings-close'),
                          tooltip: 'Schließen',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: content(page)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _children(_Page page) {
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final showAreas = ref.watch(showAreasProvider);
    final skins = ref.watch(skinsProvider);
    final active = ref.watch(activeSkinProvider);
    final chosen = ref.watch(chosenSkinProvider);
    final modules = ref.watch(uiModulesProvider);
    final ownSkins = ref.watch(userSkinFilesProvider).value ?? const [];
    final broken = ownSkins.where((f) => f.error != null).toList();
    final ownSkin = ownSkins.where((f) => f.skin?.id == chosen.id).firstOrNull;
    void change(AppSettings value) =>
        ref.read(settingsProvider.notifier).change(value);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          color: skin.text,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return switch (page) {
      _Page.notifications => [
        SwitchListTile(
          key: const Key('notifications-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Neue Nachrichten melden'),
          subtitle: const Text(
            'Solange Simul läuft. Der Text der Nachricht wird angezeigt.',
          ),
          value: settings.notifications,
          onChanged: (value) => change(settings.copyWith(notifications: value)),
        ),
        SwitchListTile(
          key: const Key('ringtone-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Bei Anrufen klingeln'),
          value: settings.ringtone,
          onChanged: (value) => change(settings.copyWith(ringtone: value)),
        ),
      ],
      _Page.appearance => [
        heading('Erscheinungsbild'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('System')),
            ButtonSegment(value: ThemeMode.light, label: Text('Hell')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dunkel')),
          ],
          selected: {settings.themeMode},
          onSelectionChanged: active.brightness != null
              ? null
              : (value) => change(settings.copyWith(themeMode: value.first)),
        ),
        if (active.brightness != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              active.brightness == Brightness.dark
                  ? 'Diesen Skin gibt es nur dunkel.'
                  : 'Diesen Skin gibt es nur hell.',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ),
        heading('Akzentfarbe'),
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
        heading('Skin'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in skins)
              ChoiceChip(
                key: Key('skin-${s.id}'),
                label: Text(s.name),
                selected: s.id == active.id,
                onSelected: (_) => change(settings.copyWith(skinId: s.id)),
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
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            TextButton.icon(
              key: const Key('skin-import'),
              onPressed: () => _tell(importSkin(context, ref)),
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: const Text('Skin importieren'),
            ),
            TextButton.icon(
              key: const Key('skin-export'),
              onPressed: () => _tell(exportSkin(ref, chosen)),
              icon: const Icon(Icons.save_alt, size: 18),
              label: const Text('Als Vorlage speichern'),
            ),
            if (ownSkin != null)
              TextButton.icon(
                key: const Key('skin-remove'),
                onPressed: () => _tell(removeSkin(context, ref, ownSkin)),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Skin entfernen'),
              ),
            TextButton.icon(
              key: const Key('skin-help'),
              onPressed: () => showSkinHelp(context),
              icon: const Icon(Icons.help_outline, size: 18),
              label: const Text('So geht ein eigener Skin'),
            ),
          ],
        ),
        if (_skinNote case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              note,
              key: const Key('skin-note'),
              style: TextStyle(color: skin.text, fontSize: 13),
            ),
          ),
        heading('Aufbau'),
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
          ('communityBar', 'Community-Leiste', modules.labels('communityBar')),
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
      ],
      _Page.privacy => [
        SwitchListTile(
          key: const Key('read-receipts-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Lesebestätigungen senden'),
          subtitle: const Text('Andere sehen, bis wohin du gelesen hast.'),
          value: settings.readReceipts,
          onChanged: (value) => change(settings.copyWith(readReceipts: value)),
        ),
        SwitchListTile(
          key: const Key('typing-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Zeigen, dass ich schreibe'),
          value: settings.typingNotices,
          onChanged: (value) => change(settings.copyWith(typingNotices: value)),
        ),
        if (ref.watch(deviceUnlockProvider).supported) ...[
          LockSetting(after: settings.lockAfter),
        ],
      ],
      _Page.chats => [
        SwitchListTile(
          key: const Key('channels-in-chats-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Kanäle auch in der Chatliste zeigen'),
          value: settings.channelsInChats,
          onChanged: (value) =>
              change(settings.copyWith(channelsInChats: value)),
        ),
        SwitchListTile(
          key: const Key('gifs-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('GIFs und Sticker'),
          subtitle: const Text(
            'Eigene Sticker und die Suche bei KLIPY. Deine Suchworte '
            'gehen dabei an KLIPY, dein Konto und der Chat nicht.',
          ),
          value: settings.gifs,
          onChanged: (value) => change(settings.copyWith(gifs: value)),
        ),
        if (settings.gifs) ...[
          const KeyChoice(action: QuickAction.gifs),
          ListTile(
            key: const Key('gif-key-setting'),
            contentPadding: EdgeInsets.zero,
            title: const Text('KLIPY-Schlüssel'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showGifKeyDialog(context),
          ),
        ],
        // Mit Bereichen stehen diese Schalter dort.
        if (!showAreas) const StartSettings(),
      ],
      _Page.calls => [
        ListTile(
          key: const Key('audio-devices'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Mikrofon, Lautsprecher und Kamera'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showAudioDevicesDialog(context),
        ),
        ListTile(
          key: const Key('voice-settings-tile'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Sprechtaste und Töne'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showVoiceSettings(context),
        ),
        SwitchListTile(
          key: const Key('sound-mixer-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Ton-Mischer'),
          subtitle: const Text(
            'Lautstärke von Anruf, Spiel und anderen Programmen.',
          ),
          value: settings.soundMixer,
          onChanged: (value) => change(settings.copyWith(soundMixer: value)),
        ),
        if (settings.soundMixer)
          for (final action in QuickAction.values)
            if (action == QuickAction.soundMixer || action.repeats)
              KeyChoice(action: action),
        if (ref.watch(soundMixerProvider).canChooseShared) ...[
          SwitchListTile(
            key: const Key('shared-sound-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Ton beim Teilen auswählen'),
            subtitle: const Text(
              'Bestimmen, welche Programme die anderen mithören. '
              'Ausgeschaltet geht alles außer dem Anruf mit.',
            ),
            value: settings.chooseSharedSound,
            onChanged: (value) =>
                change(settings.copyWith(chooseSharedSound: value)),
          ),
          if (settings.chooseSharedSound)
            const KeyChoice(action: QuickAction.shareSound),
        ],
      ],
      _Page.devices => [
        if (ref.watch(appWindowProvider).supported) ...[
          const BackgroundSettings(),
        ],
        if (ref.watch(dockWindowProvider).supported) ...[
          heading('Am Bildschirmrand'),
          const DockSection(),
          heading('Zwischenablage'),
        ],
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
          // Mit dem Austausch endet auch das Senden von selbst. Es soll
          // später nicht unbemerkt wieder anlaufen.
          onChanged: (value) => change(
            settings.copyWith(shareClipboard: value, autoClipboard: false),
          ),
        ),
        if (settings.shareClipboard) const AutoClipboardSwitch(),
      ],
      _Page.services => [
        if (showAreas)
          ListTile(
            key: const Key('services-setting'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Eigene Dienste verbinden'),
            subtitle: const Text(
              'Aufgaben, Kalender, Fotos und Dateien, zum Beispiel aus '
              'Vikunja oder Immich.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showServices(context),
          ),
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
          onChanged: (value) => change(settings.copyWith(payments: value)),
        ),
        if (settings.payments)
          ListTile(
            key: const Key('payment-profile'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Meine IBAN und Links'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPaymentProfileDialog(context),
          ),
      ],
    };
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
