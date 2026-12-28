import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/registry.dart';
import '../settings/settings.dart';
import 'phone_apps.dart';

/// Womit Simul beginnt und ob es der Startbildschirm des Telefons ist. Steht
/// bei den Bereichen, ohne sie in den Einstellungen.
class StartSettings extends ConsumerWidget {
  const StartSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Column(
      children: [
        SwitchListTile(
          key: const Key('opens-on-start'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Mit der Startseite beginnen'),
          subtitle: Text(
            ref.watch(showAreasProvider)
                ? 'Termine, Lieblingsmenschen und Bereiche auf einen Blick. '
                      'Sonst beginnt Simul mit den Chats.'
                : 'Termine und Lieblingsmenschen auf einen Blick. Sonst '
                      'beginnt Simul mit den Chats.',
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
    );
  }
}
