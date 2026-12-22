import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_widgets.dart';
import '../chat/chat_list_page.dart';
import '../chat/chat_page.dart';
import '../skin/skin.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';

/// Ab dieser Breite ist Platz für Chatliste und Chat nebeneinander.
const _wideLayout = 760.0;

/// Startseite. Wie Chatliste und Chat angeordnet sind, entscheidet der
/// Rahmen-Baustein, den der Skin wählt.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, this.roomId});

  final String? roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(uiModulesProvider);
    return CallHost(
      child: Builder(
        builder: (context) {
          final roomId = this.roomId;
          void open(String id) =>
              context.go('/room/${Uri.encodeComponent(id)}');
          return modules
              .shell(context.skin.layout.shell)
              .build(
                context,
                ShellData(
                  wide: MediaQuery.sizeOf(context).width >= _wideLayout,
                  roomId: roomId,
                  onBack: () => context.go('/'),
                  list: ({required markSelected}) => ChatListPage(
                    onOpenRoom: open,
                    selectedRoomId: markSelected ? roomId : null,
                  ),
                  chat: ({required showBackButton}) => ChatPage(
                    key: ValueKey(roomId),
                    roomId: roomId!,
                    showBackButton: showBackButton,
                  ),
                ),
              );
        },
      ),
    );
  }
}
