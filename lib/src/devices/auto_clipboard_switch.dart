import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import 'clipboard_sync.dart';
import 'system_clipboard.dart';

/// Schalter für das Senden von selbst. Vor dem Einschalten warnt er.
class AutoClipboardSwitch extends ConsumerWidget {
  const AutoClipboardSwitch({super.key});

  Future<void> _change(BuildContext context, WidgetRef ref, bool on) async {
    if (!on) {
      final controller = ref.read(settingsProvider.notifier);
      await controller.change(
        controller.current.copyWith(autoClipboard: false),
      );
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => _Warning(clipboard: ref.read(systemClipboardProvider)),
    );
    if (sure == true && context.mounted) await enableAutoClipboard(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(settingsProvider.select((s) => s.autoClipboard));
    return SwitchListTile(
      key: const Key('auto-clipboard-switch'),
      contentPadding: EdgeInsets.zero,
      title: const Text('Alles Kopierte von selbst senden'),
      subtitle: Text(
        on
            ? 'Achtung: Auch kopierte Passwörter gehen an deine anderen Geräte.'
            : 'Dauerhaft und ohne Knopfdruck, auch Passwörter.',
        style: on ? TextStyle(color: context.skin.danger) : null,
      ),
      value: on,
      onChanged: (value) => _change(context, ref, value),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.clipboard});

  final SystemClipboard clipboard;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return AlertDialog(
      key: const Key('auto-clipboard-warning'),
      icon: Icon(Icons.warning_amber_rounded, color: context.skin.danger),
      title: const Text('Auch Passwörter werden gesendet'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Jeder Text, den du auf diesem Gerät kopierst, landet sofort in '
              'der Zwischenablage deiner anderen Geräte. Dort können ihn '
              'andere Apps lesen, und wer davor sitzt, kann ihn einfügen.',
            ),
            gap,
            const Text(
              'Was ein Passwort-Manager als vertraulich kennzeichnet, lässt '
              'Simul aus. Das tun aber nicht alle, und ein von Hand kopiertes '
              'Passwort erkennt Simul nicht.',
            ),
            gap,
            const Text(
              'Der Weg ist Ende-zu-Ende-verschlüsselt und führt nur zu deinen '
              'bestätigten Geräten. Schalte das Senden auf jedem Gerät ein, '
              'von dem etwas ausgehen soll.',
            ),
            if (clipboard.onPhone) ...[
              gap,
              Text(
                'Am Handy geht das nur, während Simul offen ist: Nach dem '
                'Kopieren kurz Simul öffnen.'
                '${clipboard.asksBeforeReading ? ' Das iPhone fragt dabei '
                          'jedes Mal nach. Dauerhaft erlauben kannst du es in '
                          'den iPhone-Einstellungen bei Simul unter „Aus '
                          'anderen Apps einsetzen“, sobald es einmal gefragt '
                          'hat.' : ''}',
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('auto-clipboard-cancel'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('auto-clipboard-confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Trotzdem einschalten'),
        ),
      ],
    );
  }
}
