import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import 'dock.dart';
import 'dock_state.dart';
import 'dock_window.dart';

/// Einstellungen zum Anheften an den Bildschirmrand.
class DockSection extends ConsumerWidget {
  const DockSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final can = ref.watch(dockAbilitiesProvider).value;
    if (can == null) return const SizedBox.shrink();
    if (!can.dock) {
      return ListTile(
        key: const Key('dock-impossible'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Anheften geht hier nicht'),
        subtitle: Text(
          can.wayland
              ? 'Dein Linux benutzt Wayland, und dort bestimmt kein Programm, '
                    'wo sein Fenster steht. Mit GDK_BACKEND=x11 gestartet, '
                    'kann Simul es meistens doch.'
              : 'Dieses System lässt Simul sein Fenster nicht selbst '
                    'verschieben.',
        ),
      );
    }
    final dock = ref.watch(settingsProvider.select((s) => s.dock));
    final change = ref.read(dockProvider).change;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('dock-switch-setting'),
          contentPadding: EdgeInsets.zero,
          title: const Text('An den Rand heften'),
          subtitle: const Text(
            'Schmal und immer im Blick. Ein Chat klappt daneben auf.',
          ),
          value: dock.enabled,
          onChanged: (on) => change(dock.copyWith(enabled: on)),
        ),
        if (dock.enabled) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SegmentedButton<DockEdge>(
              key: const Key('dock-edge'),
              segments: const [
                ButtonSegment(value: DockEdge.left, label: Text('Links')),
                ButtonSegment(value: DockEdge.right, label: Text('Rechts')),
              ],
              selected: {dock.edge},
              onSelectionChanged: (edge) =>
                  change(dock.copyWith(edge: edge.single)),
            ),
          ),
          if (can.reserve)
            SwitchListTile(
              key: const Key('dock-reserve'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Platz freihalten'),
              subtitle: const Text(
                'Große Fenster enden neben Simul. Sonst liegt es über ihnen.',
              ),
              value: dock.reserve,
              onChanged: (on) => change(dock.copyWith(reserve: on)),
            ),
        ],
        SwitchListTile(
          key: const Key('dock-snap'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Beim Heranziehen einrasten'),
          subtitle: const Text(
            'Ein schmales Fenster heftet sich an, wenn du es an den linken '
            'oder rechten Rand ziehst.',
          ),
          value: dock.snap,
          onChanged: (on) => change(dock.copyWith(snap: on)),
        ),
      ],
    );
  }
}
