import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../auth/session_controller.dart';
import '../chat/chat_page.dart';
import '../chat/message_view.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../chat/files_dialog.dart';
import '../chat/format.dart';
import '../core/messenger_core.dart';
import '../people/people.dart';
import '../people/room_dialog.dart';
import '../settings/settings.dart';
import '../skin/widgets.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import 'api.dart';
import 'area_account_dialog.dart';
import 'area_accounts.dart';
import 'area_color.dart';
import 'area_settings.dart';
import 'areas.dart';
import 'card_times.dart';
import 'host.dart';

/// Ab dieser Breite stehen Postfach und Gespräch nebeneinander.
const _wideArea = 760.0;

/// Der Bereich eines Plugins: Kopf, seine Seiten und das Postfach, alles in
/// seiner Farbe.
class AreaPage extends ConsumerWidget {
  const AreaPage({
    super.key,
    required this.areaId,
    this.section,
    this.roomId,
    this.threadId,
    this.eventId,
  });

  final String areaId;
  final String? section;

  /// Das offene Gespräch.
  final String? roomId;
  final String? threadId;
  final String? eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugin = ref
        .watch(enabledPluginsProvider)
        .where((p) => p.id == areaId)
        .firstOrNull;
    if (plugin == null) {
      return Scaffold(
        body: EmptyHint(
          icon: Icons.toggle_off_outlined,
          text: 'Dieser Bereich ist ausgeschaltet',
          action: 'Bereiche',
          onAction: () => showAreasDialog(context),
        ),
      );
    }
    final account = ref.watch(areaSessionProvider(areaId));
    if (account.value == null) {
      return Scaffold(
        body: account.hasError
            ? EmptyHint(
                icon: Icons.person_off_outlined,
                text: 'Das Konto dieses Bereichs ist nicht angemeldet',
                detail: '${account.error}',
                action: 'Konto',
                onAction: () => showAreaAccount(context, plugin),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    ref.listen(unlistedBoardProvider, (_, address) {
      if (address == null) return;
      ref.read(unlistedBoardProvider.notifier).set(null);
      showDialog<void>(
        context: context,
        builder: (_) => _UnlistedDialog(address: address),
      );
    });
    final skin = ref.watch(activeSkinProvider);
    final room = roomId == null ? null : ref.watch(roomProvider(roomId!));
    // Tafeln zeigt das Plugin auf seinen Seiten, nur Gespräche gehen hier auf.
    final chatId = room?.area?.access == null ? roomId : null;
    return Theme(
      data: buildTheme(
        skin,
        areaColor(context, plugin.color),
        Theme.of(context).brightness,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= _wideArea;
          if (chatId != null && !wide) {
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) context.go(_inbox(plugin));
              },
              child: _chat(chatId, plugin, back: true),
            );
          }
          final open = chatId != null ? inboxSection : section;
          final chosen = plugin.sections.where((s) => s.id == open).firstOrNull;
          final inbox =
              open == inboxSection || chosen == null && plugin.sections.isEmpty;
          final shown = inbox ? null : chosen ?? plugin.sections.first;
          final theme = Theme.of(context);
          return Theme(
            // Meldungen schweben über dem Knopf der Seite, nicht auf ihm.
            data: theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
              ),
            ),
            child: Scaffold(
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _AreaHeader(plugin: plugin, section: shown?.id, wide: wide),
                    Expanded(
                      child: shown == null
                          ? _inboxView(context, plugin, chatId, wide)
                          : KeyedSubtree(
                              key: ValueKey((plugin.id, shown.id)),
                              child: Consumer(
                                builder: (context, ref, _) => shown.build(
                                  context,
                                  ref.watch(pluginHostProvider(plugin.id)),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _chat(String id, SimulPlugin plugin, {required bool back}) =>
      _AreaChat(
        key: ValueKey((id, threadId)),
        plugin: plugin,
        roomId: id,
        threadId: threadId,
        eventId: eventId,
        showBackButton: back,
      );

  Widget _inboxView(
    BuildContext context,
    SimulPlugin plugin,
    String? chatId,
    bool wide,
  ) {
    final list = _Inbox(plugin: plugin, selected: chatId);
    if (!wide) return list;
    final skin = context.skin;
    return Row(
      children: [
        SizedBox(width: skin.layout.listWidth, child: list),
        VerticalDivider(width: 1, color: skin.divider),
        Expanded(
          child: chatId == null
              ? const EmptyHint(
                  icon: Icons.mail_outline_rounded,
                  text: 'Wähle ein Gespräch',
                )
              : ScaffoldMessenger(child: _chat(chatId, plugin, back: false)),
        ),
      ],
    );
  }
}

String _inbox(SimulPlugin plugin) =>
    areaLocation(plugin.id, section: inboxSection);

class _AreaHeader extends ConsumerWidget {
  const _AreaHeader({
    required this.plugin,
    required this.section,
    required this.wide,
  });

  final SimulPlugin plugin;

  /// Die offene Seite. `null`: das Postfach.
  final String? section;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final unread = ref.watch(areaUnreadProvider(plugin.id));
    // Ohne Gespräche stehen dort nur Einladungen auf Tafeln.
    final hasInbox =
        section == null ||
        plugin.needs.contains(PluginNeed.chats) ||
        ref.watch(areaInboxProvider(plugin.id)).isNotEmpty;
    final foreground = skin.onHeader ?? skin.text;
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 12),
      child: Row(
        spacing: 4,
        children: [
          for (final s in plugin.sections)
            _Tab(
              key: Key('section-${s.id}'),
              icon: s.icon,
              label: s.label,
              selected: s.id == section,
              onTap: () => context.go(areaLocation(plugin.id, section: s.id)),
            ),
          if (hasInbox)
            _Tab(
              key: const Key('section-inbox'),
              icon: Icons.mail_outline_rounded,
              label: 'Postfach',
              count: unread,
              selected: section == null,
              onTap: () => context.go(_inbox(plugin)),
            ),
        ],
      ),
    );
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(plugin.icon, color: skin.accent, size: 24),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            plugin.name,
            key: const Key('area-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
      ],
    );
    final settings = IconButton(
      key: const Key('area-settings'),
      tooltip: 'Einstellungen für ${plugin.name}',
      color: skin.headerMuted,
      onPressed: () => showAreaSettings(context, plugin),
      icon: const Icon(Icons.tune_rounded),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin.header ?? skin.background,
        border: Border(bottom: BorderSide(color: skin.divider)),
      ),
      child: wide
          ? SizedBox(
              height: 60,
              child: Row(
                children: [
                  const SizedBox(width: 20),
                  title,
                  const SizedBox(width: 16),
                  Expanded(child: tabs),
                  settings,
                  const SizedBox(width: 8),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: title,
                        ),
                      ),
                      settings,
                    ],
                  ),
                ),
                Align(alignment: Alignment.centerLeft, child: tabs),
                const SizedBox(height: 8),
              ],
            ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final color = selected ? skin.onAccent : skin.headerMuted;
    final radius = BorderRadius.circular(skin.bevel ? 0 : 18);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? skin.accent : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  CountBadge(count: count, quiet: selected),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Anfragen, Einladungen und Gespräche eines Bereichs.
class _Inbox extends ConsumerWidget {
  const _Inbox({required this.plugin, required this.selected});

