import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../people/people.dart';
import '../people/room_dialog.dart';
import '../skin/widgets.dart';

/// Die eigenen Einstellungen eines Chats: Favorit, ungelesen, Meldungen. Sie
/// gelten auf allen eigenen Geräten.
///
/// Kanäle stehen in ihrer Community und nicht in der Chatliste. Mit [channel]
/// fehlt deshalb der Favorit.
Future<void> showRoomMenu(
  BuildContext context,
  WidgetRef ref,
  RoomInfo room,
  Offset position, {
  bool channel = false,
  Future<void> Function()? onFiles,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final core = ref.read(coreProvider);
  PopupMenuItem<Future<void> Function()> item(
    String key,
    IconData icon,
    String label,
    Future<void> Function() action,
  ) =>
      PopupMenuItem(key: Key(key), value: action, child: MenuLine(icon, label));

  final action = await showMenu<Future<void> Function()>(
    context: context,
    constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
    position: menuPosition(context, position),
    items: [
      item(
        'room-info',
        room.isDirect ? Icons.info_outline : Icons.group_outlined,
        room.isDirect ? 'Info' : 'Mitglieder und Info',
        () => showRoomDialog(context, room.id),
      ),
      if (!channel)
        item(
          'room-favourite',
          room.favourite ? Icons.star_rounded : Icons.star_outline_rounded,
          room.favourite ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
          () => core.setFavourite(room.id, !room.favourite),
        ),
      if (!room.markedUnread)
        item(
          'room-mark-unread',
          Icons.mark_chat_unread_outlined,
          'Als ungelesen markieren',
          () => core.markUnread(room.id),
        ),
      if (onFiles != null)
        item(
          'room-files',
          Icons.folder_outlined,
          'Dateien und Bilder',
          onFiles,
        ),
      const PopupMenuDivider(height: 8),
      for (final (value, label) in [
        (Notify.all, 'Alles melden'),
        if (!room.isDirect) (Notify.mentions, 'Nur Erwähnungen melden'),
        (Notify.nothing, 'Stummschalten'),
      ])
        item(
          'notify-${value.name}',
          room.notify == value
              ? Icons.radio_button_checked
              : Icons.radio_button_off,
          label,
          () => core.setNotify(room.id, value),
        ),
      const PopupMenuDivider(height: 8),
      item(
        'room-menu-leave',
        Icons.logout,
        'Verlassen',
        () => leaveRoom(context, ref, room),
      ),
    ],
  );
  if (action == null) return;
  try {
    await action();
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
