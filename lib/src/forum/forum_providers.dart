import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';

/// Themen, Regeln, gesperrte Beiträge und die eigenen Rechte in einem Forum.
/// Der Server meldet Änderungen nicht von selbst, deshalb wird beim Öffnen
/// neu gefragt.
final forumProvider = FutureProvider.autoDispose.family<ForumInfo, String>((
  ref,
  roomId,
) {
  ref.watch(sessionProvider);
  return ref.watch(coreProvider).forum(roomId);
}, retry: (_, _) => null);
