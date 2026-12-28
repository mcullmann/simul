import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/login_page.dart';
import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../forum/forum_home_page.dart';
import '../home/start_page.dart';
import '../plugin/area_page.dart';
import '../plugin/registry.dart';
import '../settings/settings.dart';
import 'app_frame.dart';
import 'home_shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final location = state.matchedLocation;
      if (session.isLoading) return location == '/start' ? null : '/start';
      final signedIn = session.value != null;
      if (!signedIn) return location == '/login' ? null : '/login';
      // Auch eine alte Meldung des Systems führt in keinen ruhenden Bereich.
      if (state.uri.path.startsWith('/area/') && !ref.read(showAreasProvider)) {
        return '/';
      }
      if (location != '/login' && location != '/start') return null;
      return ref.read(settingsProvider).opensOnStart ? startLocation : '/';
    },
    routes: [
      GoRoute(
        path: '/start',
        builder: (context, state) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      ShellRoute(
        pageBuilder: (context, state, child) => NoTransitionPage(
          child: AppFrame(location: state.uri, child: child),
        ),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: HomeShell()),
          ),
          GoRoute(
            path: startLocation,
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: StartPage()),
          ),
          GoRoute(
            path: forumHomeLocation,
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: HomeShell(forums: true)),
          ),
          GoRoute(
            path: '/area/:areaId',
            pageBuilder: (context, state) => NoTransitionPage(
              child: AreaPage(
                areaId: state.pathParameters['areaId']!,
                section: state.uri.queryParameters['section'],
              ),
            ),
          ),
          GoRoute(
            path: '/room/:roomId',
            pageBuilder: (context, state) => NoTransitionPage(
              child: _RoomPage(
                roomId: state.pathParameters['roomId']!,
                threadId: state.uri.queryParameters['thread'],
                eventId: state.uri.queryParameters['event'],
              ),
            ),
          ),
        ],
      ),
    ],
  );
  ref.listen(sessionProvider, (previous, next) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});

/// Ein Raum erscheint dort, wo er hingehört: bei den privaten Chats oder im
/// Bereich seines Plugins.
class _RoomPage extends ConsumerWidget {
  const _RoomPage({
    required this.roomId,
    required this.threadId,
    required this.eventId,
  });

  final String roomId;
  final String? threadId;
  final String? eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final area = ref.watch(roomProvider(roomId).select((r) => r?.area?.area));
    if (area != null && !ref.watch(showAreasProvider)) return const HomeShell();
    return area == null
        ? HomeShell(roomId: roomId, threadId: threadId, eventId: eventId)
        : AreaPage(
            areaId: area,
            roomId: roomId,
            threadId: threadId,
            eventId: eventId,
          );
  }
}
