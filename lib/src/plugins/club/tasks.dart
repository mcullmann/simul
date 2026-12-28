import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';

enum _Part { shifts, votes, money }

/// Schichten, Abstimmungen und Kasse. Sie stehen im Gespräch des Vereins, hier
/// sind sie gesammelt.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.store});

  final ClubStore store;

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  _Part _part = _Part.shifts;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final chat = store.chat;
    if (chat == null) {
      return const PageList(
        children: [
          Notice(
            text:
                'Schichten, Abstimmungen und Kasse gehören zum Gespräch des '
                'Vereins. Dort bist du noch nicht dabei. Bitte die Aufsicht um '
                'eine Einladung.',
          ),
        ],
      );
    }
    final (tool, label, hint) = switch (_part) {
      _Part.shifts => (
        GroupTool.helpers,
        'Schichtplan anlegen',
        'Wer übernimmt was? Jeder trägt sich selbst ein.',
      ),
      _Part.votes => (
        GroupTool.poll,
        'Abstimmung anlegen',
        'Eine Frage, feste Antworten. Es zählt eine Stimme je Mitglied.',
      ),
      _Part.money => (
        GroupTool.ledger,
        'Kasse öffnen',
        'Wer hat ausgelegt, wer schuldet wem? Simul rechnet mit, das Geld '
            'fließt außerhalb.',
      ),
    };
    void open() =>
        attempt(context, () => store.host.openTool(context, chat.id, tool));
    final body = PageList(
      children: [
        Segments(
          values: _Part.values,
          selected: _part,
          label: (part) => switch (part) {
            _Part.shifts => 'Schichten',
            _Part.votes => 'Abstimmungen',
            _Part.money => 'Kasse',
          },
          keyOf: (part) => Key('tasks-${part.name}'),
          onSelected: (part) => setState(() => _part = part),
        ),
        const SizedBox(height: 14),
        Text(
          hint,
          style: TextStyle(color: context.skin.textMuted, height: 1.4),
        ),
        const SizedBox(height: 14),
        if (_part == _Part.money)
          FilledButton(
            key: const Key('tasks-open'),
            onPressed: open,
            child: Text(label),
          )
        else
          KeyedSubtree(
            key: ValueKey('${chat.id} ${tool.name}'),
            child: store.host.toolList(chat.id, tool),
          ),
      ],
    );
    return _part == _Part.money
        ? body
        : WithAction(
            actionKey: const Key('tasks-open'),
            label: label,
            icon: Icons.add,
            onPressed: open,
            child: body,
          );
  }
}
