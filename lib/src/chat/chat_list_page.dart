import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/logout.dart';
import '../auth/recovery_setup.dart';
import '../auth/session_controller.dart';
import '../community/community_dialogs.dart';
import '../community/community_providers.dart';
import '../connection/connection.dart';
import '../core/messenger_core.dart';
import '../devices/clipboard.dart';
import '../people/group_dialog.dart';
import '../people/own_profile_dialog.dart';
import '../background/app_window.dart';
import '../plugin/area_settings.dart';
import '../plugin/registry.dart';
import '../plugin/areas.dart';
import '../settings/settings.dart';
import '../settings/settings_dialog.dart';
import '../meeting/agenda_dialog.dart';
import '../status/status.dart';
import '../status/status_dialog.dart';
import '../dock/dock.dart';
import '../dock/dock_window.dart';
import '../door/door_line.dart';
import '../door/door_sheet.dart';
import '../emergency/emergency_line.dart';
import '../emergency/emergency_page.dart';
import '../emoji/emoji_text.dart';
import '../letter/letters_page.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../sound/sound_dialog.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import 'chat_providers.dart';
import 'dialogs.dart';
import 'format.dart';
import 'room_menu.dart';

/// Die Chatliste: Einladungen oben, darunter die Chats, neueste zuerst.
class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({
    super.key,
    required this.onOpenRoom,
    required this.onOpenMessage,
    required this.onOpenForums,
    this.selectedRoomId,
  });

  final void Function(String roomId) onOpenRoom;
  final void Function(String roomId, String eventId) onOpenMessage;
  final VoidCallback onOpenForums;
  final String? selectedRoomId;

  @override
  ConsumerState<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends ConsumerState<ChatListPage> {
  String _filter = '';

  Future<void> _newChat() async {
    final roomId = await showNewChatDialog(context, ref);
    if (roomId != null) widget.onOpenRoom(roomId);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final theme = Theme.of(context);
    final rooms = ref.watch(roomsProvider);
    final channels = ref.watch(communityRoomsProvider);
    final session = ref.watch(sessionProvider).value;
    final ownStatus = session == null
        ? null
        : ref.watch(statusProvider(session.userId)).value;
    final recovery = ref.watch(recoveryStatusProvider).value;
    final trouble = ref.watch(connectionTroubleProvider);
    final secretsProtected = ref.watch(secretsProtectedProvider);
    final onOpenRoom = widget.onOpenRoom;
    final tile = ref.watch(uiModulesProvider).chatTile(skin.layout.chatTile);

    return Scaffold(
      backgroundColor: skin.surface,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chats',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: skin.onHeader ?? skin.text,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('forums-button'),
                    tooltip: 'Foren',
                    onPressed: widget.onOpenForums,
                    icon: const Icon(Icons.forum_outlined),
                  ),
                  IconButton(
                    key: const Key('new-chat'),
                    tooltip: 'Neuer Chat',
                    onPressed: _newChat,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  PopupMenuButton<String>(
                    key: const Key('main-menu'),
                    tooltip: 'Menü',
                    onSelected: (value) async {
                      switch (value) {
                        case 'settings':
                          showSettingsDialog(context);
                        case 'status':
                          showStatusDialog(context);
                        case 'agenda':
                          showAgendaDialog(
                            context,
                            onOpen: widget.onOpenMessage,
                          );
                        case 'door':
                          showDoorSheet(context);
                        case 'letters':
                          showLetters(context, onOpen: widget.onOpenMessage);
                        case 'emergency':
                          showEmergencyPage(context);
                        case 'mixer':
                          toggleSoundDialog(context);
                        case 'clipboard':
                          sendClipboard(context, ref);
                        case 'group':
                          final roomId = await showGroupDialog(context);
                          if (roomId != null) onOpenRoom(roomId);
                        case 'profile':
                          showOwnProfileDialog(context);
                        case 'community':
                          createCommunity(context, ref);
                        case 'areas':
                          showAreasDialog(context);
                        case 'secure':
                          showRecoverySetup(context);
                        case 'recover':
                          showRecoveryDialog(context, ref);
                        case 'dock':
                          final dock = ref.read(settingsProvider).dock;
                          ref
                              .read(dockProvider)
                              .change(dock.copyWith(enabled: !dock.enabled));
                        case 'quit':
                          ref.read(appWindowProvider).quit();
                        case 'logout':
                          confirmLogout(context, ref);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        key: const Key('profile-button'),
                        value: 'profile',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Mein Profil'),
                            Text(
                              session?.userId ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: skin.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        key: const Key('status-button'),
                        value: 'status',
                        child: Row(
                          children: [
                            const Icon(Icons.mood_outlined, size: 20),
                            const SizedBox(width: 12),
                            Flexible(
                              child: EmojiText(
                                ownStatus == null
                                    ? 'Status setzen'
                                    : statusLine(ownStatus),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(height: 8),
                      const PopupMenuItem(
                        key: Key('new-group'),
                        value: 'group',
                        child: MenuLine(
                          Icons.group_add_outlined,
                          'Neue Gruppe',
                        ),
                      ),
                      const PopupMenuItem(
                        key: Key('new-community'),
                        value: 'community',
                        child: MenuLine(
                          Icons.workspaces_outlined,
                          'Neue Community',
                        ),
                      ),
                      const PopupMenuDivider(height: 8),
                      const PopupMenuItem(
                        key: Key('agenda-button'),
                        value: 'agenda',
                        child: MenuLine(Icons.event_outlined, 'Termine'),
                      ),
                      // Sonst steht sie auf der Startseite.
                      if (ref.read(enabledPluginsProvider).isEmpty &&
                          !ref.read(settingsProvider).opensOnStart)
                        const PopupMenuItem(
                          key: Key('door-button'),
                          value: 'door',
                          child: MenuLine(
                            Icons.meeting_room_outlined,
                            'Tür öffnen',
                          ),
                        ),
                      const PopupMenuItem(
                        key: Key('letters-button'),
                        value: 'letters',
                        child: MenuLine(
                          Icons.mail_outline,
                          'Briefe und Zeitkapseln',
                        ),
                      ),
                      const PopupMenuItem(
                        key: Key('emergency-button'),
                        value: 'emergency',
                        child: MenuLine(Icons.sensors, 'Notfall'),
                      ),
                      if (ref.read(settingsProvider).soundMixer)
                        const PopupMenuItem(
                          key: Key('mixer-button'),
                          value: 'mixer',
                          child: MenuLine(Icons.tune, 'Ton-Mischer'),
                        ),
                      if (ref.read(settingsProvider).shareClipboard)
                        const PopupMenuItem(
                          key: Key('send-clipboard'),
                          value: 'clipboard',
                          child: MenuLine(
                            Icons.content_paste_go,
                            'Zwischenablage senden',
                          ),
                        ),
                      if (ref.read(showAreasProvider))
                        const PopupMenuItem(
                          key: Key('areas-button'),
                          value: 'areas',
                          child: MenuLine(Icons.apps, 'Bereiche'),
                        ),
                      const PopupMenuDivider(height: 8),
                      if (ref.read(dockAbilitiesProvider).value?.dock ?? false)
                        PopupMenuItem(
                          key: const Key('dock-button'),
                          value: 'dock',
                          child: MenuLine(
                            Icons.dock_outlined,
                            ref.read(settingsProvider).dock.enabled
                                ? 'Vom Bildschirmrand lösen'
                                : 'An den Bildschirmrand heften',
                          ),
                        ),
                      const PopupMenuItem(
                        key: Key('settings-button'),
                        value: 'settings',
                        child: MenuLine(
                          Icons.settings_outlined,
                          'Einstellungen',
                        ),
                      ),
                      if (recovery != RecoveryStatus.complete)
                        PopupMenuItem(
                          key: const Key('recovery-button'),
                          value: recovery == RecoveryStatus.notSetUp
                              ? 'secure'
                              : 'recover',
                          child: MenuLine(
                            Icons.key_outlined,
                            recovery == RecoveryStatus.notSetUp
                                ? 'Sicherheitsschlüssel einrichten'
                                : 'Sicherheitsschlüssel eingeben',
                          ),
                        ),
                      if (ref.read(appWindowProvider) case AppWindow(
                        supported: true,
                        onPhone: false,
                      ))
                        const PopupMenuItem(
                          key: Key('quit-button'),
                          value: 'quit',
                          child: MenuLine(
                            Icons.power_settings_new,
                            'Simul beenden',
                          ),
                        ),
                      const PopupMenuItem(
                        key: Key('logout-button'),
                        value: 'logout',
                        child: MenuLine(Icons.logout, 'Abmelden'),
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
            if (trouble == Connection.signedOut)
              _Banner(
                key: const Key('signed-out-banner'),
                icon: Icons.logout,
                text:
                    'Der Server nimmt die Anmeldung dieses Geräts nicht mehr '
                    'an, zum Beispiel weil es woanders abgemeldet wurde.',
                action: 'Neu anmelden',
                onAction: () => confirmLogout(context, ref),
              )
            else if (trouble == Connection.offline)
              const _Banner(
                key: Key('offline-banner'),
                icon: Icons.cloud_off_outlined,
                text: 'Keine Verbindung zum Server',
                quiet: true,
              ),
            if (recovery == RecoveryStatus.notSetUp &&
                !ref.watch(recoveryLaterProvider))
              _Banner(
                key: const Key('recovery-setup-banner'),
                icon: Icons.key_outlined,
                text:
                    'Richte einen Sicherheitsschlüssel ein. Ohne ihn sind '
                    'ältere Nachrichten verloren, wenn dir dieses Gerät '
                    'abhandenkommt.',
                action: 'Einrichten',
                onAction: () => showRecoverySetup(context),
                onLater: ref.read(recoveryLaterProvider.notifier).set,
              ),
            if (recovery == RecoveryStatus.needsKey)
              _Banner(
                key: const Key('recovery-banner'),
                icon: Icons.key_outlined,
                text:
                    'Dieses Gerät kann ältere verschlüsselte Nachrichten noch '
                    'nicht lesen.',
                action: 'Sicherheitsschlüssel eingeben',
                onAction: () => showRecoveryDialog(context, ref),
              ),
            const EmergencyBanner(),
            const DoorLines(padding: EdgeInsets.fromLTRB(8, 0, 8, 8)),
            Expanded(
              child: rooms.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('$error')),
                data: (all) {
                  // Kanäle stehen in ihrer Community, nur die Suche findet
                  // sie auch hier.
                  final chats = all.where((r) => !channels.contains(r.id));
                  if (chats.isEmpty && _filter.isEmpty) {
                    return EmptyHint(
                      icon: Icons.forum_outlined,
                      text: 'Noch keine Chats',
                      detail:
                          'Andere finden dich unter ${session?.userId ?? ''}. '
                          'Oder du schreibst jemandem zuerst.',
                      action: 'Neuer Chat',
                      onAction: _newChat,
                    );
                  }
                  final rooms = _filter.isEmpty
                      ? chats.toList()
                      : all
                            .where(
                              (r) => r.name.toLowerCase().contains(_filter),
                            )
                            .toList();
                  // Ab zwei Zeichen auch in Nachrichten suchen.
                  final search = _filter.length < 2
                      ? null
                      : ref.watch(messageSearchProvider(_filter));
                  final hits = search?.value ?? const [];
                  if (rooms.isEmpty && hits.isEmpty) {
                    return search?.isLoading ?? false
                        ? const Center(child: CircularProgressIndicator())
                        : const EmptyHint(
                            icon: Icons.search_off,
                            text: 'Nichts gefunden',
                          );
                  }
                  final names = {for (final r in all) r.id: r.name};
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    itemCount:
                        rooms.length + (hits.isEmpty ? 0 : hits.length + 1),
                    itemBuilder: (context, index) {
                      if (index == rooms.length) return const _HitsHeader();
                      if (index > rooms.length) {
                        final hit = hits[index - rooms.length - 1];
                        return _HitTile(
                          hit: hit,
                          roomName: names[hit.roomId] ?? '',
                          onTap: () =>
                              widget.onOpenMessage(hit.roomId, hit.eventId),
                        );
                      }
                      final room = rooms[index];
                      return room.isInvite
                          ? _InviteTile(room: room, onJoined: onOpenRoom)
                          : Consumer(
                              builder: (context, ref, _) {
                                final status = switch (room.peer) {
                                  final peer? =>
                                    ref.watch(statusProvider(peer)).value,
                                  null => null,
                                };
                                return tile.build(
                                  context,
                                  ChatTileData(
                                    id: room.id,
                                    name: room.name,
                                    picture: room.picture,
                                    subtitle: previewLine(room),
                                    state: switch (room.preview?.sendState) {
                                      SendState.sending => TileState.sending,
                                      SendState.failed => TileState.failed,
                                      _ => TileState.none,
                                    },
                                    isDirect: room.isDirect,
                                    unread: room.unread.toInt(),
                                    selected: room.id == widget.selectedRoomId,
                                    hasCall: room.hasCall,
                                    when: switch (room.lastActivityMs) {
                                      final ms? => shortWhen(ms),
                                      null => null,
                                    },
                                    onTap: () => onOpenRoom(room.id),
                                    muted: room.notify == Notify.nothing,
                                    favourite: room.favourite,
                                    markedUnread: room.markedUnread,
                                    status: switch (status) {
                                      final s? => (
                                        emoji: s.emoji,
                                        text: s.text,
                                      ),
                                      null => null,
                                    },
                                    onMenu: (position) => showRoomMenu(
                                      context,
                                      ref,
                                      room,
                                      position,
                                    ),
                                  ),
                                );
                              },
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

class _HitsHeader extends StatelessWidget {
  const _HitsHeader();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nachrichten',
            style: TextStyle(color: skin.text, fontWeight: FontWeight.w600),
          ),
          Text(
            'Gesucht wird in dem, was dieses Gerät geladen hat.',
            style: TextStyle(color: skin.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Eine gefundene Nachricht: Chat und Zeit, darunter der Text.
class _HitTile extends StatelessWidget {
  const _HitTile({
    required this.hit,
    required this.roomName,
    required this.onTap,
  });

  final SearchHitInfo hit;
  final String roomName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final sender = hit.isOwn ? 'Du' : hit.senderName ?? hit.sender;
    return InkWell(
      key: Key('hit-${hit.eventId}'),
      borderRadius: BorderRadius.circular(skin.cardRadius),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8 * skin.gap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: EmojiText(
                    roomName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  shortWhen(hit.timestampMs),
                  style: TextStyle(color: skin.textMuted, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 2),
            EmojiText(
              '$sender: ${hit.body.replaceAll(RegExp(r'\s+'), ' ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ],
        ),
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
    this.onLater,
    this.quiet = false,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  /// Schiebt den Hinweis weg.
  final VoidCallback? onLater;

  /// Zum Wissen, nicht zum Handeln.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: quiet ? skin.surfaceRaised : skin.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              color: quiet ? skin.textMuted : skin.accent,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: TextStyle(color: skin.text, fontSize: 13)),
                if (action != null)
                  Wrap(
                    spacing: 16,
                    children: [
                      for (final (label, onPressed) in [
                        (action!, onAction),
                        if (onLater != null) ('Später', onLater),
                      ])
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 40),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: onPressed,
                          child: Text(label),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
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
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
              NameAvatar(
                name: widget.room.name,
                picture: widget.room.picture,
                size: 36,
              ),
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

/// Kopf der Chatliste, auf Wunsch des Skins in eigener Farbe.
class _Header extends StatelessWidget {
  const _Header({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final header = skin.header;
    final top = header == null ? 16 * skin.gap : 4.0;
    final bottom = header == null ? 8 * skin.gap : 4.0;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(20, top, 8, bottom),
      child: child,
    );
    if (header == null) return content;
    return Container(
      color: header,
      margin: EdgeInsets.only(bottom: 10 * skin.gap),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: skin.onHeader),
        ),
        child: IconTheme.merge(
          data: IconThemeData(color: skin.onHeader),
          child: content,
        ),
      ),
    );
  }
}
