import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import 'community_dialogs.dart';
import 'community_providers.dart';

/// Stellt die Community-Leiste neben die Chatliste oder Kanalliste [child].
/// Ohne Communities bleibt es bei [child] allein.
class CommunityBarHost extends ConsumerWidget {
  const CommunityBarHost({super.key, required this.side, required this.child});

  /// Außenseite des Fensters, an der die Leiste steht.
  final ListSide side;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communities = ref.watch(communitiesProvider).value ?? const [];
    if (communities.isEmpty) return child;
    final rooms = ref.watch(roomsProvider).value ?? const <RoomInfo>[];
    final hidden = ref.watch(communityRoomsProvider);
    final open = ref.watch(openCommunityProvider);
    final selection = ref.read(selectedCommunityProvider.notifier);

    CommunityBarItem item(
      String? id,
      String name,
      Iterable<RoomInfo> rooms, {
      bool invite = false,
    }) => CommunityBarItem(
      id: id,
      name: name,
      // Stummes soll auch hier nicht drängen.
      unread: rooms
          .where((r) => r.notify != Notify.nothing)
          .fold(0, (sum, r) => sum + r.unread.toInt()),
      hasCall: rooms.any((r) => r.hasCall),
      isInvite: invite,
      selected: open?.id == id,
      onTap: () => selection.select(id),
    );

    return ref
        .watch(uiModulesProvider)
        .communityBar(context.skin.layout.communityBar)
        .build(
          context,
          CommunityBarData(
            home: item(
              null,
              'Chats',
              rooms.where((r) => !hidden.contains(r.id)),
              invite: rooms.any((r) => r.isInvite),
            ),
            communities: [
              for (final c in communities)
                item(
                  c.id,
                  c.name,
                  rooms.where((r) => !r.isDirect && c.rooms.contains(r.id)),
                  invite: c.isInvite,
                ),
            ],
            side: side,
            onAdd: () => createCommunity(context, ref),
            child: child,
          ),
        );
  }
}
