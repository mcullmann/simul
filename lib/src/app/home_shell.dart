import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_list_page.dart';
import '../chat/chat_page.dart';
import '../chat/chat_providers.dart';
import '../community/community_bar_host.dart';
import '../community/community_page.dart';
import '../community/community_providers.dart';
import '../devices/clipboard.dart';
import '../dock/dock_state.dart';
import '../forum/forum_home_page.dart';
import '../forum/forum_page.dart';
import '../forum/post_page.dart';
import '../skin/skin.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import '../voicechannel/voice_panel.dart';

/// Ab dieser Breite ist Platz für Chatliste und Chat nebeneinander.
const _wideLayout = 760.0;

/// Startseite. Wie Chatliste und Chat angeordnet sind, entscheidet der
/// Rahmen-Baustein, den der Skin wählt.
class HomeShell extends ConsumerWidget {
  const HomeShell({
    super.key,
    this.roomId,
    this.threadId,
    this.eventId,
    this.forums = false,
  });

  final String? roomId;

  /// Erste Nachricht der Unterhaltung, die statt des Chats zu sehen ist.
  final String? threadId;

  /// Nachricht, zu der der Chat springen soll.
  final String? eventId;

  /// Statt eines Chats ist die Seite über allen Foren zu sehen.
  final bool forums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(uiModulesProvider);
    final community = ref.watch(openCommunityProvider);
    final hasBar = ref.watch(
      communitiesProvider.select((c) => c.value?.isNotEmpty ?? false),
    );
    final docked = ref.watch(dockedProvider.select((d) => d != null));
    final forum =
        roomId != null &&
        ref.watch(roomProvider(roomId!).select((r) => r?.isForum ?? false));
    return Builder(
      builder: (context) {
        final roomId = this.roomId;
        void open(String id) => context.go('/room/${Uri.encodeComponent(id)}');
        final layout = context.skin.layout;
        final wide = MediaQuery.sizeOf(context).width >= _wideLayout;
        return modules
            .shell(layout.shell)
            .build(
              context,
              ShellData(
                wide: wide,
                barWidth: hasBar
                    ? modules.communityBar(layout.communityBar).width
                    : 0,
                // Für den Rahmen zählt nur, dass etwas offen ist.
                roomId: forums ? forumHomeLocation : roomId,
                onBack: () => context.go('/'),
                list: ({required markSelected}) => ClipboardHost(
                  // Nur wo die Liste neben dem Chat stehen bleibt.
                  child: VoicePanelHost(
                    enabled: markSelected,
                    child: CommunityBarHost(
                      side: wide || docked ? layout.listSide : ListSide.left,
                      child: community == null
                          ? ChatListPage(
                              onOpenRoom: open,
                              onOpenForums: () => context.go(forumHomeLocation),
                              onOpenMessage: (room, event) => context.go(
                                '/room/${Uri.encodeComponent(room)}'
                                '?event=${Uri.encodeQueryComponent(event)}',
                              ),
                              selectedRoomId: markSelected ? roomId : null,
                            )
                          : CommunityPage(
                              key: ValueKey(community.id),
                              community: community,
                              onOpenRoom: open,
                              selectedRoomId: markSelected ? roomId : null,
                            ),
                    ),
                  ),
                ),
                chat: ({required showBackButton}) {
                  if (forums) {
                    final page = ForumHomePage(showBackButton: showBackButton);
                    return showBackButton ? ClipboardHost(child: page) : page;
                  }
                  final key = ValueKey((roomId, threadId));
                  final Widget page = switch (threadId) {
                    _ when !forum => ChatPage(
                      key: key,
                      roomId: roomId!,
                      threadId: threadId,
                      eventId: eventId,
                      showBackButton: showBackButton,
                    ),
                    final post? => PostPage(
                      key: key,
                      roomId: roomId!,
                      postId: post,
                      commentId: eventId,
                    ),
                    null => ForumPage(
                      key: key,
                      roomId: roomId!,
                      eventId: eventId,
                      showBackButton: showBackButton,
                    ),
                  };
                  // Mit Zurück-Knopf steht der Chat allein da. Sonst meldet
                  // schon die Liste daneben, was eintrifft.
                  return showBackButton ? ClipboardHost(child: page) : page;
                },
              ),
            );
      },
    );
  }
}
