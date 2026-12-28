import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';

/// Fragt nach Anlass und Aufgaben und stellt die Helferliste in den Chat.
Future<void> showHelperDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _HelperDialog(roomId: roomId),
    );

/// So viele Zeichen vergibt der Kern.
const _maxTasks = 20;

class _Task {
  final name = EmojiTextController();
  final wanted = TextEditingController(text: '1');

  void dispose() {
    name.dispose();
    wanted.dispose();
  }
}

class _HelperDialog extends ConsumerStatefulWidget {
  const _HelperDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_HelperDialog> createState() => _HelperDialogState();
}

class _HelperDialogState extends ConsumerState<_HelperDialog> {
  final _title = EmojiTextController();
  final _note = EmojiTextController();
  final _tasks = [_Task(), _Task()];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    for (final task in _tasks) {
      task.dispose();
    }
    super.dispose();
  }

  /// Unter der letzten Aufgabe steht immer ein leeres Feld für die nächste.
  void _onTask() {
    if (_tasks.last.name.text.trim().isEmpty || _tasks.length == _maxTasks) {
      return;
    }
    setState(() => _tasks.add(_Task()));
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    final tasks = [
      for (final task in _tasks)
        if (task.name.text.trim().isNotEmpty)
          HelperTaskInfo(
            key: '',
            name: task.name.text.trim(),
            wanted: int.tryParse(task.wanted.text) ?? 0,
          ),
    ];
    final problem = title.isEmpty
        ? 'Der Anlass fehlt'
        : tasks.isEmpty
        ? 'Es braucht mindestens eine Aufgabe'
        : tasks.any((t) => t.wanted == 0)
        ? 'Jede Aufgabe braucht mindestens eine Person'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .sendHelperList(
            widget.roomId,
            HelperListInfo(title: title, note: _note.text.trim(), tasks: tasks),
          );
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
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Helferliste'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('helpers-title'),
              controller: _title,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Anlass',
                hintText: 'Sommerfest',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('helpers-note'),
              controller: _note,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Wann und wo (freiwillig)',
              ),
            ),
            const SizedBox(height: 16),
            for (final (i, task) in _tasks.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: Key('helpers-task-$i'),
                        controller: task.name,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _onTask(),
                        decoration: InputDecoration(
                          labelText: 'Aufgabe ${i + 1}',
                          hintText: i == 0 ? 'Grill, 14 bis 16 Uhr' : null,
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 92,
                      child: TextField(
                        key: Key('helpers-wanted-$i'),
                        controller: task.wanted,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Anzahl',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_error case final error?)
              Text(
                error,
                key: const Key('helpers-error'),
                style: TextStyle(color: context.skin.danger),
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
        key: const Key('helpers-submit'),
        onPressed: _busy ? null : _submit,
        child: const Text('Senden'),
      ),
    ],
  );
}
