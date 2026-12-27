import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import 'dock.dart';
import 'dock_state.dart';
import 'dock_window.dart';

/// Legt am Bildschirmrand eine schmale Leiste über Simul: Chat zuklappen,
/// Seite wechseln, lösen und, wo das System keine Titelleiste lässt, schließen.
class DockFrame extends ConsumerWidget {
  const DockFrame({super.key, required this.onCollapse, required this.child});

  /// Schließt den offenen Chat, sodass nur die Liste bleibt.
  final VoidCallback onCollapse;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docked = ref.watch(dockedProvider);
    final grip = docked != null && !docked.framed;
    final right = docked?.edge == DockEdge.right;
    // Der Inhalt bleibt immer an derselben Stelle im Baum, sonst ginge beim
    // Anheften sein Zustand verloren.
    return Column(
      children: [
        if (docked != null) _DockBar(docked: docked, onCollapse: onCollapse),
        Expanded(
          key: const ValueKey('dock-content'),
          child: Stack(
            children: [
              Positioned.fill(child: child),
              if (grip)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: right ? 0 : null,
                  right: right ? null : 0,
                  width: 5,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: Listener(
                      key: const Key('dock-grip'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) =>
                          unawaited(ref.read(dockWindowProvider).resize()),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DockBar extends ConsumerWidget {
  const _DockBar({required this.docked, required this.onCollapse});

  final Docked docked;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final right = docked.edge == DockEdge.right;
    void change(DockSettings Function(DockSettings now) edit) =>
        ref.read(dockProvider).change(edit(ref.read(settingsProvider).dock));

    Widget button(String key, String label, IconData icon, VoidCallback tap) =>
        IconButton(
          key: Key(key),
          tooltip: label,
          iconSize: 17,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints.tightFor(width: 32, height: 28),
          color: skin.textMuted,
          onPressed: tap,
          icon: Icon(icon),
        );

    return Material(
      key: const Key('dock-bar'),
      color: skin.surface,
      shape: Border(bottom: BorderSide(color: skin.divider)),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Simul',
                style: TextStyle(
                  color: skin.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (docked.expanded)
              button(
                'dock-collapse',
                'Chat zuklappen',
                right
                    ? Icons.keyboard_double_arrow_right
                    : Icons.keyboard_double_arrow_left,
                onCollapse,
              ),
            button(
              'dock-switch',
              right ? 'An den linken Rand' : 'An den rechten Rand',
              Icons.swap_horiz,
              () => change(
                (d) => d.copyWith(edge: right ? DockEdge.left : DockEdge.right),
              ),
            ),
            button(
              'dock-release',
              'Vom Rand lösen',
              Icons.open_in_new,
              () => change((d) => d.copyWith(enabled: false)),
            ),
            if (!docked.framed)
              button(
                'dock-close',
                'Schließen',
                Icons.close,
                () => unawaited(ref.read(dockWindowProvider).close()),
              ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}
