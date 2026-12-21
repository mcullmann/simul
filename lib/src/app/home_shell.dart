import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_widgets.dart';
import '../chat/chat_list_page.dart';
import '../chat/chat_page.dart';
import '../skin/skin.dart';

/// Ab dieser Breite stehen Chatliste und Chat nebeneinander.
const _wideLayout = 760.0;

/// Startseite: auf schmalen Bildschirmen die Chatliste oder ein Chat,
/// auf breiten beides nebeneinander.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, this.roomId});

  final String? roomId;

  @override
  Widget build(BuildContext context) =>
      CallHost(child: Builder(builder: _body));

  Widget _body(BuildContext context) {
    void open(String id) => context.go('/room/${Uri.encodeComponent(id)}');
    final wide = MediaQuery.sizeOf(context).width >= _wideLayout;
    final roomId = this.roomId;

    if (!wide) {
      if (roomId == null) return ChatListPage(onOpenRoom: open);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.go('/');
        },
        child: ChatPage(key: ValueKey(roomId), roomId: roomId),
      );
    }

    return Row(
      children: [
        SizedBox(
          width: 340,
          // Jede Spalte zeigt ihre eigenen Hinweise, sonst erscheinen sie doppelt.
          child: ScaffoldMessenger(
            child: ChatListPage(onOpenRoom: open, selectedRoomId: roomId),
          ),
        ),
        VerticalDivider(width: 1, color: context.skin.divider),
        Expanded(
          child: roomId == null
              ? Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 44,
                          color: context.skin.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Wähle einen Chat',
                          style: TextStyle(color: context.skin.textMuted),
                        ),
                      ],
                    ),
                  ),
                )
              : ScaffoldMessenger(
                  child: ChatPage(
                    key: ValueKey(roomId),
                    roomId: roomId,
                    showBackButton: false,
                  ),
                ),
        ),
      ],
    );
  }
}
