import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/login_page.dart';
import '../auth/session_controller.dart';
import '../forum/forum_home_page.dart';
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
      return (location == '/login' || location == '/start') ? '/' : null;
    },
    routes: [
      GoRoute(
        path: '/start',
        builder: (context, state) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(
        path: '/',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: HomeShell()),
      ),
      GoRoute(
        path: forumHomeLocation,
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: HomeShell(forums: true)),
      ),
      GoRoute(
        path: '/room/:roomId',
        pageBuilder: (context, state) => NoTransitionPage(
          child: HomeShell(
            roomId: state.pathParameters['roomId'],
            threadId: state.uri.queryParameters['thread'],
            eventId: state.uri.queryParameters['event'],
          ),
        ),
      ),
    ],
  );
  ref.listen(sessionProvider, (previous, next) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});
