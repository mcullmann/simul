import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'parts.dart';

/// Chatliste und Chat nebeneinander, auf schmalen Fenstern eine Seite.
Widget buildSplitShell(BuildContext context, ShellData data) {
  if (!data.wide) return _SinglePane(data);
  final skin = context.skin;
  final list = SizedBox(
    key: const Key('shell-list'),
    width: skin.layout.listWidth + data.barWidth,
    // Jede Spalte zeigt ihre eigenen Hinweise, sonst erscheinen sie doppelt.
    child: ScaffoldMessenger(child: data.list(markSelected: true)),
  );
  final chat = Expanded(
    child: data.roomId == null
        ? const _NoChat()
        : ScaffoldMessenger(child: data.chat(showBackButton: false)),
  );
  final divider = VerticalDivider(width: 1, color: skin.divider);
  return Row(
    children: skin.layout.listSide == ListSide.left
        ? [list, divider, chat]
        : [chat, divider, list],
  );
}

/// Immer nur eine Seite, auch auf breiten Fenstern: erst die Chatliste,
/// dann der Chat. Auf breiten Fenstern steht die Seite in der Mitte.
Widget buildFocusShell(BuildContext context, ShellData data) {
  if (!data.wide) return _SinglePane(data);
  final skin = context.skin;
  return ColoredBox(
    color: skin.surface,
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: skin.layout.chatMaxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.symmetric(vertical: BorderSide(color: skin.divider)),
          ),
          child: _SinglePane(data),
        ),
      ),
    ),
  );
}

class _SinglePane extends StatelessWidget {
  const _SinglePane(this.data);

  final ShellData data;

  @override
  Widget build(BuildContext context) {
    if (data.roomId == null) return data.list(markSelected: false);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) data.onBack();
      },
      child: data.chat(showBackButton: true),
    );
  }
}

class _NoChat extends StatelessWidget {
  const _NoChat();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: skin.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(skin.cardRadius + 8),
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: 32,
                color: skin.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Wähle einen Chat',
              style: TextStyle(
                color: skin.text,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Deine Nachrichten sind Ende-zu-Ende-verschlüsselt.',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
