import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import 'global_hotkeys.dart';
import 'key_combo.dart';
import 'quick_actions.dart';

/// Zeile mit einer Taste: antippen, neue Taste drücken, fertig.
class KeyChoice extends ConsumerWidget {
  const KeyChoice({super.key, required this.action});

  final QuickAction action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Auf dem iPhone gibt es keine Tasten zu belegen.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    final skin = context.skin;
    final settings = ref.watch(settingsProvider);
    final combo = settings.shortcuts[action];
    final blocked = ref.watch(blockedKeysProvider).contains(action);
    void save(KeyCombo? value) => ref
        .read(settingsProvider.notifier)
        .change(
          settings.copyWith(
            shortcuts: {
              for (final e in settings.shortcuts.entries)
                // Jede Taste gehört nur zu einer Sache.
                if (e.key != action && e.value != value) e.key: e.value,
              action: ?value,
            },
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.label,
                    style: TextStyle(color: skin.text, fontSize: 14),
                  ),
                  if (blocked)
                    Text(
                      'Diese Taste belegt schon ein anderes Programm.',
                      style: TextStyle(color: skin.danger, fontSize: 12),
                    ),
                ],
              ),
            ),
            // Im schmalen Fenster bricht die Taste um, statt überzustehen.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.55),
              child: OutlinedButton(
                key: Key('key-${action.name}'),
                onPressed: () async {
                  final result = await showDialog<KeyCombo>(
                    context: context,
                    builder: (_) => _RecordDialog(action),
                  );
                  if (result != null) save(result);
                },
                child: Text(combo?.label ?? 'Keine Taste'),
              ),
            ),
            IconButton(
              key: Key('key-clear-${action.name}'),
              tooltip: 'Taste entfernen',
              onPressed: combo == null ? null : () => save(null),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ob dieses Gerät Tasten kennt, die in anderen Programmen wirken.
final hasGlobalKeysProvider = Provider<bool>(
  (ref) => ref.watch(globalHotkeysProvider).available,
);

class _RecordDialog extends ConsumerStatefulWidget {
  const _RecordDialog(this.action);

  final QuickAction action;

  @override
  ConsumerState<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends ConsumerState<_RecordDialog> {
  late final RecordingKey _recording = ref.read(recordingKeyProvider.notifier);
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    Future.microtask(() => _recording.set(true));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    Future.microtask(() => _recording.set(false));
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) return false;
    final combo = KeyCombo.fromEvent(event);
    if (combo != null && combo.usable) {
      Navigator.pop(context, combo);
    } else if (combo != null) {
      setState(() => _refused = true);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.action.label),
    content: Text(
      _refused
          ? 'Bitte zusammen mit Strg oder Alt drücken, sonst fehlt dir die '
                'Taste beim Schreiben. F1 bis F12 gehen auch allein.'
          : 'Drücke jetzt die gewünschte Taste, zum Beispiel Strg+Alt+Pfeil '
                'hoch.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
    ],
  );
}
