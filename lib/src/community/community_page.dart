import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/format.dart';
import '../chat/room_menu.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import '../voicechannel/voice_people.dart';
import 'community_dialogs.dart';
import 'community_providers.dart';

/// Eine Community: ihre Kanäle nach Kategorien, oder die Einladung dazu.
/// Steht dort, wo sonst die Chatliste steht.
class CommunityPage extends ConsumerStatefulWidget {
  const CommunityPage({
    super.key,
    required this.community,
    required this.onOpenRoom,
    this.selectedRoomId,
  });

  final CommunityInfo community;
  final void Function(String roomId) onOpenRoom;
  final String? selectedRoomId;

  @override
  ConsumerState<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends ConsumerState<CommunityPage> {
  /// Zugeklappte Kategorien.
  final _closed = <String>{};

  /// Kanäle, denen das Konto gerade beitritt.
  final _joining = <String>{};

  Future<void> _join(ChannelInfo channel) async {
    if (!_joining.add(channel.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(coreProvider).joinChannel(widget.community.id, channel.id);
      if (!mounted) return;
      if (channel.isVoice) {
        await _enter(channel);
      } else {
        widget.onOpenRoom(channel.id);
      }
    } on CoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _joining.remove(channel.id));
    }
  }

  Future<void> _addChannel(ChannelGroupInfo? group) async {
    final id = await createChannel(
      context,
      ref,
      widget.community,
      groupId: group?.id,
      groupName: group?.name,
    );
    if (id != null && mounted) widget.onOpenRoom(id);
  }

  Future<void> _addVoice(ChannelGroupInfo? group) => createVoiceChannel(
    context,
    ref,
    widget.community,
    groupId: group?.id,
    groupName: group?.name,
  );

