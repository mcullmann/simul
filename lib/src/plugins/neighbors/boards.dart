import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'people_page.dart';
import 'store.dart';

const neighborBoards = BoardWords(
  one: 'Nachbarschaft',
  many: 'Nachbarschaften',
  newOne: 'Nachbarschaft gründen',
  icon: Icons.holiday_village_outlined,
  headline: 'Wer wohnt nebenan?',
  intro:
      'Ein Aushang für dein Haus, deine Straße oder dein Dorf: Hilfe, '
      'Pakete, Leihen und Hinweise. Fang mit zwei, drei Nachbarn an und lade '
      'die anderen nach und nach ein.',
  searchLabel: 'Straße, Viertel oder Dorf',
  nameHint: 'Haus am Lindenplatz',
  // Offen für alle gibt es hier nicht: Wer mitliest, erfährt, wo jemand wohnt
  // und wann niemand da ist.
  options: [closedBoard, requestBoard],
);

/// Steht da, solange man noch nirgends dabei ist.
Widget startBoards(NeighborStore store) => BoardsView(
  store: store,
  words: neighborBoards,
  isStart: true,
  onCreate: _found,
  beforeJoin: _beforeJoin,
  header: _OwnId(store.host.me.id),
);

/// Alle eigenen Nachbarschaften mit ihren Leuten.
Widget myBoards(NeighborStore store) => BoardsView(
  store: store,
  words: neighborBoards,
  onCreate: _found,
  beforeJoin: _beforeJoin,
  beforeLeave: (context, board) => _beforeLeave(context, store, board),
  header: ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      children: [
        for (final board in store.boards)
          Panel(
            key: Key('people-${board.id}'),
            onTap: () => openPage<void>(
              context,
              PeoplePage(store: store, boardId: board.id),
            ),
            child: Row(
              children: [
                Icon(Icons.group_outlined, color: context.skin.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    store.boards.length == 1
                        ? 'Wer ist dabei'
                        : 'Wer ist dabei: ${board.name}',
                    style: TextStyle(
                      color: context.skin.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
      ],
    ),
  ),
);

Future<NewBoard?> _found(BuildContext context, String name) =>
    openPage<NewBoard>(context, _FoundPage(name: name));

Future<bool> _beforeJoin(BuildContext context, PluginBoard board) async {
  if (board.access != BoardAccess.sealed) return true;
  return confirm(
    context,
    title: 'Hier kommt jeder herein',
    text:
        'Diese Nachbarschaft prüft niemanden. Wer beitritt, liest ab dann mit '
        'und sieht deinen Namen. Schreib dort nichts, was Fremde nicht wissen '
        'sollen, etwa wann du weg bist.',
    action: 'Trotzdem beitreten',
  );
}

/// Ohne Aufsicht könnte niemand mehr Einträge entfernen, Leute hereinlassen oder
/// ausschließen.
Future<bool> _beforeLeave(
  BuildContext context,
  NeighborStore store,
  PluginBoard board,
) async {
  if (!board.canModerate) return true;
  final List<PluginMember> members;
  try {
    members = await store.host.members(board.id).first;
  } on PluginException catch (error) {
    if (context.mounted) showNote(context, error.message);
    return false;
  }
  final others = [
    for (final member in members)
      if (!member.isOwn && !member.invited) member,
  ];
  if (others.isEmpty || others.any((m) => m.moderates)) return true;
  if (!context.mounted) return false;
  final heir = await showDialog<PluginMember>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Wer übernimmt die Aufsicht?'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'Ohne sie kann hier niemand mehr Einträge entfernen oder Leute '
            'ausschließen.',
          ),
        ),
        for (final member in others)
          SimpleDialogOption(
            key: Key('heir-${member.user.id}'),
            onPressed: () => Navigator.pop(context, member),
            child: Text(shortName(member.user)),
          ),
      ],
    ),
  );
  if (heir == null || !context.mounted) return false;
  return attempt(
    context,
    () =>
        store.host.setModerator(board.id, heir.user.id, true, canPassOn: true),
  );
}

/// In eine geschlossene Nachbarschaft kommt man nur mit der eigenen Matrix-ID.
class _OwnId extends StatelessWidget {
  const _OwnId(this.id);

  final String id;

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Deine Nachbarn sind schon hier?',
                style: TextStyle(
                  color: context.skin.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Facts([
                'Gib ihnen deine Matrix-ID, dann laden sie dich ein: $id',
              ], lines: 4),
            ],
          ),
        ),
        IconButton(
          key: const Key('own-id-copy'),
          tooltip: 'Matrix-ID kopieren',
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: id));
            if (context.mounted) showNote(context, 'Kopiert');
          },
          icon: const Icon(Icons.copy_outlined),
        ),
      ],
    ),
  );
}

class _FoundPage extends StatefulWidget {
  const _FoundPage({required this.name});

  final String name;

  @override
  State<_FoundPage> createState() => _FoundPageState();
}

class _FoundPageState extends State<_FoundPage> {
  late final _name = TextEditingController(text: widget.name);
  final _about = TextEditingController();
  BoardOption _option = neighborBoards.options.first;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    final (name, about) = (_name.text.trim(), _about.text.trim());
    if (tooPersonal('$name\n$about').isNotEmpty) {
      final sure = await confirm(
        context,
        title: 'Anschrift im Namen?',
        text:
            'Name und Beschreibung kann der Server lesen, zusammen mit der '
            'Liste der Mitglieder. Mit Hausnummer oder Telefonnummer weiß er, '
            'wer wo wohnt. „Haus am Lindenplatz“ reicht den Nachbarn.',
        action: 'Trotzdem so nennen',
      );
      if (!sure) return;
    }
    if (mounted) {
      Navigator.pop(context, NewBoard(name, _option.access, about: about));
    }
  }

  @override
  Widget build(BuildContext context) {
    final missing = _name.text.trim().isEmpty
        ? 'Gib der Nachbarschaft einen Namen.'
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(neighborBoards.newOne)),
      body: PageList(
        width: 620,
        children: [
          FormText(
            key: const Key('board-name'),
            controller: _name,
            label: 'Name',
            hint: neighborBoards.nameHint,
            helper: 'Ohne Hausnummer. Den Namen kann der Server lesen.',
            maxLength: 60,
            onChanged: (_) => setState(() {}),
          ),
          FormText(
            controller: _about,
            label: 'Für wen ist sie? (freiwillig)',
            maxLength: 300,
            lines: 2,
          ),
          const Heading('Wer kommt herein?'),
          AccessChoice(
            options: neighborBoards.options,
            value: _option,
            onChanged: (option) => setState(() => _option = option),
          ),
          Facts([_option.explains], lines: 6),
        ],
      ),
      bottomNavigationBar: BottomActions(
        width: 620,
        note: missing,
        primary: FilledButton(
          key: const Key('board-ok'),
          onPressed: missing == null ? _done : null,
          child: const Text('Gründen'),
        ),
      ),
    );
  }
}
