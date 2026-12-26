import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

import '../plugin/area_accounts.dart';
import '../app/router.dart';
import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../background/app_window.dart';
import '../chat/chat_providers.dart';
import '../community/community_providers.dart';
import '../lock/app_lock.dart';
import '../plugin/api.dart';
import '../plugin/areas.dart';
import '../plugin/host.dart';
import '../settings/settings.dart';
import 'reminders.dart';

/// Benachrichtigungen des Betriebssystems. Tests ersetzen sie durch eine Attrappe.
abstract interface class SystemNotifier {
  /// `onOpen` wird gerufen, wenn der Nutzer eine Benachrichtigung antippt.
  Future<void> init(void Function(String roomId) onOpen);

  Future<void> show({
    required String roomId,
    required String title,
    required String body,
    bool call = false,
  });

  /// Ob das System Meldungen zu einer Zeit zeigen kann, auch wenn Simul zu ist.
  bool get plans;

  /// Ersetzt alles Geplante. Was zu den Bereichen in [keep] gehört, bleibt.
  Future<void> plan(List<PlannedNote> notes, {Set<String> keep = const {}});
}

class LocalSystemNotifier implements SystemNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _launchChecked = false;

  @override
  Future<void> init(void Function(String roomId) onOpen) async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_simul'),
          iOS: DarwinInitializationSettings(),
          macOS: DarwinInitializationSettings(),
          linux: LinuxInitializationSettings(defaultActionName: 'Öffnen'),
          windows: WindowsInitializationSettings(
            appName: 'Simul',
            appUserModelId: 'app.simul.client',
            guid: '5d0f7d0e-6c0b-4a57-9d55-2f4a6f0c1b7e',
          ),
        ),
        onDidReceiveNotificationResponse: (response) {
          final roomId = response.payload;
          if (roomId != null) onOpen(roomId);
        },
      );
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
      }
      _ready = true;
      if (!_launchChecked && defaultTargetPlatform == TargetPlatform.android) {
        // Hat eine Meldung Simul erst gestartet, erfährt man das nur so.
        _launchChecked = true;
        final launch = await _plugin.getNotificationAppLaunchDetails();
        final roomId = launch?.notificationResponse?.payload;
        if ((launch?.didNotificationLaunchApp ?? false) && roomId != null) {
          onOpen(roomId);
        }
      }
    } catch (_) {
      // Kein Benachrichtigungsdienst vorhanden: Die App läuft ohne weiter.
    }
  }

  @override
  Future<void> show({
    required String roomId,
    required String title,
    required String body,
    bool call = false,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        // Eine Benachrichtigung je Chat; eine neue ersetzt die alte.
        id: roomId.hashCode & 0x7fffffff,
        title: title,
        body: body,
        payload: roomId,
        notificationDetails: NotificationDetails(
          android: call
              ? AndroidNotificationDetails(
                  'calls',
                  'Anrufe',
                  importance: Importance.max,
                  priority: Priority.max,
                  category: AndroidNotificationCategory.call,
                  // Den Klingelton spielt Simul selbst.
                  playSound: false,
                  timeoutAfter: callRingTime.inMilliseconds,
                )
              : const AndroidNotificationDetails(
                  'messages',
                  'Nachrichten',
                  importance: Importance.high,
                  priority: Priority.high,
                  category: AndroidNotificationCategory.message,
                ),
        ),
      );
    } catch (_) {
      // Eine verlorene Benachrichtigung ist kein Fehler für den Nutzer.
    }
  }

  // Windows kann Geplantes ohne Installationspaket nicht zurücknehmen.
  @override
  bool get plans => const {
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  }.contains(defaultTargetPlatform);

  @override
  Future<void> plan(
    List<PlannedNote> notes, {
    Set<String> keep = const {},
  }) async {
    if (!plans) return;
    try {
      final wanted = {for (final note in notes) note.id};
      for (final old in await _plugin.pendingNotificationRequests()) {
        final area = old.payload?.replaceFirst(areaPayload, '');
        if (wanted.contains(old.id) || keep.contains(area)) continue;
        await _plugin.cancel(id: old.id);
      }
      if (!_ready || notes.isEmpty) return;
      // Auf die Minute genau nur, wenn der Nutzer es dem System erlaubt hat.
      final exact = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.canScheduleExactNotifications();
      for (final note in notes) {
        await _plugin.zonedSchedule(
          id: note.id,
          scheduledDate: TZDateTime.from(note.at, UTC),
          title: note.title,
          body: note.body,
          payload: '$areaPayload${note.area}',
          androidScheduleMode: exact ?? false
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'reminders',
              'Erinnerungen',
              importance: Importance.high,
              priority: Priority.high,
              category: AndroidNotificationCategory.reminder,
            ),
          ),
        );
      }
    } catch (_) {
      // Ohne Benachrichtigungsdienst gibt es keine Erinnerungen.
    }
  }
}

