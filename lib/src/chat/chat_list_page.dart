import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../settings/settings_dialog.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'chat_providers.dart';
import 'dialogs.dart';
import 'format.dart';

/// Die Chatliste: Einladungen oben, darunter die Chats, neueste zuerst.
class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({
    super.key,
    required this.onOpenRoom,
    this.selectedRoomId,
  });

  final void Function(String roomId) onOpenRoom;
  final String? selectedRoomId;

  @override
  ConsumerState<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends ConsumerState<ChatListPage> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final theme = Theme.of(context);
    final rooms = ref.watch(roomsProvider);
    final session = ref.watch(sessionProvider).value;
    final needsKey =
        ref.watch(recoveryStatusProvider).value == RecoveryStatus.needsKey;
    final secretsProtected = ref.watch(secretsProtectedProvider);
    final onOpenRoom = widget.onOpenRoom;

    return Scaffold(
      backgroundColor: skin.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 16 * skin.gap, 8, 8 * skin.gap),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chats',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: skin.text,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('new-chat'),
                    tooltip: 'Neuer Chat',
                    onPressed: () async {
                      final roomId = await showNewChatDialog(context, ref);
                      if (roomId != null) onOpenRoom(roomId);
                    },
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  PopupMenuButton<String>(
                    key: const Key('main-menu'),
                    tooltip: 'Menü',
                    onSelected: (value) {
                      switch (value) {
                        case 'settings':
                          showSettingsDialog(context);
                        case 'recover':
                          showRecoveryDialog(context, ref);
                        case 'logout':
                          ref.read(sessionProvider.notifier).logout();
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        enabled: false,
                        child: Text(session?.userId ?? ''),
                      ),
                      const PopupMenuItem(
                        key: Key('settings-button'),
                        value: 'settings',
                        child: Text('Einstellungen'),
                      ),
                      const PopupMenuItem(
                        value: 'recover',
                        child: Text('Sicherheitsschlüssel eingeben'),
                      ),
                      const PopupMenuItem(
                        key: Key('logout-button'),
                        value: 'logout',
                        child: Text('Abmelden'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 8 * skin.gap),
              child: TextField(
                key: const Key('room-search'),
                onChanged: (value) =>
                    setState(() => _filter = value.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Suchen',
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 20),
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            if (!secretsProtected)
              const _Banner(
                key: Key('keyring-banner'),
                icon: Icons.warning_amber_outlined,
                text:
                    'Kein Schlüsselbund gefunden. Die Anmeldung liegt in einer '
                    'Datei, die nur dein Benutzer lesen darf.',
              ),
            if (needsKey)
              _Banner(
                key: const Key('recovery-banner'),
                icon: Icons.key_outlined,
                text:
                    'Dieses Gerät kann ältere verschlüsselte Nachrichten noch '
                    'nicht lesen.',
                action: 'Sicherheitsschlüssel eingeben',
                onAction: () => showRecoveryDialog(context, ref),
              ),
            Expanded(
              child: rooms.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('$error')),
                data: (all) {
                  if (all.isEmpty) {
                    return const _Empty(
                      icon: Icons.forum_outlined,
                      text: 'Noch keine Chats',
                    );
                  }
                  final rooms = _filter.isEmpty
                      ? all
                      : all
                            .where(
                              (r) => r.name.toLowerCase().contains(_filter),
                            )
                            .toList();
                  if (rooms.isEmpty) {
                    return const _Empty(
                      icon: Icons.search_off,
                      text: 'Nichts gefunden',
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    itemCount: rooms.length,
                    itemBuilder: (context, index) {
                      final room = rooms[index];
                      return room.isInvite
                          ? _InviteTile(room: room, onJoined: onOpenRoom)
                          : _RoomTile(
                              room: room,
                              selected: room.id == widget.selectedRoomId,
                              onTap: () => onOpenRoom(room.id),
                            );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: skin.textMuted),
          const SizedBox(height: 12),
          Text(text, style: TextStyle(color: skin.textMuted)),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: skin.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, color: skin.accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: TextStyle(color: skin.text, fontSize: 13)),
                if (action != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onAction,
                    child: Text(action!),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.room,
    required this.selected,
    required this.onTap,
  });

  final RoomInfo room;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final unread = room.unread.toInt();
    final radius = BorderRadius.circular(skin.cardRadius);
    final activity = room.lastActivityMs;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected
            ? skin.accent.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: Key('room-${room.id}'),
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10 * skin.gap,
            ),
            child: Row(
              children: [
                NameAvatar(
                  name: room.name,
                  fallbackIcon: room.isDirect ? Icons.person : Icons.group,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.text,
                          fontSize: 15,
                          fontWeight: unread > 0
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        room.isDirect ? 'Direktchat' : 'Gruppe',
                        style: TextStyle(color: skin.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (room.hasCall)
                      Icon(
                        Icons.phone_in_talk,
                        key: Key('room-call-${room.id}'),
                        size: 16,
                        color: skin.accent,
                      ),
                    if (activity != null)
                      Text(
                        shortWhen(activity),
                        style: TextStyle(
                          color: unread > 0 ? skin.accent : skin.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    if (unread > 0) ...[
                      const SizedBox(height: 4),
                      Container(
                        constraints: const BoxConstraints(minWidth: 20),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: skin.accent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: skin.onAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteTile extends ConsumerStatefulWidget {
  const _InviteTile({required this.room, required this.onJoined});

  final RoomInfo room;
  final void Function(String roomId) onJoined;

  @override
  ConsumerState<_InviteTile> createState() => _InviteTileState();
}

class _InviteTileState extends ConsumerState<_InviteTile> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(String) action, bool open) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(widget.room.id);
      if (open) widget.onJoined(widget.room.id);
    } on CoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final core = ref.read(coreProvider);
    return Container(
      key: Key('invite-${widget.room.id}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NameAvatar(name: widget.room.name, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.room.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Einladung',
                      style: TextStyle(color: skin.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _busy ? null : () => _run(core.leaveRoom, false),
                child: const Text('Ablehnen'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: Key('accept-${widget.room.id}'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                onPressed: _busy ? null : () => _run(core.joinRoom, true),
                child: const Text('Annehmen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