  /// Öffnet einen Sprachkanal und setzt sich gleich hinein.
  Future<void> _enter(ChannelInfo channel) async {
    final messenger = ScaffoldMessenger.of(context);
    final calls = ref.read(callProvider.notifier);
    widget.onOpenRoom(channel.id);
    try {
      await calls.start(channel.id, voice: true);
    } on CallException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _addForum(ChannelGroupInfo? group) async {
    final id = await createForum(
      context,
      widget.community,
      groupId: group?.id,
      groupName: group?.name,
    );
    if (id != null && mounted) widget.onOpenRoom(id);
  }

  ChannelTileData _tile(ChannelInfo channel, RoomInfo? room) => ChannelTileData(
    id: channel.id,
    name: channel.name,
    subtitle: !channel.isJoined
        ? _members(channel.memberCount)
        : room?.preview != null
        ? previewLine(room!)
        : channel.topic ?? _members(channel.memberCount),
    joined: channel.isJoined,
    busy: _joining.contains(channel.id),
    unread: room?.unread.toInt() ?? 0,
    selected: channel.id == widget.selectedRoomId,
    hasCall: room?.hasCall ?? false,
    onTap: channel.isJoined
        ? channel.isVoice
              ? () => _enter(channel)
              : () => widget.onOpenRoom(channel.id)
        : () => _join(channel),
    muted: room?.notify == Notify.nothing,
    isForum: channel.isForum,
    isVoice: channel.isVoice,
    onMenu: room == null
        ? null
        : (position) =>
              showRoomMenu(context, ref, room, position, channel: true),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final community = widget.community;
    return Scaffold(
      backgroundColor: skin.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              community: community,
              onAddChannel: () => _addChannel(null),
              onAddForum: () => _addForum(null),
              onAddVoice: () => _addVoice(null),
            ),
            Expanded(
              child: community.isInvite
                  ? _Invite(community: community)
                  : _channels(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channels(BuildContext context) {
    final skin = context.skin;
    final groups = ref.watch(channelsProvider(widget.community.id));
    final rooms = {
      for (final r in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
        r.id: r,
    };
    final tile = ref.watch(uiModulesProvider).channel(skin.layout.channel);
    return groups.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('$error')),
      data: (groups) {
        if (groups.every((g) => g.name == null && g.channels.isEmpty)) {
          return EmptyHint(
            icon: Icons.tag,
            text: 'Noch keine Kanäle',
            action: widget.community.canManage ? 'Kanal anlegen' : null,
            onAction: () => _addChannel(null),
          );
        }
        final rows = <Widget>[];
        for (final group in groups) {
          final closed = _closed.contains(group.id);
          if (group.name case final name?) {
            rows.add(
              _CategoryHeader(
                id: group.id,
                name: name,
                closed: closed,
                onToggle: () => setState(
                  () =>
                      closed ? _closed.remove(group.id) : _closed.add(group.id),
                ),
                onAdd: group.canManage ? () => _addChannel(group) : null,
                onAddForum: group.canManage ? () => _addForum(group) : null,
                onAddVoice: group.canManage ? () => _addVoice(group) : null,
              ),
            );
          }
          for (final channel in group.channels) {
            final data = _tile(channel, rooms[channel.id]);
            // Zugeklappt bleibt sichtbar, was Aufmerksamkeit braucht.
            if (closed &&
                data.unread == 0 &&
                !data.selected &&
                !data.hasCall &&
                channel.callers.isEmpty) {
              continue;
            }
            rows.add(tile.build(context, data));
            if (channel.isVoice) {
              rows.add(
                VoicePeople(
                  key: ValueKey('voice-people-${channel.id}'),
                  roomId: channel.id,
                  callers: channel.callers,
                ),
              );
            }
          }
        }
        return ListView(
          key: const Key('channel-list'),
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          children: rows,
        );
      },
    );
  }
}

String _members(BigInt count) =>
    count == BigInt.one ? '1 Mitglied' : '$count Mitglieder';

class _Header extends ConsumerWidget {
  const _Header({
    required this.community,
    required this.onAddChannel,
    required this.onAddForum,
    required this.onAddVoice,
  });

  final CommunityInfo community;
  final VoidCallback onAddChannel;
  final VoidCallback onAddForum;
  final VoidCallback onAddVoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16 * skin.gap, 8, 10 * skin.gap),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  community.name,
                  key: const Key('community-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: skin.text,
                  ),
                ),
                Text(
                  community.isInvite
                      ? 'Einladung'
                      : community.topic ?? _members(community.memberCount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          if (!community.isInvite)
            PopupMenuButton<VoidCallback>(
              key: const Key('community-menu'),
              tooltip: 'Community verwalten',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (community.canInvite)
                  PopupMenuItem(
                    key: const Key('community-invite'),
                    value: () => inviteToCommunity(context, ref, community),
                    child: const Text('Leute einladen'),
                  ),
                if (community.canManage) ...[
                  PopupMenuItem(
                    key: const Key('channel-add'),
                    value: onAddChannel,
                    child: const Text('Kanal anlegen'),
                  ),
                  PopupMenuItem(
                    key: const Key('voice-add'),
                    value: onAddVoice,
                    child: const Text('Sprachkanal anlegen'),
                  ),
                  PopupMenuItem(
                    key: const Key('forum-add'),
                    value: onAddForum,
                    child: const Text('Forum anlegen'),
                  ),
                  PopupMenuItem(
                    key: const Key('category-add'),
                    value: () => createCategory(context, ref, community),
                    child: const Text('Kategorie anlegen'),
                  ),
                ],
                PopupMenuItem(
                  key: const Key('community-leave'),
                  value: () => leaveCommunity(context, ref, community),
                  child: const Text('Community verlassen'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({
    required this.id,
    required this.name,
    required this.closed,
    required this.onToggle,
    required this.onAdd,
    required this.onAddForum,
    required this.onAddVoice,
  });

  final String id;
  final String name;
  final bool closed;
  final VoidCallback onToggle;
  final VoidCallback? onAdd;
  final VoidCallback? onAddForum;
  final VoidCallback? onAddVoice;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: EdgeInsets.only(top: 12 * skin.gap),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: !closed,
              child: InkWell(
                key: Key('category-$id'),
                borderRadius: BorderRadius.circular(skin.controlRadius),
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      AnimatedRotation(
                        turns: closed ? -0.25 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Icon(
                          Icons.expand_more,
                          size: 18,
                          color: skin.textMuted,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: skin.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onAddVoice != null)
            IconButton(
              key: Key('voice-add-$id'),
              tooltip: 'Sprachkanal in „$name“ anlegen',
              visualDensity: VisualDensity.compact,
              onPressed: onAddVoice,
              icon: Icon(
                Icons.volume_up_outlined,
                size: 16,
                color: skin.textMuted,
              ),
            ),
          if (onAddForum != null)
            IconButton(
              key: Key('forum-add-$id'),
              tooltip: 'Forum in „$name“ anlegen',
              visualDensity: VisualDensity.compact,
              onPressed: onAddForum,
              icon: Icon(Icons.forum_outlined, size: 16, color: skin.textMuted),
            ),
          if (onAdd != null)
            IconButton(
              key: Key('channel-add-$id'),
              tooltip: 'Kanal in „$name“ anlegen',
              visualDensity: VisualDensity.compact,
              onPressed: onAdd,
              icon: Icon(Icons.add, size: 18, color: skin.textMuted),
            ),
        ],
      ),
    );
  }
}

class _Invite extends ConsumerStatefulWidget {
  const _Invite({required this.community});

  final CommunityInfo community;

  @override
  ConsumerState<_Invite> createState() => _InviteState();
}

class _InviteState extends ConsumerState<_Invite> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(String) action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(widget.community.id);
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            NameAvatar(name: widget.community.name, size: 72),
            const SizedBox(height: 16),
            Text(
              'Du bist in „${widget.community.name}“ eingeladen.',
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.text, fontSize: 15),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  key: const Key('community-decline'),
                  onPressed: _busy ? null : () => _run(core.leaveRoom),
                  child: const Text('Ablehnen'),
                ),
                FilledButton(
                  key: const Key('community-accept'),
                  onPressed: _busy ? null : () => _run(core.joinRoom),
                  child: const Text('Beitreten'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
