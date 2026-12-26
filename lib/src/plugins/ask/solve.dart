import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'parts.dart';
import 'question.dart';
import 'store.dart';

/// Fragt, was geholfen hat, und schließt die Frage. [chatId]: Von dort aus wird
/// abgeschlossen, dort hat also jemand geholfen. `true`: abgeschlossen.
Future<bool> solve(
  BuildContext context,
  AskStore store,
  Entry<Question> entry, {
  String? chatId,
}) async {
  final result = await showDialog<({String solution, Set<String> thank})>(
    context: context,
    builder: (_) => _SolveDialog(store: store, entry: entry, chatId: chatId),
  );
  if (result == null || !context.mounted) return false;
  if (!await checkPersonal(context, result.solution) || !context.mounted) {
    return false;
  }
  return attempt(
    context,
    () => store.solve(entry, solution: result.solution, thank: result.thank),
    done: 'Abgeschlossen',
  );
}

class _SolveDialog extends StatefulWidget {
  const _SolveDialog({required this.store, required this.entry, this.chatId});

  final AskStore store;
  final Entry<Question> entry;
  final String? chatId;

  @override
  State<_SolveDialog> createState() => _SolveDialogState();
}

class _SolveDialogState extends State<_SolveDialog> {
  final _text = TextEditingController();
  late final List<PluginChat> _chats = [
    for (final chat in chatsAbout(widget.store, widget.entry))
      if (!chat.isRequest) chat,
  ];

  /// Bei mehreren muss man selbst sagen, wer es war.
  late Set<String> _thank = {
    if (widget.chatId case final id?)
      id
    else if (_chats.length == 1)
      _chats.single.id,
  };

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final text = _text.text.trim();
    return AlertDialog(
      title: const Text('Was hat geholfen?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('kit-text'),
                controller: _text,
                autofocus: true,
                minLines: 1,
                maxLines: 6,
                maxLength: Question.maxText,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Kurz für den Nächsten, der das fragt',
                ),
              ),
              const SizedBox(height: 8),
              if (text.isNotEmpty)
                Reach(widget.store.board(widget.entry.boardId))
              else
                Text(
                  widget.store.leavesNothing(widget.entry)
                      ? 'Ohne Text wird die Frage für alle entfernt.'
                      : 'Ohne Text bleiben die Frage und die Antworten darunter '
                            'zum Nachlesen stehen.',
                  key: const Key('solve-empty'),
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              if (_chats.isNotEmpty) ...[
                const Heading('Wem möchtest du danken?'),
                Choices(
                  values: _chats,
                  selected: (chat) => _thank.contains(chat.id),
                  label: (chat) => chat.name,
                  keyOf: (chat) => Key('thank-${chat.id}'),
                  onTap: (chat) => setState(
                    () => _thank = _thank.contains(chat.id)
                        ? ({..._thank}..remove(chat.id))
                        : {..._thank, chat.id},
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('kit-text-ok'),
          onPressed: () => Navigator.pop(context, (
            solution: _text.text.trim(),
            thank: _thank,
          )),
          child: const Text('Abschließen'),
        ),
      ],
    );
  }
}
