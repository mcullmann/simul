import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../home/phone_apps.dart';
import '../services/service_dialogs.dart';
import '../services/services.dart';
import '../settings/settings.dart';
import 'api.dart';
import 'area_account_dialog.dart';
import 'area_accounts.dart';
import 'area_color.dart';
import 'area_files.dart';
import 'areas.dart';
import 'registry.dart';

/// So viele Bereiche bekommen von selbst einen Knopf in der Leiste und eine
/// Kachel auf der Startseite. Weitere stehen dort als kleines Symbol.
const _maxInDock = 4;
const _maxTiles = 4;

/// Alle Bereiche: einschalten, ordnen, einstellen.
Future<void> showAreasDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _AreasDialog());

Future<void> showAreaSettings(BuildContext context, SimulPlugin plugin) =>
    showDialog<void>(
      context: context,
      builder: (_) => _AreaSettingsDialog(plugin: plugin),
    );

String _needLabel(PluginNeed need) => switch (need) {
  PluginNeed.boards => 'Tafeln finden, betreten und beschreiben',
  PluginNeed.chats => 'Gespräche in einem eigenen Postfach führen',
  PluginNeed.signals => 'Kurze verschlüsselte Zeichen an einzelne senden',
  PluginNeed.calls => 'In Gesprächen anrufen und angerufen werden',
  PluginNeed.pictures => 'Bilder benutzen, die du auswählst',
  PluginNeed.voice => 'Aufnehmen, was du erzählst, nur auf Tippen',
  PluginNeed.services =>
    'Dienste benutzen, die du ihm freigibst. Jeder braucht deine eigene '
        'Zustimmung',
};

IconData _needIcon(PluginNeed need) => switch (need) {
  PluginNeed.boards => Icons.dashboard_outlined,
  PluginNeed.chats => Icons.mail_outline_rounded,
  PluginNeed.signals => Icons.favorite_border,
  PluginNeed.calls => Icons.call_outlined,
  PluginNeed.pictures => Icons.photo_outlined,
  PluginNeed.voice => Icons.mic_none,
  PluginNeed.services => Icons.link,
};

