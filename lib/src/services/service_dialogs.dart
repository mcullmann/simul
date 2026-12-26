import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/api.dart';
import '../plugin/areas.dart';
import '../plugin/registry.dart';
import 'service_client.dart';
import 'service_rules.dart';
import 'service_setup.dart';
import 'services.dart';

/// Alle verbundenen Dienste und welche Bereiche sie benutzen.
Future<void> showServices(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ServicesDialog());

/// Verbindet einen Dienst. Liefert dessen Kennung.
Future<String?> showServiceSetup(
  BuildContext context,
  ServiceKind kind, {
  ServiceConnection? renew,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _SetupDialog(kind: kind, renew: renew),
);

/// Lässt den Nutzer einen Dienst für einen Bereich freigeben. Wahr, wenn er
/// zugestimmt hat; dann steht der Dienst in den Freigaben.
Future<String?> showServiceConsent(
  BuildContext context,
  SimulPlugin plugin,
  ServiceUse use,
) => showDialog<String>(
  context: context,
  builder: (_) => _ConsentDialog(plugin: plugin, use: use),
);

IconData serviceIcon(ServiceKind kind) => switch (kind) {
  ServiceKind.vikunja => Icons.checklist_rounded,
  ServiceKind.immich => Icons.photo_library_outlined,
  ServiceKind.caldav || ServiceKind.ics => Icons.calendar_month_outlined,
  ServiceKind.webdav => Icons.folder_outlined,
  ServiceKind.valhalla || ServiceKind.osrm => Icons.route_outlined,
  ServiceKind.motis => Icons.train_outlined,
  ServiceKind.lichess => Icons.extension_outlined,
};

Future<bool> _sure(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 400, child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('service-sure'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Was bei [services] noch nicht angekommen ist und verloren ginge, eine Zeile
/// je Bereich. Mit [area] nur dessen eigenes.
String _unsent(
  WidgetRef ref,
  Iterable<ServiceConnection> services, {
  String? area,
}) {
  final lines = <String>[];
  for (final plugin in ref.read(enabledPluginsProvider)) {
    if (area != null && plugin.id != area) continue;
    final host = ref.read(pluginHostProvider(plugin.id));
    for (final service in services) {
      if (!service.grants.containsKey(plugin.id)) continue;
      String? lost;
      // Ein Fehler im Bereich darf das Trennen nicht verhindern.
      try {
        lost = plugin.unsent(host, service.id);
      } catch (_) {}
      if (lost != null) lines.add('${plugin.name}: $lost');
    }
  }
  return lines.join('\n');
}

/// Sagt den Bereichen, dass die Freigabe von [services] endet. Mit [area] nur
/// diesem.
Future<void> _forget(
  WidgetRef ref,
  Iterable<ServiceConnection> services, {
  String? area,
}) async {
  for (final plugin in ref.read(enabledPluginsProvider)) {
    if (area != null && plugin.id != area) continue;
    final host = ref.read(pluginHostProvider(plugin.id));
    for (final service in services) {
      if (!service.grants.containsKey(plugin.id)) continue;
      // Weder ein Fehler noch ein hängender Bereich darf das Trennen verhindern.
      try {
        await plugin
            .forgetService(host, service.id)
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }
}

/// Fragt nach, wenn [area] mit seinen Freigaben Ungesendetes verlöre. Bei `true`
/// hat der Bereich danach alles von dort vergessen. Ohne
/// [serviceId] geht es um alle.
Future<bool> mayLoseUnsent(
  BuildContext context,
  WidgetRef ref,
  String area, {
  String? serviceId,
}) async {
  final all = ref.read(servicesProvider).value ?? const [];
  final services = [
    for (final s in all)
      if (serviceId == null || s.id == serviceId) s,
  ];
  final lost = _unsent(ref, services, area: area);
  final agreed =
      lost.isEmpty ||
      await _sure(
        context,
        'Ungesendetes verwerfen?',
        'Noch nicht beim Dienst angekommen:\n$lost\n\nOhne die Freigabe geht '
            'das verloren.',
        'Verwerfen',
      );
  if (agreed) await _forget(ref, services, area: area);
  return agreed;
}

class _ServicesDialog extends ConsumerWidget {
  const _ServicesDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final services = ref.watch(servicesProvider).value ?? const [];
    final names = {for (final p in ref.watch(pluginsProvider)) p.id: p.name};
    return AlertDialog(
      title: const Text('Externe Dienste'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Eigene Dienste wie Vikunja oder Immich. Adresse und '
                'Zugangsdaten bleiben auf diesem Gerät. Ein Bereich sieht sie '
                'nie und fragt nur, was du ihm freigibst.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              for (final service in services)
                ListTile(
                  key: Key('service-${service.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(serviceIcon(service.kind), color: skin.accent),
                  title: Text(service.name),
                  subtitle: Text(
                    [
                      '${service.kind.label}, ${service.host}',
                      if (service.grants.isEmpty)
                        'Für keinen Bereich freigegeben'
                      else
                        service.grants.entries
                            .map(
                              (e) =>
                                  '${names[e.key] ?? e.key}: '
                                  '${e.value ? 'lesen und ändern' : 'lesen'}',
                            )
                            .join('\n'),
                    ].join('\n'),
                  ),
                  trailing: PopupMenuButton<VoidCallback>(
                    key: Key('service-menu-${service.id}'),
                    tooltip: 'Mehr',
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      if (service.kind.needsSecret)
                        PopupMenuItem(
                          key: const Key('service-renew'),
                          value: () => showServiceSetup(
                            context,
                            service.kind,
                            renew: service,
                          ),
                          child: const MenuLine(
                            Icons.key_outlined,
                            'Zugangsdaten erneuern',
                          ),
                        ),
                      PopupMenuItem(
                        key: const Key('service-remove'),
                        value: () => _remove(context, ref, service),
                        child: const MenuLine(Icons.link_off, 'Trennen'),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 24),
              const Text(
                'Verbinden',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final kind in ServiceKind.values)
                ListTile(
                  key: Key('service-add-${kind.name}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(serviceIcon(kind), color: skin.textMuted),
                  title: Text(kind.label),
                  subtitle: Text(kind.about),
                  onTap: () => showServiceSetup(context, kind),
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

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    ServiceConnection service,
  ) async {
    final services = ref.read(servicesProvider.notifier);
    final lost = _unsent(ref, [service]);
    if (await _sure(
      context,
      '${service.name} trennen?',
      '${lost.isEmpty ? '' : 'Noch nicht beim Dienst angekommen, das geht '
                    'verloren:\n$lost\n\n'}'
          'Simul löscht Adresse und Zugangsdaten auf diesem Gerät. Beim Dienst '
          'selbst bleibt alles, auch der Token: Widerrufe ihn dort, wenn du '
          'ihn nicht mehr brauchst.',
      'Trennen',
    )) {
      await _forget(ref, [service]);
      await services.remove(service.id);
    }
  }
}

class _SetupDialog extends ConsumerStatefulWidget {
  const _SetupDialog({required this.kind, this.renew});

  final ServiceKind kind;
  final ServiceConnection? renew;

  @override
  ConsumerState<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends ConsumerState<_SetupDialog> {
  late final _name = TextEditingController(
    text: widget.renew?.name ?? widget.kind.label,
  );
  // Beim Erneuern gilt die gespeicherte Adresse, nicht die übliche.
  late final _address = TextEditingController(
    text: widget.renew == null ? specOf(widget.kind).usual : null,
  );
  final _user = TextEditingController();
  final _secret = TextEditingController();
  bool _busy = false;
  bool _protected = true;
  String? _error;

  /// Was die Adresse ergeben hat und noch zu bestätigen ist.
  ServiceFindings? _findings;
  ServiceAccess? _access;

  ServiceKind get _kind => widget.kind;

  @override
  void initState() {
    super.initState();
    ref.read(servicesProvider.notifier).isProtected().then((value) {
      if (mounted) setState(() => _protected = value);
    });
  }

  @override
  void dispose() {
    for (final field in [_name, _address, _user, _secret]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<ServiceAccess> _entered() async {
    final secret = _secret.text.trim();
    final user = _user.text.trim();
    if (_kind.needsUser && user.isEmpty) {
      throw const FormatException('Der Benutzername fehlt');
    }
    if (_kind.needsUser && user.contains(':')) {
      throw const FormatException(
        'Ein Doppelpunkt geht im Benutzernamen nicht',
      );
    }
    if (_kind.needsSecret && secret.isEmpty) {
      throw FormatException('${_kind.secretLabel} fehlt');
    }
    if (_kind.needsSecret &&
        !_kind.needsUser &&
        !RegExp(r'^[\x21-\x7e]+$').hasMatch(secret)) {
      throw FormatException('${_kind.secretLabel} enthält fremde Zeichen');
    }
    final Uri address;
    if (widget.renew case final renew?) {
      final old = await ref.read(servicesProvider.notifier).accessOf(renew.id);
      if (old == null) {
        throw const FormatException(
          'Die Adresse ist nicht mehr gespeichert. Trenne den Dienst und '
          'verbinde ihn neu.',
        );
      }
      address = old.address;
    } else {
      address = serviceAddress(_kind, _address.text);
    }
    return ServiceAccess(
      kind: _kind,
      address: address,
      user: user,
      secret: secret,
    );
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step();
    } on FormatException catch (error) {
      _error = error.message;
    } on PluginException catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inspect() => _run(() async {
    final access = await _entered();
    final findings = await ref
        .read(serviceSetupProvider)
        .inspect(access.address);
    if (!mounted) return;
    _access = access.copyWith(certificate: findings.certificate?.fingerprint);
    if (findings.isEmpty) return _finish();
    _findings = findings;
  });

  Future<void> _finish() async {
    final services = ref.read(servicesProvider.notifier);
    final name = _name.text.trim();
    final (access, warning) = await ref
        .read(serviceSetupProvider)
        .verify(_access!);
    if (!mounted) return;
    if (warning != null &&
        !await _sure(context, 'Trotzdem verbinden?', warning, 'Verbinden')) {
      return;
    }
    final id = await services.save(
      name.isEmpty ? _kind.label : name,
      access,
      replace: widget.renew?.id,
    );
    if (mounted) Navigator.pop(context, id);
  }

  Widget _field(
    String key,
    TextEditingController text,
    String label, {
    bool hidden = false,
    String? helper,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      key: Key(key),
      controller: text,
      enabled: !_busy,
      obscureText: hidden,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, helperText: helper),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final findings = _findings;
    final muted = TextStyle(color: skin.textMuted, fontSize: 13);
    return AlertDialog(
      title: Text(
        widget.renew == null
            ? '${_kind.label} verbinden'
            : 'Zugangsdaten erneuern',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (findings == null) ...[
                Text(specOf(_kind).hint, style: muted),
                const SizedBox(height: 8),
                if (widget.renew == null) ...[
                  _field('service-name', _name, 'Name'),
                  _field(
                    'service-address',
                    _address,
                    'Adresse',
                    hidden: _kind.addressIsSecret,
                    keyboard: TextInputType.url,
                  ),
                ],
                if (_kind.needsUser)
                  _field('service-user', _user, 'Benutzername'),
                if (_kind.needsSecret)
                  _field(
                    'service-secret',
                    _secret,
                    _kind.secretLabel,
                    hidden: true,
                  ),
                if (!_protected)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Hier ist kein Schlüsselbund erreichbar. Die '
                      'Zugangsdaten lägen unverschlüsselt in einer Datei, die '
                      'nur dein Benutzer lesen darf.',
                      key: const Key('service-unprotected'),
                      style: TextStyle(color: skin.danger, fontSize: 13),
                    ),
                  ),
              ] else ...[
                Text('Simul hat unter ${_access!.address.host} nachgesehen:'),
                if (findings.isPrivate)
                  const _Finding(
                    Icons.home_outlined,
                    'Der Dienst steht in deinem eigenen Netz. Unterwegs '
                    'erreichst du ihn nur über ein VPN.',
                  ),
                if (findings.isPlain)
                  const _Finding(
                    Icons.lock_open_outlined,
                    'Die Verbindung ist nicht verschlüsselt. Wer in diesem Netz '
                    'mithört, sieht Zugangsdaten und Inhalte.',
                  ),
                if (findings.certificate case final certificate?) ...[
                  _Finding(
                    Icons.gpp_maybe_outlined,
                    'Das Zertifikat bestätigt kein bekannter Aussteller. '
                    'Vergleiche den Fingerabdruck (SHA-256) mit dem auf deinem '
                    'Server. Simul nimmt danach nur noch genau dieses.\n'
                    '${certificate.subject}, gültig bis '
                    '${certificate.until.day}.${certificate.until.month}.'
                    '${certificate.until.year}',
                  ),
                  SelectableText(
                    certificate.fingerprint,
                    key: const Key('service-fingerprint'),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    key: const Key('service-error'),
                    style: TextStyle(color: skin.danger),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: findings == null
              ? () => Navigator.pop(context)
              : _busy
              ? null
              : () => setState(() {
                  _findings = null;
                  _error = null;
                }),
          child: Text(findings == null ? 'Abbrechen' : 'Zurück'),
        ),
        FilledButton(
          key: const Key('service-next'),
          onPressed: _busy
              ? null
              : findings == null
              ? _inspect
              : () => _run(_finish),
          child: Text(
            _busy
                ? 'Prüft …'
                : findings == null
                ? 'Verbinden'
                : 'Das passt',
          ),
        ),
      ],
    );
  }
}

class _Finding extends StatelessWidget {
  const _Finding(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: context.skin.textMuted),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _ConsentDialog extends ConsumerStatefulWidget {
  const _ConsentDialog({required this.plugin, required this.use});

  final SimulPlugin plugin;
  final ServiceUse use;

  @override
  ConsumerState<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends ConsumerState<_ConsentDialog> {
  String? _chosen;
  bool _writes = false;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final use = widget.use;
    final services = [
      for (final s in ref.watch(servicesProvider).value ?? const [])
        if (s.kind == use.kind) s,
    ];
    final chosen =
        services.where((s) => s.id == _chosen).firstOrNull ??
        services.firstOrNull;
    return AlertDialog(
      title: Text('${use.kind.label} für ${widget.plugin.name}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(use.why),
              const SizedBox(height: 8),
              Text(
                'Der Bereich sieht weder Adresse noch Zugangsdaten. Du kannst '
                'die Freigabe jederzeit in seinen Einstellungen zurücknehmen.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: chosen?.id,
                onChanged: (id) => setState(() => _chosen = id),
                child: Column(
                  children: [
                    for (final service in services)
                      RadioListTile<String>(
                        key: Key('consent-${service.id}'),
                        contentPadding: EdgeInsets.zero,
                        value: service.id,
                        title: Text(service.name),
                        subtitle: Text(service.host),
                      ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('consent-new'),
                  onPressed: () async {
                    final id = await showServiceSetup(context, use.kind);
                    if (id != null && mounted) setState(() => _chosen = id);
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    services.isEmpty
                        ? '${use.kind.label} verbinden'
                        : 'Anderen Dienst verbinden',
                  ),
                ),
              ),
              if (use.writes && chosen != null)
                SwitchListTile(
                  key: const Key('consent-write'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auch ändern'),
                  subtitle: const Text(
                    'Anlegen, ändern und löschen. Sonst liest der Bereich nur.',
                  ),
                  value: _writes,
                  onChanged: (value) => setState(() => _writes = value),
                ),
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
          key: const Key('consent-allow'),
          onPressed: chosen == null
              ? null
              : () async {
                  await ref
                      .read(servicesProvider.notifier)
                      .grant(
                        chosen.id,
                        widget.plugin.id,
                        canWrite: use.writes && _writes,
                      );
                  if (context.mounted) Navigator.pop(context, chosen.id);
                },
          child: const Text('Freigeben'),
        ),
      ],
    );
  }
}

/// Die Freigaben eines Bereichs, in dessen Einstellungen.
class AreaServices extends ConsumerWidget {
  const AreaServices({super.key, required this.plugin});

  final SimulPlugin plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final services = ref.watch(servicesProvider).value ?? const [];
    final notifier = ref.read(servicesProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Externe Dienste',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        for (final use in plugin.services) ...[
          for (final service in services)
            if (service.kind == use.kind)
              if (service.forArea(plugin.id) case final granted?)
                Row(
                  children: [
                    Icon(serviceIcon(use.kind), color: skin.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(service.name),
                          Text(
                            '${service.host}, '
                            '${granted.canWrite ? 'lesen und ändern' : 'nur lesen'}',
                            style: TextStyle(
                              color: skin.textMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (use.writes)
                      Tooltip(
                        message: 'Ändern erlauben',
                        child: Switch(
                          key: Key('area-service-write-${service.id}'),
                          value: granted.canWrite,
                          onChanged: (value) => notifier.grant(
                            service.id,
                            plugin.id,
                            canWrite: value,
                          ),
                        ),
                      ),
                    IconButton(
                      key: Key('area-service-revoke-${service.id}'),
                      tooltip: 'Freigabe zurücknehmen',
                      onPressed: () async {
                        if (await mayLoseUnsent(
                          context,
                          ref,
                          plugin.id,
                          serviceId: service.id,
                        )) {
                          await notifier.revoke(service.id, plugin.id);
                        }
                      },
                      icon: const Icon(Icons.link_off, size: 20),
                    ),
                  ],
                ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: Key('area-service-add-${use.kind.name}'),
              onPressed: () => showServiceConsent(context, plugin, use),
              icon: const Icon(Icons.add, size: 18),
              label: Text('${use.kind.label} freigeben'),
            ),
          ),
        ],
      ],
    );
  }
}
