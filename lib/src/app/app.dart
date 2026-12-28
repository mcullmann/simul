import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../background/keep_running.dart';
import '../chat/scheduled.dart';
import '../devices/clipboard_sync.dart';
import '../dock/dock.dart';
import '../dock/dock_state.dart';
import '../door/doors.dart';
import '../emergency/emergency.dart';
import '../letter/letters.dart';
import '../lock/lock_gate.dart';
import '../meeting/meetings.dart';
import '../notify/notifier.dart';
import '../notify/reminders.dart';
import '../plugin/areas.dart';
import '../shortcuts/quick_actions.dart';
import '../settings/settings.dart';
import '../status/status.dart';
import '../vanish/vanish.dart';
import 'router.dart';
import 'theme.dart';

class MessengerApp extends ConsumerWidget {
  const MessengerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final skin = ref.watch(activeSkinProvider);
    // Hält die Weitergabe neuer Nachrichten an das System am Leben.
    ref.watch(notificationBridgeProvider);
    ref.watch(keepRunningProvider);
    ref.watch(dockProvider);
    ref.watch(clipboardSyncProvider);
    ref.watch(meetingReminderProvider);
    ref.watch(reminderBridgeProvider);
    ref.watch(letterNoticeProvider);
    ref.watch(doorCallProvider);
    ref.watch(emergencyRunnerProvider);
    ref.watch(statusExpiryProvider);
    ref.watch(scheduledSenderProvider);
    ref.watch(vanishSweeperProvider);
    ref.watch(runningPluginsProvider);
    // In der schmalen Ansicht am Bildschirmrand zählt jeder Punkt Breite.
    final docked = ref.watch(dockedProvider) != null;
    ThemeData themed(Brightness brightness) {
      final theme = buildTheme(skin, settings.accent, brightness);
      if (!docked) return theme;
      return theme.copyWith(
        dialogTheme: theme.dialogTheme.copyWith(
          insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
        ),
      );
    }

    return MaterialApp.router(
      title: 'Simul',
      // Simul spricht Deutsch. Ohne das kämen Kontextmenüs, Kalender und
      // Ansagen für Vorlesehilfen auf Englisch.
      locale: const Locale('de'),
      supportedLocales: const [Locale('de')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: themed(Brightness.light),
      darkTheme: themed(Brightness.dark),
      themeMode: switch (skin.brightness) {
        Brightness.light => ThemeMode.light,
        Brightness.dark => ThemeMode.dark,
        null => settings.themeMode,
      },
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => LockGate(child: QuickActions(child: child!)),
    );
  }
}
