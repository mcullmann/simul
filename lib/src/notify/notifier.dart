import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugin/area_accounts.dart';
import '../app/router.dart';
import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../community/community_providers.dart';
import '../plugin/areas.dart';
import '../settings/settings.dart';

/// Benachrichtigungen des Betriebssystems. Tests ersetzen sie durch eine Attrappe.
abstract interface class SystemNotifier {
  /// `onOpen` wird gerufen, wenn der Nutzer eine Benachrichtigung antippt.
  Future<void> init(void Function(String roomId) onOpen);

  Future<void> show({
    required String roomId,
    required String title,
    required String body,
  });
}

class LocalSystemNotifier implements SystemNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  @override
  Future<void> init(void Function(String roomId) onOpen) async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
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
          if (roomId != null && roomId.isNotEmpty) onOpen(roomId);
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
    } catch (_) {
      // Kein Benachrichtigungsdienst vorhanden: Die App läuft ohne weiter.
    }
  }

  @override
  Future<void> show({
    required String roomId,
    required String title,
    required String body,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        // Eine Benachrichtigung je Chat; eine neue ersetzt die alte.
        id: roomId.hashCode & 0x7fffffff,
        title: title,
        body: body,
        payload: roomId,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'messages',
            'Nachrichten',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (_) {
      // Eine verlorene Benachrichtigung ist kein Fehler für den Nutzer.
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

/// Reicht Hinweise des Kerns an das System weiter, solange jemand angemeldet
/// ist und Benachrichtigungen eingeschaltet sind. Für den Chat, der gerade
/// offen und sichtbar ist, gibt es keine Benachrichtigung.
final notificationBridgeProvider = Provider<void>((ref) {
  final session = ref.watch(sessionProvider).value;
  final enabled = ref.watch(settingsProvider.select((s) => s.notifications));
  if (session == null || !enabled) return;

  final notifier = ref.watch(systemNotifierProvider);
  final router = ref.watch(routerProvider);
  final ready = notifier.init((roomId) {
    if (roomId.startsWith(areaPayload)) {
      return router.go(areaLocation(roomId.substring(areaPayload.length)));
    }
    if (ref
            .read(allRoomsProvider)
            .value
            ?.where((r) => r.id == roomId)
            .firstOrNull
            ?.area
        case final area?) {
      return router.go(areaLocation(area.area, section: inboxSection));
    }
    final isChat = ref
        .read(selectedCommunityProvider.notifier)
        .showRoom(roomId);
    router.go(isChat ? '/room/${Uri.encodeComponent(roomId)}' : '/');
  });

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
      await ready;
      return ref
          .read(areaNotesProvider)
          .show(
            area,
            payload: hint.roomId,
            title: hint.roomName,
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
