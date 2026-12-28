import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';

const _hour = 60 * 60 * 1000;
const _day = 24 * _hour;

/// Was zur Wahl steht, in Millisekunden. `null`: Nachrichten bleiben.
const vanishChoices = [null, _hour, _day, 7 * _day, 30 * _day, 90 * _day];

/// `1 Stunde`, `7 Tage`. Andere Clients können beliebige Dauern setzen, die
/// werden auf ganze Einheiten gerundet.
String vanishLength(int ms) {
  const minute = 60 * 1000;
  final (count, one, many) = ms >= _day
      ? ((ms / _day).round(), 'Tag', 'Tage')
      : ms >= _hour
      ? ((ms / _hour).round(), 'Stunde', 'Stunden')
      : ((ms / minute).ceil(), 'Minute', 'Minuten');
  return '$count ${count == 1 ? one : many}';
}

/// `nach 7 Tagen`
String vanishAfter(int ms) {
  final length = vanishLength(ms);
  return 'nach ${length.endsWith('Tage') ? '${length}n' : length}';
}

/// Löscht eigene abgelaufene Nachrichten beim Server, solange Simul läuft, und
/// holt nach dem Start nach, was liegen geblieben ist.
final vanishSweeperProvider = Provider<void>((ref) {
  if (ref.watch(sessionProvider).value == null) return;
  final core = ref.watch(coreProvider);
  var busy = false;

  Future<void> sweep() async {
    if (busy) return;
    busy = true;
    try {
      await core.sweepVanished();
    } on CoreException {
      // Beim nächsten Mal wieder.
    } finally {
      busy = false;
    }
  }

  final timer = Timer.periodic(const Duration(seconds: 30), (_) => sweep());
  ref.onDispose(timer.cancel);
});

/// Zeigt neben dem Namen eines Chats, dass hier nichts lange stehen bleibt.
class VanishBadge extends StatelessWidget {
  const VanishBadge({super.key, required this.lifetimeMs});

  final int lifetimeMs;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Nachrichten verschwinden ${vanishAfter(lifetimeMs)}',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 14, color: context.skin.headerMuted),
        const SizedBox(width: 3),
        Text(
          vanishLength(lifetimeMs),
          style: TextStyle(
            color: context.skin.headerMuted,
            fontSize: 12,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    ),
  );
}

/// Fragt, wann Nachrichten in diesem Chat verschwinden, und stellt es ein.
Future<void> showVanishDialog(
  BuildContext context,
  String roomId,
  int? current,
) => showDialog<void>(
  context: context,
  builder: (_) => _VanishDialog(roomId: roomId, current: current),
);

class _VanishDialog extends ConsumerStatefulWidget {
  const _VanishDialog({required this.roomId, required this.current});

  final String roomId;
  final int? current;

  @override
  ConsumerState<_VanishDialog> createState() => _VanishDialogState();
}

class _VanishDialogState extends ConsumerState<_VanishDialog> {
  late int? _chosen = widget.current;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_chosen == widget.current) return Navigator.of(context).pop();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(coreProvider).setVanishing(widget.roomId, _chosen);
      if (mounted) Navigator.of(context).pop();
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final choices = [
      ...vanishChoices,
      // Von einem anderen Client gesetzt.
      if (!vanishChoices.contains(widget.current)) widget.current,
    ];
    return AlertDialog(
      title: const Text('Verschwindende Nachrichten'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Gilt für alle in diesem Chat. Zahlungen bleiben stehen.',
                style: TextStyle(color: skin.textMuted),
              ),
              const SizedBox(height: 8),
              RadioGroup<int?>(
                groupValue: _chosen,
                onChanged: (value) {
                  if (!_busy) setState(() => _chosen = value);
                },
                child: Column(
                  children: [
                    for (final ms in choices)
                      RadioListTile<int?>(
                        key: Key('vanish-${ms ?? 'off'}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: ms,
                        title: Text(
                          ms == null
                              ? 'Aus'
                              : vanishAfter(ms).replaceFirst('n', 'N'),
                        ),
                      ),
                  ],
                ),
              ),
              if (_chosen case final ms? when ms != widget.current)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Auch ältere Nachrichten verschwinden: Alles, was vor mehr '
                    'als ${vanishLength(ms).replaceFirst('Tage', 'Tagen')} '
                    'geschrieben wurde, ist sofort weg und kommt nicht wieder.',
                    key: const Key('vanish-warning'),
                    style: TextStyle(color: skin.danger),
                  ),
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error, style: TextStyle(color: skin.danger)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('vanish-submit'),
          onPressed: _busy ? null : _submit,
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
