import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';

/// Fragt nach Frage und Antworten und stellt die Umfrage in den Chat.
Future<void> showPollDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _PollDialog(roomId: roomId),
    );

/// Mehr Antworten lässt Matrix nicht zu.
const _maxAnswers = 20;

class _PollDialog extends ConsumerStatefulWidget {
  const _PollDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_PollDialog> createState() => _PollDialogState();
}

class _PollDialogState extends ConsumerState<_PollDialog> {
  final _question = EmojiTextController();
  final _answers = [EmojiTextController(), EmojiTextController()];
  bool _multiple = false;
  bool _hidden = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _question.dispose();
    for (final answer in _answers) {
      answer.dispose();
    }
    super.dispose();
  }

  /// Unter der letzten Antwort steht immer ein leeres Feld für die nächste.
  void _onAnswer() {
    if (_answers.last.text.trim().isEmpty || _answers.length == _maxAnswers) {
      return;
    }
    setState(() => _answers.add(EmojiTextController()));
  }

  Future<void> _submit() async {
    final question = _question.text.trim();
    final answers = [
      for (final a in _answers)
        if (a.text.trim().isNotEmpty) a.text.trim(),
    ];
    if (question.isEmpty || answers.length < 2) {
      setState(
        () => _error = question.isEmpty
            ? 'Die Frage fehlt'
            : 'Es braucht mindestens zwei Antworten',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .createPoll(
            widget.roomId,
            question,
            answers,
            multiple: _multiple,
            hidden: _hidden,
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
    title: const Text('Neue Umfrage'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('poll-question'),
              controller: _question,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Frage'),
            ),
            const SizedBox(height: 16),
            for (final (i, answer) in _answers.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  key: Key('poll-answer-$i'),
                  controller: answer,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _onAnswer(),
                  decoration: InputDecoration(
                    labelText: 'Antwort ${i + 1}',
                    isDense: true,
                  ),
                ),
              ),
            SwitchListTile(
              key: const Key('poll-multiple'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Mehrere Antworten erlauben'),
              value: _multiple,
              onChanged: (value) => setState(() => _multiple = value),
            ),
            SwitchListTile(
              key: const Key('poll-hidden'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Ergebnis erst am Ende zeigen'),
              value: _hidden,
              onChanged: (value) => setState(() => _hidden = value),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: context.skin.danger),
                ),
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
        key: const Key('poll-submit'),
        onPressed: _busy ? null : _submit,
        child: const Text('Umfrage starten'),
      ),
    ],
  );
}
