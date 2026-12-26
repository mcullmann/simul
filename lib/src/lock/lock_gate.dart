import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../home/all_apps.dart';
import '../home/phone_apps.dart';
import '../skin/skin.dart';
import 'app_lock.dart';

/// Liegt um die ganze App und verdeckt sie, solange sie gesperrt ist. Dahinter
/// läuft alles weiter, auch ein Anruf.
class LockGate extends ConsumerWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    final hidden = lock.locked || lock.covered;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: TickerMode(
              enabled: !hidden,
              child: Offstage(offstage: hidden, child: child),
            ),
          ),
        ),
        if (hidden) _LockScreen(lock: lock),
      ],
    );
  }
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen({required this.lock});

  final AppLockState lock;

  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen> {
  bool _showApps = false;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final lock = widget.lock;
    // Als Startbildschirm darf die Sperre nur Simul verschließen, nicht das
    // ganze Telefon.
    final apps = lock.locked
        ? ref.watch(phoneAppsProvider).value ?? const <PhoneApp>[]
        : const <PhoneApp>[];
    return Material(
      key: const Key('lock-screen'),
      color: skin.background,
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_showApps && apps.isNotEmpty) const SizedBox(height: 24),
            Icon(Icons.lock_outline, size: 40, color: skin.textMuted),
            const SizedBox(height: 14),
            Text(
              'Simul',
              style: TextStyle(
                color: skin.text,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (lock.locked) ...[
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('unlock'),
                onPressed: lock.asking
                    ? null
                    : () => ref.read(appLockProvider.notifier).unlock(),
                child: const Text('Entsperren'),
              ),
            ],
            if (apps.isNotEmpty) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('lock-apps'),
                onPressed: () => setState(() => _showApps = !_showApps),
                child: Text(_showApps ? 'Apps ausblenden' : 'Andere Apps'),
              ),
              if (_showApps)
                Expanded(
                  child: GridView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 96,
                          mainAxisExtent: 96,
                        ),
                    children: [
                      for (final app in apps)
                        PhoneAppButton(
                          app: app,
                          menu: false,
                          onTap: (app) =>
                              ref.read(phoneHomeProvider).open(app.id),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Der Abschnitt in den Einstellungen.
class LockSetting extends ConsumerStatefulWidget {
  const LockSetting({super.key, required this.after});

  final int? after;

  @override
  ConsumerState<LockSetting> createState() => _LockSettingState();
}

class _LockSettingState extends ConsumerState<LockSetting> {
  String? _error;

  Future<void> _change(int? after) async {
    final error = await ref.read(appLockProvider.notifier).change(after);
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('lock-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Simul sperren'),
          subtitle: const Text(
            'Öffnet sich mit der Entsperrung des Geräts. Ein eigenes Passwort '
            'gibt es nicht.',
          ),
          value: widget.after != null,
          onChanged: (on) => _change(on ? 0 : null),
        ),
        if (widget.after != null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MapEntry(:key, :value) in lockChoices.entries)
                ChoiceChip(
                  key: Key('lock-$key'),
                  label: Text(value),
                  selected: widget.after == key,
                  onSelected: (_) => _change(key),
                ),
            ],
          ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error,
              key: const Key('lock-error'),
              style: TextStyle(color: skin.danger, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