final systemNotifierProvider = Provider<SystemNotifier>(
  (ref) => LocalSystemNotifier(),
);

/// Ob die App gerade im Vordergrund ist.
bool _appInFront() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

/// Öffnet den Chat zu einer angetippten Meldung.
final openNotificationProvider = Provider<void Function(String roomId)>(
  (ref) => (roomId) {
    unawaited(ref.read(appWindowProvider).show());
    // Hinweise ohne Chat, zum Beispiel dass Simul weiterläuft.
    if (roomId.isEmpty) return;
    final router = ref.read(routerProvider);
    if (roomId.startsWith(areaPayload)) {
      return router.go(areaLocation(roomId.substring(areaPayload.length)));
    }
    if (ref.read(roomProvider(roomId))?.area case final area?) {
      return router.go(areaLocation(area.area, section: inboxSection));
    }
    final isChat = ref
        .read(selectedCommunityProvider.notifier)
        .showRoom(roomId);
    router.go(isChat ? '/room/${Uri.encodeComponent(roomId)}' : '/');
  },
);

/// Reicht Hinweise des Kerns an das System weiter, solange jemand angemeldet
/// ist und Benachrichtigungen eingeschaltet sind. Für den Chat, der gerade
/// offen und sichtbar ist, gibt es keine Benachrichtigung.
final notificationBridgeProvider = Provider<void>((ref) {
  final session = ref.watch(sessionProvider).value;
  final enabled = ref.watch(settingsProvider.select((s) => s.notifications));
  if (session == null || !enabled) return;

  final notifier = ref.watch(systemNotifierProvider);
  final router = ref.watch(routerProvider);
  final ready = notifier.init(ref.watch(openNotificationProvider));

  final core = ref.watch(coreProvider);
  final hints = mergeAccounts(
    ref,
    watch: (account) => core.watchHints(area: account),
    areaOf: (_, hint) => hint.area,
  );
  final subscription = hints.listen((hint) async {
    final openRoom = router.state.pathParameters['roomId'];
    if (_appInFront() && openRoom == hint.roomId) return;
    if (hint.area case final area?) {
      if (hint.isInvite) {
        final room = ref.read(roomProvider(hint.roomId));
        final chat = room == null
            ? PluginChat(id: hint.roomId, name: hint.roomName, isRequest: true)
            : chatOf(room);
        final filter = ref.read(requestFilterProvider(area));
        if (room?.area?.access == null && !showsRequest(filter, chat)) return;
      }
      await ready;
      return ref
          .read(areaNotesProvider)
          .show(
            area,
            payload: hint.roomId,
            title: hint.roomName,
            from: hint.isInvite || hint.body == null
                ? null
                : hint.senderName.isEmpty
                ? hint.roomName
                : hint.senderName,
            text: hint.isInvite
                ? 'Möchte mit dir schreiben'
                : hint.body ?? 'Neue Nachricht',
          );
    }
    final room = ref.read(roomProvider(hint.roomId));
    final text = hint.isInvite
        ? 'Einladung zu einem Chat'
        : (hint.body ?? 'Neue Nachricht');
    final direct = room?.isDirect ?? hint.senderName == hint.roomName;
    await ready;
    if (ref.read(appLockProvider).locked) {
      // Was hinter der Sperre steht, gehört auch nicht in die Meldung.
      await notifier.show(
        roomId: hint.roomId,
        title: 'Simul',
        body: 'Neue Nachricht',
      );
      return;
    }
    await notifier.show(
      roomId: hint.roomId,
      title: hint.roomName,
      body: direct || hint.isInvite || hint.senderName.isEmpty
          ? text
          : '${hint.senderName}: $text',
    );
  }, onError: (_) {});
  ref.onDispose(subscription.cancel);
});
