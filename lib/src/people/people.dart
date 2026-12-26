import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../core/messenger_core.dart';
import '../plugin/area_accounts.dart';

/// Wer in einem Raum ist. Lädt neu, wenn sich in den Räumen etwas ändert.
final peopleProvider = FutureProvider.autoDispose.family<PeopleInfo, String>((
  ref,
  roomId,
) {
  ref.watch(allRoomsProvider);
  return ref.watch(coreProvider).people(roomId);
}, retry: (_, _) => null);

/// Wen man blockiert hat, mit einem Bereich in diesem.
final blockedProvider = FutureProvider.autoDispose
    .family<List<String>, String?>(
      (ref, area) => ref.watch(coreProvider).blockedUsers(area: area),
    );

/// Das eigene Profil, mit einem Bereich so, wie es dort erscheint.
final profileProvider = FutureProvider.autoDispose.family<ProfileInfo, String?>(
  (ref, area) {
    ref.watch(area == null ? sessionProvider : areaSessionProvider(area));
    return ref.watch(coreProvider).ownProfile(area: area);
  },
  retry: (_, _) => null,
);
final ownProfileProvider = profileProvider(null);

String roleLabel(Role role) => switch (role) {
  Role.creator => 'Gründer',
  Role.admin => 'Admin',
  Role.moderator => 'Moderator',
  Role.member => 'Mitglied',
};

/// Fragt nach und verlässt dann den Chat. Wahr, wenn er verlassen ist.
Future<bool> leaveRoom(
  BuildContext context,
  WidgetRef ref,
  RoomInfo room,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final core = ref.read(coreProvider);
  final confirmed = await showConfirmDialog(
    context,
    title: '„${room.name}“ verlassen?',
    text: room.isDirect
        ? 'Du bekommst hier keine Nachrichten mehr. Zurück kommst du nur mit '
              'einer neuen Einladung.'
        : 'Zurück kommst du nur mit einer neuen Einladung. Bist du der letzte '
              'Admin, kann danach niemand mehr die Gruppe verwalten.',
    action: 'Verlassen',
  );
  if (!confirmed) return false;
  try {
    await core.leaveRoom(room.id);
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
  router.go('/');
  return true;
}

/// Fragt nach, bevor jemand blockiert wird. Aufheben geht ohne Nachfrage.
Future<bool> toggleBlocked(
  BuildContext context,
  WidgetRef ref,
  String userId,
  String name, {
  required bool blocked,
  String? area,
}) async {
  final core = ref.read(coreProvider);
  if (!blocked) {
    final confirmed = await showConfirmDialog(
      context,
      title: '$name blockieren?',
      text:
          'Nachrichten, Anrufe und Einladungen von $name erscheinen dann '
          'nirgends mehr, auch nicht in Gruppen. $name erfährt davon nichts. '
          'Aufheben kannst du es '
          '${area == null ? 'unter „Mein Profil“' : 'in den Einstellungen des Bereichs'}.',
      action: 'Blockieren',
    );
    if (!confirmed) return false;
  }
  await core.setBlocked(userId, !blocked, area: area);
  return true;
}
