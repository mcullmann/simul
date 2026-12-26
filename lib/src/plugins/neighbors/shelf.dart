import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'boards.dart';
import 'loan.dart';
import 'note.dart';
import 'store.dart';

/// Was die Nachbarn verleihen, und das eigene Regal.
class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  late final _store = NeighborStore.of(widget.host);
  String _words = '';

  Future<void> _edit([String? boardId]) async {
    final board = _store.board(
      boardId ?? await pickBoard(context, _store.boards),
    );
    if (board == null || !mounted) return;
    final text = await askText(
      context,
      title: 'Was verleihst du gern?',
      action: 'Speichern',
      label: 'Eins je Zeile',
      hint: 'Bohrmaschine\nLeiter, 3 Meter\nRaclette für 8',
      note:
          'Das sehen alle in ${board.name}. Wer etwas braucht, schreibt dir, '
          'und du sagst ja oder nein.',
      initial: _store.myShelf(board.id)?.value.things.join('\n') ?? '',
      maxLength: 2000,
      lines: 10,
      required: false,
    );
    if (text == null || !mounted) return;
    await attempt(
      context,
      () => _store.setShelf(board.id, [
        for (final line in text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ]),
    );
  }

  Future<void> _borrow(Entry<Shelf> shelf, String thing) async {
    final sure = await confirm(
      context,
      title: '$thing ausleihen?',
      text: 'Du schreibst dafür ${shortName(shelf.sender)}.',
      action: 'Fragen',
    );
    if (!sure || !mounted) return;
    await attempt(context, () async {
      final chat = await _store.borrow(shelf, thing);
      widget.host.openChat(chat);
    });
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: startBoards(_store),
    builder: (context) {
      final wanted = _words.toLowerCase();
      final found = [
        for (final shelf in _store.shelves)
          if (!shelf.isOwn)
            for (final thing in shelf.value.things)
              if (thing.toLowerCase().contains(wanted)) (shelf, thing),
      ]..sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
      final mine = [
        for (final board in _store.boards) ?_store.myShelf(board.id),
      ];
      final loans = _store.loans.open;
      return WithAction(
        actionKey: const Key('shelf-new'),
        label: 'Eintragen',
        icon: Icons.add,
        onPressed: _edit,
        child: PageList(
          children: [
            if (loans.isNotEmpty)
              Panel(
                title: 'Gerade unterwegs',
                child: Column(
                  children: [
                    for (final loan in loans)
                      LoanRow(
                        store: _store,
                        loan: loan,
                        onTap: () => widget.host.openChat(loan.chatId),
                      ),
                  ],
                ),
              ),
            TextField(
              key: const Key('shelf-search'),
              onChanged: (words) => setState(() => _words = words.trim()),
              decoration: const InputDecoration(
                labelText: 'Wer hat …?',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 14),
            if (found.isNotEmpty)
              Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    for (final (shelf, thing) in found)
                      _ThingRow(
                        store: _store,
                        shelf: shelf,
                        thing: thing,
                        onAsk: () => _borrow(shelf, thing),
                      ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  _words.isEmpty
                      ? 'Noch hat niemand etwas ins Regal gestellt. Fang du an.'
                      : 'Das hat niemand eingetragen. Häng einen Zettel auf, '
                            'oft liegt es trotzdem in einem Keller.',
                  style: TextStyle(color: context.skin.textMuted),
                ),
              ),
            if (mine.isNotEmpty) const Heading('Dein Regal'),
            for (final shelf in mine)
              Panel(
                key: Key('shelf-edit-${shelf.boardId}'),
                onTap: () => _edit(shelf.boardId),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_store.boards.length > 1)
                      Facts([_store.board(shelf.boardId)?.name]),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final thing in shelf.value.things)
                          Tag(
                            shelf.value.out.contains(thing)
                                ? '$thing, verliehen'
                                : thing,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 72),
          ],
        ),
      );
    },
  );
}

/// Ein Gegenstand mit dem, dem er gehört.
class _ThingRow extends StatelessWidget {
  const _ThingRow({
    required this.store,
    required this.shelf,
    required this.thing,
    required this.onAsk,
  });

  final NeighborStore store;
  final Entry<Shelf> shelf;
  final String thing;
  final VoidCallback onAsk;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final out = shelf.value.out.contains(thing);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          store.host.avatar(shelf.sender, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  thing,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Facts([
                  'bei ${shortName(shelf.sender)}',
                  if (out) 'gerade verliehen',
                  if (store.boards.length > 1) store.board(shelf.boardId)?.name,
                ]),
              ],
            ),
          ),
          const SizedBox(width: 8),
          out
              ? TextButton(onPressed: onAsk, child: const Text('Vormerken'))
              : OutlinedButton(onPressed: onAsk, child: const Text('Fragen')),
        ],
      ),
    );
  }
}

/// Etwas Verliehenes oder Geliehenes, führt zum Gespräch.
class LoanRow extends StatelessWidget {
  const LoanRow({
    super.key,
    required this.store,
    required this.loan,
    required this.onTap,
  });

  final NeighborStore store;
  final Loan loan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final chat = store.chats.where((c) => c.id == loan.chatId).firstOrNull;
    final late = dayOf(loan.back).isBefore(dayOf(store.now));
    return InkWell(
      key: Key('loan-${loan.key}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(
                    loan.thing,
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Facts([
                    loan.isMine ? 'verliehen' : 'geliehen',
                    if (chat != null)
                      '${loan.isMine ? 'an' : 'von'} ${chat.name}',
                    if (loan.said) 'laut Gegenüber zurück',
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              late ? 'Überfällig' : 'bis ${showDayNear(loan.back, store.now)}',
              style: TextStyle(
                color: late ? skin.danger : skin.textMuted,
                fontWeight: late ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