class _AreasDialog extends ConsumerWidget {
  const _AreasDialog();

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    SimulPlugin plugin,
    bool on,
  ) async {
    if (on) {
      final choice = await showDialog<_Enable>(
        context: context,
        builder: (_) => _EnableDialog(plugin: plugin),
      );
      if (choice == null) return;
      if (choice == _Enable.ownAccount) {
        await _change(ref, plugin, on);
        if (context.mounted) await showAreaAccount(context, plugin);
        return;
      }
    } else if (!await mayLoseUnsent(context, ref, plugin.id)) {
      return;
    }
    await _change(ref, plugin, on);
  }

  Future<void> _change(WidgetRef ref, SimulPlugin plugin, bool on) async {
    final settings = ref.read(settingsProvider);
    var area = settings.area(plugin.id).copyWith(enabled: on);
    if (on && !settings.areas.any((a) => a.id == plugin.id)) {
      // Leiste und Startseite bleiben klein, auch bei vielen Bereichen. Der
      // Nutzer kann es für jeden ändern.
      final others = [
        for (final p in ref.read(enabledPluginsProvider)) settings.area(p.id),
      ];
      area = area.copyWith(
        inDock: others.where((a) => a.inDock).length < _maxInDock,
        onStart: others.where((a) => a.onStart).length < _maxTiles,
      );
    }
    final services = ref.read(servicesProvider.notifier);
    await ref.read(settingsProvider.notifier).change(settings.withArea(area));
    if (!on) await services.forgetArea(plugin.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final enabled = ref.watch(enabledPluginsProvider);
    final others = [
      for (final plugin in ref.watch(pluginsProvider))
        if (!enabled.contains(plugin)) plugin,
    ];
    final groups = [
      ('Eingeschaltet', enabled),
      for (final group in PluginGroup.values)
        (group.label, [...others.where((p) => p.group == group)]),
    ];

    return AlertDialog(
      title: const Text('Bereiche'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Jeder Bereich hat sein eigenes Postfach. Deine privaten Chats '
                'und Kontakte kommen darin nicht vor.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (enabled.isEmpty && others.isEmpty)
                Text(
                  'Noch gibt es keine Bereiche.',
                  style: TextStyle(color: skin.text),
                ),
              for (final (label, plugins) in groups)
                if (plugins.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 2),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: skin.textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final plugin in plugins)
                    _AreaRow(
                      plugin: plugin,
                      enabled: enabled.contains(plugin),
                      waiting: enabled.contains(plugin)
                          ? 0
                          : ref.watch(areaUnreadProvider(plugin.id)),
                      onToggle: (on) => _toggle(context, ref, plugin, on),
                    ),
                ],
              const _OwnFiles(),
              const Divider(height: 24),
              SwitchListTile(
                key: const Key('opens-on-start'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Mit der Startseite beginnen'),
                subtitle: const Text(
                  'Termine, Lieblingsmenschen und Bereiche auf einen Blick. '
                  'Sonst beginnt Simul mit den Chats.',
                ),
                value: settings.opensOnStart,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .change(settings.copyWith(opensOnStart: value)),
              ),
              if (ref.watch(phoneHomeProvider).available)
                SwitchListTile(
                  key: const Key('phone-home'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Startbildschirm dieses Telefons'),
                  subtitle: const Text(
                    'Die Starttaste öffnet dann Simul, mit allen Apps des '
                    'Telefons. Android fragt vorher nach.',
                  ),
                  value: ref.watch(isPhoneHomeProvider).value ?? false,
                  onChanged: (on) {
                    final phone = ref.read(phoneHomeProvider);
                    on ? phone.use() : phone.leave();
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

/// Bereiche aus Dateien: hinzufügen, weitergeben, entfernen.
class _OwnFiles extends ConsumerStatefulWidget {
  const _OwnFiles();

  @override
  ConsumerState<_OwnFiles> createState() => _OwnFilesState();
}

class _OwnFilesState extends ConsumerState<_OwnFiles> {
  String? _note;

  Future<void> _tell(Future<String?> action) async {
    final note = await action;
    if (note != null && mounted) setState(() => _note = note);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final files = ref.watch(areaFilesProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        const Text(
          'Bereiche aus Dateien',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Eine Datei beschreibt Felder und Beschriftungen, sie enthält kein '
          'Programm. Mit der Vorlage baust du einen eigenen Bereich.',
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        for (final file in files)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(file.plugin?.name ?? file.fileName),
            subtitle: file.error == null
                ? Text(file.fileName)
                : Text(file.error!, style: TextStyle(color: skin.danger)),
            trailing: PopupMenuButton<VoidCallback>(
              key: Key('area-file-${file.fileName}'),
              tooltip: 'Mehr',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (file.plugin != null)
                  PopupMenuItem(
                    key: const Key('area-file-share'),
                    value: () => _tell(exportArea(ref, file)),
                    child: const MenuLine(
                      Icons.save_alt_outlined,
                      'Zum Weitergeben speichern',
                    ),
                  ),
                PopupMenuItem(
                  key: const Key('area-file-remove'),
                  value: () => _tell(removeArea(context, ref, file)),
                  child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('area-import'),
              onPressed: () => _tell(importArea(context, ref)),
              child: const Text('Aus Datei hinzufügen'),
            ),
            TextButton(
              key: const Key('area-template'),
              onPressed: () => _tell(exportArea(ref)),
              child: const Text('Vorlage speichern'),
            ),
          ],
        ),
        if (_note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(note, key: const Key('area-file-note')),
          ),
      ],
    );
  }
}

class _AreaRow extends StatelessWidget {
  const _AreaRow({
    required this.plugin,
    required this.enabled,
    required this.waiting,
    required this.onToggle,
  });

  final SimulPlugin plugin;
  final bool enabled;

  /// Gespräche, die in einem ausgeschalteten Bereich warten.
  final int waiting;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return InkWell(
      key: Key('area-row-${plugin.id}'),
      borderRadius: BorderRadius.circular(skin.cardRadius),
      onTap: enabled
          ? () => showAreaSettings(context, plugin)
          : () => onToggle(true),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: areaColor(context, plugin.color).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(skin.cardRadius),
              ),
              child: Icon(plugin.icon, color: areaColor(context, plugin.color)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plugin.name,
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    waiting > 0
                        ? '$waiting ${waiting == 1 ? 'Gespräch wartet' : 'Gespräche warten'}'
                        : plugin.tagline,
                    style: TextStyle(
                      color: waiting > 0 ? skin.accent : skin.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              key: Key('area-switch-${plugin.id}'),
              value: enabled,
              onChanged: onToggle,
            ),
          ],
        ),
      ),
    );
  }
}

enum _Enable { withPrivate, ownAccount }

/// Zeigt vor dem Einschalten, was ein Plugin darf und was andere sehen.
class _EnableDialog extends StatelessWidget {
  const _EnableDialog({required this.plugin});

  final SimulPlugin plugin;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: skin.textMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
    return AlertDialog(
      title: Text('${plugin.name} einschalten?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Der Bereich darf:'),
              const SizedBox(height: 8),
              for (final need in PluginNeed.values)
                if (plugin.needs.contains(need))
                  line(_needIcon(need), _needLabel(need)),
              line(
                Icons.lock_outline,
                plugin.needs.contains(PluginNeed.boards)
                    ? 'Deine privaten Chats und Kontakte sieht er nicht, nur '
                          'wie viele deiner Kontakte auf einer Tafel sind.'
                    : 'Deine privaten Chats und Kontakte sieht er nicht.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Was andere sehen',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(plugin.privacyNote),
              const SizedBox(height: 8),
              Text(
                'Deine Matrix-ID ist dieselbe wie in deinen privaten Chats. '
                'In den Einstellungen des Bereichs kannst du dafür ein eigenes '
                'Konto anmelden.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        if (plugin.discreet)
          OutlinedButton(
            key: const Key('area-enable-own'),
            onPressed: () => Navigator.of(context).pop(_Enable.ownAccount),
            child: const Text('Mit eigenem Konto'),
          ),
        FilledButton(
          key: const Key('area-enable'),
          onPressed: () => Navigator.of(context).pop(_Enable.withPrivate),
          child: const Text('Einschalten'),
        ),
      ],
    );
  }
}

class _AreaSettingsDialog extends ConsumerWidget {
  const _AreaSettingsDialog({required this.plugin});

  final SimulPlugin plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final area = settings.area(plugin.id);
    void change(AreaSettings value) => ref
        .read(settingsProvider.notifier)
        .change(ref.read(settingsProvider).withArea(value));
    final order = [for (final p in ref.watch(enabledPluginsProvider)) p.id];
    final place = order.indexOf(plugin.id);
    void Function()? move(int by) {
      final to = place + by;
      if (place < 0 || to < 0 || to >= order.length) return null;
      return () {
        final now = ref.read(settingsProvider);
        final next = [...order]
          ..removeAt(place)
          ..insert(to, plugin.id);
        ref
            .read(settingsProvider.notifier)
            .change(
              now.copyWith(
                areas: [
                  for (final id in next) now.area(id),
                  ...now.areas.where((a) => !next.contains(a.id)),
                ],
              ),
            );
      };
    }

    final account = ref.watch(areaSessionProvider(plugin.id));
    final own = plugin.buildSettings(
      context,
      ref.watch(pluginHostProvider(plugin.id)),
    );
    return AlertDialog(
      title: Text(plugin.name),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Meldungen'),
              const SizedBox(height: 8),
              SegmentedButton<AreaNotify>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: AreaNotify.full, label: Text('Ganz')),
                  ButtonSegment(
                    value: AreaNotify.discreet,
                    label: Text('Diskret'),
                  ),
                  ButtonSegment(value: AreaNotify.off, label: Text('Aus')),
                ],
                selected: {areaNotify(settings, plugin)},
                onSelectionChanged: (value) =>
                    change(area.copyWith(notify: value.first)),
              ),
              const SizedBox(height: 6),
              Text(
                'Diskret nennt weder Namen noch Bereich, nur dass es etwas '
                'Neues gibt.',
                style: TextStyle(color: context.skin.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('area-in-dock'),
                contentPadding: EdgeInsets.zero,
                title: const Text('In der Leiste zeigen'),
                subtitle: const Text(
                  'Ohne Knopf erreichst du den Bereich über die Startseite und '
                  'die Suche dort.',
                ),
                value: area.inDock,
                onChanged: (value) => change(area.copyWith(inDock: value)),
              ),
              SwitchListTile(
                key: const Key('area-on-start'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Auf der Startseite zeigen'),
                value: area.onStart,
                onChanged: (value) => change(area.copyWith(onStart: value)),
              ),
              if (order.length > 1)
                Row(
                  children: [
                    Expanded(
                      child: Text('Platz ${place + 1} von ${order.length}'),
                    ),
                    IconButton(
                      key: const Key('area-earlier'),
                      tooltip: 'Weiter nach vorn',
                      onPressed: move(-1),
                      icon: const Icon(Icons.arrow_upward, size: 20),
                    ),
                    IconButton(
                      key: const Key('area-later'),
                      tooltip: 'Weiter nach hinten',
                      onPressed: move(1),
                      icon: const Icon(Icons.arrow_downward, size: 20),
                    ),
                  ],
                ),
              ListTile(
                key: const Key('area-account'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Konto'),
                subtitle: Text(
                  area.ownAccount
                      ? account.value?.userId ??
                            (account.hasError
                                ? 'Nicht angemeldet'
                                : 'Eigenes Konto')
                      : 'Dein privates Konto. Andere sehen deine Adresse.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAreaAccount(context, plugin),
              ),
              if (own != null) ...[const Divider(height: 24), own],
              if (plugin.services.isNotEmpty) ...[
                const Divider(height: 24),
                AreaServices(plugin: plugin),
              ],
              const Divider(height: 24),
              const Text(
                'Was andere sehen',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(plugin.privacyNote),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