  final SimulPlugin plugin;
  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(areaInboxProvider(plugin.id));
    if (rooms.isEmpty) {
      return const EmptyHint(
        icon: Icons.mail_outline_rounded,
        text: 'Hier stehen deine Gespräche',
      );
    }
    final skin = context.skin;
    final tile = ref.watch(uiModulesProvider).chatTile(skin.layout.chatTile);
    return Material(
      color: skin.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        children: [
          for (final room in rooms)
            if (room.isInvite)
              _Request(
                key: Key('request-${room.id}'),
                plugin: plugin,
                room: room,
              )
            else
              tile.build(
                context,
                ChatTileData(
                  id: room.id,
                  name:
                      ref.watch(areaTitleProvider(room.id)).value ?? room.name,
                  picture: room.picture,
                  subtitle: previewLine(room),
                  state: switch (room.preview?.sendState) {
                    SendState.sending => TileState.sending,
                    SendState.failed => TileState.failed,
                    _ => TileState.none,
                  },
                  isDirect: true,
                  unread: room.unread.toInt(),
                  selected: room.id == selected,
                  hasCall: false,
                  when: switch (room.lastActivityMs) {
                    final ms? => shortWhen(ms),
                    null => null,
                  },
                  muted: room.notify == Notify.nothing,
                  markedUnread: room.markedUnread,
                  onTap: () =>
                      context.go('/room/${Uri.encodeComponent(room.id)}'),
                  onMenu: (position) =>
                      _showChatMenu(context, ref, plugin, room, position),
                ),
              ),
        ],
      ),
    );
  }
}

