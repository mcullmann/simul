import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import 'app_window.dart';

/// Weiterlaufen ohne Fenster und Start mit dem Rechner.
class BackgroundSettings extends ConsumerStatefulWidget {
  const BackgroundSettings({super.key});

  @override
  ConsumerState<BackgroundSettings> createState() => _BackgroundSettingsState();
}

class _BackgroundSettingsState extends ConsumerState<BackgroundSettings> {
  /// `null`, solange das System noch nicht geantwortet hat.
  bool? _autostart;
  bool _failed = false;
  bool _batteryLimited = false;
  late final AppLifecycleListener _lifecycle;

  AppWindow get _window => ref.read(appWindowProvider);

  @override
  void initState() {
    super.initState();
    if (_window.canAutostart) _read();
    _readBattery();
    // Die Frage des Systems liegt vor Simul. Danach kann es anders aussehen.
    _lifecycle = AppLifecycleListener(onResume: _readBattery);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readBattery() async {
    final limited = await _window.batteryLimited();
    if (mounted) setState(() => _batteryLimited = limited);
  }

  Future<void> _read() async {
    final on = await _window.autostart();
    if (mounted) setState(() => _autostart = on);
  }

  Future<void> _change(bool on) async {
    final done = await _window.setAutostart(on);
    if (!mounted) return;
    setState(() => _failed = !done);
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final autostart = _autostart;
    final onPhone = _window.onPhone;
    return Column(
      children: [
        SwitchListTile(
          key: const Key('keep-running-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            onPhone ? 'Verbunden bleiben' : 'Nach dem Schließen weiterlaufen',
          ),
          subtitle: Text(
            onPhone
                ? 'Nachrichten und Anrufe kommen auch an, wenn Simul zu ist. '
                      'Android zeigt dafür eine dauerhafte Meldung.'
                : 'Nachrichten und Anrufe kommen weiter an. Beenden geht über '
                      'das Menü.',
          ),
          value: settings.keepRunning,
          onChanged: (value) => ref
              .read(settingsProvider.notifier)
              .change(settings.copyWith(keepRunning: value)),
        ),
        if (settings.keepRunning && _batteryLimited)
          ListTile(
            key: const Key('allow-battery'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Vom Stromsparen ausnehmen'),
            subtitle: const Text(
              'Sonst hält Android die Verbindung an, sobald das Handy eine '
              'Weile liegt. Kostet etwas Akku.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _window.allowBattery,
          ),
        if (autostart != null)
          SwitchListTile(
            key: const Key('autostart-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Mit dem Rechner starten'),
            subtitle: Text(
              _failed
                  ? 'Das hat nicht geklappt'
                  : 'Ohne Fenster, gleich nach deiner Anmeldung am Rechner.',
            ),
            value: autostart,
            onChanged: _change,
          ),
      ],
    );
  }
}
