import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

/// Die Kennungen von allem, was gemerkt ist.
final savedIdsProvider = FutureProvider<Set<String>>((ref) async {
  if (ref.watch(sessionProvider).value == null) return const {};
  return (await ref.watch(coreProvider).savedIds()).toSet();
}, retry: (_, _) => null);

/// Alles Gemerkte mit Titel, das zuletzt Gemerkte zuerst.
final savedPostsProvider = FutureProvider.autoDispose<List<SavedInfo>>((ref) {
  ref.watch(sessionProvider);
  return ref.watch(coreProvider).savedPosts();
}, retry: (_, _) => null);

/// Merkt einen Beitrag oder Kommentar oder vergisst ihn und sagt, ob es ging.
Future<void> setSaved(
  BuildContext context,
  WidgetRef ref,
  String forumId,
  String eventId,
  bool saved,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await ref.read(coreProvider).savePost(forumId, eventId, saved);
    container.invalidate(savedIdsProvider);
    container.invalidate(savedPostsProvider);
    messenger.showSnackBar(
      SnackBar(content: Text(saved ? 'Gemerkt' : 'Nicht mehr gemerkt')),
    );
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