/// Jemand möchte schreiben oder lädt auf eine Tafel ein.
class _Request extends ConsumerStatefulWidget {
  const _Request({super.key, required this.plugin, required this.room});

  final SimulPlugin plugin;
  final RoomInfo room;

  @override
  ConsumerState<_Request> createState() => _RequestState();
}

class _RequestState extends ConsumerState<_Request> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(MessengerCore core) call) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call(ref.read(coreProvider));
    } on CoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _accept() async {
    final router = GoRouter.of(context);
    final room = widget.room;
    await _run((core) async {
      if (room.area!.access != null) {
        return core.joinBoard(widget.plugin.id, room.id);
      }
      await core.joinRoom(room.id);
      router.go('/room/${Uri.encodeComponent(room.id)}');
    });
  }

  Future<void> _block(String peer) async {
    final blocked = await toggleBlocked(
      context,
      ref,
      peer,
      widget.room.name,
      blocked: false,
      area: widget.plugin.id,
    );
    if (blocked) await _run((core) => core.leaveRoom(widget.room.id));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final room = widget.room;
    final board = room.area!.access != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              NameAvatar(
                name: room.name,
                picture: room.picture,
                size: 40,
                fallbackIcon: board ? widget.plugin.icon : Icons.person,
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
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      board
                          ? 'Lädt dich auf diese Tafel ein'
                          : room.area!.isGroup
                          ? 'Einladung in eine Gruppe'
                          : room.peer ?? 'Möchte mit dir schreiben',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: skin.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 4,
            children: [
              if (room.peer case final peer? when !board)
                TextButton(
                  key: Key('block-${room.id}'),
                  onPressed: _busy ? null : () => _block(peer),
                  child: const Text('Blockieren'),
                ),
              TextButton(
                key: Key('decline-${room.id}'),
                onPressed: _busy
                    ? null
                    : () => _run((core) => core.leaveRoom(room.id)),
                child: const Text('Ablehnen'),
              ),
              FilledButton(
                key: Key('accept-${room.id}'),
                onPressed: _busy ? null : _accept,
                child: Text(board ? 'Beitreten' : 'Annehmen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ein Gespräch in den Teilen, die das Plugin beisteuert.
class _AreaChat extends ConsumerWidget {
  const _AreaChat({
    super.key,
    required this.plugin,
    required this.roomId,
    required this.threadId,
    required this.eventId,
    required this.showBackButton,
  });

  final SimulPlugin plugin;
  final String roomId;
  final String? threadId;
  final String? eventId;
  final bool showBackButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(pluginHostProvider(plugin.id));
    final room = ref.watch(roomProvider(roomId));
    final chat = room == null ? null : chatOf(room);
    return ChatPage(
      roomId: roomId,
      threadId: threadId,
      eventId: eventId,
      showBackButton: showBackButton,
      area: AreaChatParts(
        home: _inbox(plugin),
        canCall: plugin.needs.contains(PluginNeed.calls),
        isGroup: chat?.isGroup ?? false,
        title: ref.watch(areaTitleProvider(roomId)).value,
        header: chat == null
            ? null
            : plugin.buildChatHeader(context, host, chat),
        buildCard: (context, message) => switch (cardOf(roomId, message)) {
          final card? => plugin.buildCard(
            context,
            host,
            withPlausibleTimes([card], DateTime.now()).single,
          ),
          null => null,
        },
        onMenu: (context, position) {
          if (room != null) {
            _showChatMenu(
              context,
              ref,
              plugin,
              room,
              position,
              onFiles: () async {
                final eventId = await showFilesDialog(context, roomId);
                if (eventId == null || !context.mounted) return;
                context.go(
                  '/room/${Uri.encodeComponent(roomId)}'
                  '?event=${Uri.encodeQueryComponent(eventId)}',
                );
              },
            );
          }
        },
        actions: [
          if (chat != null)
            for (final action in plugin.chatActions(host, chat))
              ActionChip(
                key: Key('chat-action-${action.id}'),
                avatar: Icon(action.icon, size: 18),
                label: Text(action.label),
                onPressed: () => _runAction(context, action),
              ),
        ],
        messageActions: (message) => [
          // Karten sind keine Texte, auch wenn sie für andere Clients einen
          // haben.
          if (chat != null && !chat.isRequest && message.card == null)
            for (final action in plugin.messageActions(
              host,
              chat,
              PluginMessage(
                text: message.body,
                at: DateTime.fromMillisecondsSinceEpoch(
                  message.timestampMs.toInt(),
                ),
                isOwn: message.isOwn,
              ),
            ))
              AreaMessageAction(
                id: action.id,
                label: action.label,
                icon: action.icon,
                run: (context) => _runAction(context, action),
              ),
        ],
      ),
    );
  }
}

Future<void> _runAction(BuildContext context, PluginChatAction action) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action.run(context);
  } on PluginException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

Future<void> _showChatMenu(
  BuildContext context,
  WidgetRef ref,
  SimulPlugin plugin,
  RoomInfo room,
  Offset position, {
  Future<void> Function()? onFiles,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final core = ref.read(coreProvider);
  final muted = room.notify == Notify.nothing;
  final group = room.area?.isGroup ?? false;
  final name = ref.read(areaTitleProvider(room.id)).value ?? room.name;

  Future<void> leave() async {
    final confirmed = await showConfirmDialog(
      context,
      title: group ? '$name verlassen?' : 'Gespräch mit $name beenden?',
      text: group
          ? 'Die anderen sehen, dass du gegangen bist. Zurück kommst du nur mit '
                'einer neuen Einladung.'
          : 'Es verschwindet aus deinem Postfach. $name sieht, dass du '
                'gegangen bist, und behält, was ihr geschrieben habt.',
      action: group ? 'Verlassen' : 'Beenden',
    );
    if (!confirmed) return;
    await core.leaveRoom(room.id);
    router.go(_inbox(plugin));
  }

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
      if (group)
        item(
          'area-members',
          Icons.group_outlined,
          'Mitglieder',
          () => showRoomDialog(context, room.id),
        ),
      if (onFiles != null)
        item(
          'area-files',
          Icons.folder_outlined,
          'Dateien und Bilder',
          onFiles,
        ),
      if (!room.markedUnread)
        item(
          'area-mark-unread',
          Icons.mark_chat_unread_outlined,
          'Als ungelesen markieren',
          () => core.markUnread(room.id),
        ),
      item(
        'area-mute',
        muted ? Icons.notifications_outlined : Icons.notifications_off_outlined,
        muted ? 'Wieder melden' : 'Stummschalten',
        () => core.setNotify(room.id, muted ? Notify.all : Notify.nothing),
      ),
      const PopupMenuDivider(height: 8),
      if (room.peer case final peer?)
        item('area-block', Icons.block, 'Blockieren', () async {
          final blocked = await toggleBlocked(
            context,
            ref,
            peer,
            room.name,
            blocked: false,
            area: plugin.id,
          );
          if (blocked) router.go(_inbox(plugin));
        }),
      item(
        'area-leave',
        Icons.logout,
        group ? 'Gruppe verlassen' : 'Gespräch beenden',
        leave,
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

class _UnlistedDialog extends StatelessWidget {
  const _UnlistedDialog({required this.address});

  final String address;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Dein Server führt die Tafel nicht auf'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Die Suche findet sie deshalb nicht. Mit dieser Adresse kommt man '
          'trotzdem hinein, sie passt ins Suchfeld:',
        ),
        const SizedBox(height: 12),
        SelectableText(
          address,
          key: const Key('board-address'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('OK'),
      ),
    ],
  );
}
