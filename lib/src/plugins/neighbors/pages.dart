import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_fact.dart';
import 'edit_note.dart';
import 'loan.dart';
import 'note.dart';
import 'replies.dart';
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
  nameHint: 'Lindenstraße 5',
  options: [closedBoard, sealedBoard],
);

Widget _start(NeighborStore store) =>
    BoardsView(store: store, words: neighborBoards, isStart: true);

void openNote(BuildContext context, NeighborStore store, String id) =>
    openPage<void>(context, NotePage(store: store, id: id));

/// Ein Termin in einer Liste. Der von einem Zettel führt dorthin.
class DateRow extends StatelessWidget {
  const DateRow({super.key, required this.store, required this.date});

  final NeighborStore store;
  final Upcoming date;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final day = showDayNear(date.when, store.now);
    return InkWell(
      onTap: date.timed ? () => openNote(context, store, date.entry.id) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 88,
              child: Text(
                '${day[0].toUpperCase()}${day.substring(1)}'
                '${date.timed ? '\n${showTime(date.when)}' : ''}',
                style: TextStyle(
                  color: skin.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(date.title, style: TextStyle(color: skin.text)),
                  if (date.weeks > 0) Facts([Fact.rhythm(date.weeks)]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Eigene Zettel, die abgelaufen oder erledigt sind.
class PastPage extends StatelessWidget {
  const PastPage(this.store, {super.key});

  final NeighborStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Deine früheren Zettel')),
      body: PageList(
        children: [
          for (final note in store.past)
            NoteTile(
              store: store,
              note: note,
              onOpen: () => openNote(context, store, note.id),
            ),
          if (store.past.isEmpty)
            const EmptyHint(
              icon: Icons.push_pin_outlined,
              text: 'Hier stehen Zettel, die nicht mehr hängen',
            ),
        ],
      ),
    ),
  );
}

class StreetPage extends StatefulWidget {
  const StreetPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<StreetPage> createState() => _StreetPageState();
}

class _StreetPageState extends State<StreetPage> {
  late final _store = NeighborStore.of(widget.host);
  NoteType? _only;
  String _words = '';

  bool _matches(Entry<Note> note) => [
    note.value.title,
    note.value.text,
    note.value.type.label,
    shortName(note.sender),
  ].any((text) => text.toLowerCase().contains(_words));

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) {
      final open = _store.open;
      final soon = [
        for (final date in _store.dates)
          if (daysBetween(_store.now, date.when) < 7) date,
      ];
      final past = _store.past;
      final types = {for (final note in open) note.value.type};
      final only = types.contains(_only) ? _only : null;
      final searches = open.length > 5 || _words.isNotEmpty;
      final shown = [
        for (final note in open)
          if ((only == null || note.value.type == only) &&
              (!searches || _matches(note)))
            note,
      ];
      return WithAction(
        actionKey: const Key('note-new'),
        label: 'Zettel aufhängen',
        icon: Icons.push_pin_outlined,
        onPressed: () => openPage<bool>(context, EditNote(store: _store)),
        child: PageList(
          children: [
            BoardBar(
              key: const Key('neighbor-boards'),
              store: _store,
              words: neighborBoards,
            ),
            if (soon.isNotEmpty)
              Panel(
                title: 'In den nächsten Tagen',
                child: Column(
                  children: [
                    for (final date in soon.take(4))
                      DateRow(store: _store, date: date),
                  ],
                ),
              ),
            if (searches)
              TextField(
                key: const Key('note-search'),
                onChanged: (words) =>
                    setState(() => _words = words.trim().toLowerCase()),
                decoration: const InputDecoration(
                  labelText: 'Am Aushang suchen',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            if (types.length > 1) ...[
              const SizedBox(height: 8),
              Choices(
                values: [
                  for (final type in NoteType.values)
                    if (types.contains(type)) type,
                ],
                selected: (type) => type == only,
                label: (type) => type.label,
                keyOf: (type) => Key('only-${type.name}'),
                onTap: (type) =>
                    setState(() => _only = type == only ? null : type),
              ),
            ],
            const SizedBox(height: 14),
            for (final note in shown)
              NoteTile(
                store: _store,
                note: note,
                onOpen: () => openNote(context, _store, note.id),
              ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.nights_stay_outlined,
                  text: open.isEmpty ? 'Alles ruhig' : 'Nichts gefunden',
                ),
              ),
            if (past.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('notes-past'),
                  onPressed: () => openPage<void>(context, PastPage(_store)),
                  child: const Text('Deine früheren Zettel'),
                ),
              ),
            // Damit der letzte Zettel nicht unter dem Knopf liegt.
            const SizedBox(height: 72),
          ],
        ),
      );
    },
  );
}

/// Ein Zettel am Aushang.
class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.store,
    required this.note,
    required this.onOpen,
  });

  final NeighborStore store;
  final Entry<Note> note;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = note.value;
    final echoes = store.echoes(note);
    final replies = store.replies(note).length;
    final urgent = store.isUrgent(note);
    final mine = value.recipient == store.host.me.id;
    return Panel(
      key: Key('note-${note.id}'),
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(value.type.icon, color: urgent ? skin.danger : skin.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (urgent || mine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: urgent
                        ? Tag('Eilig', color: skin.danger)
                        : const Tag('Für dich', strong: true),
                  ),
                EmojiText(
                  value.title,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (value.text.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  EmojiText(
                    value.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: skin.textMuted, height: 1.35),
                  ),
                ],
                const SizedBox(height: 6),
                Facts([
                  value.type.label,
                  note.isOwn ? 'von dir' : shortName(note.sender),
                  showAgo(note.since),
                  if (value.at case final at?) showWhen(at, store.now),
                  if (replies > 0)
                    replies == 1 ? '1 Antwort' : '$replies Antworten',
                  if (store.boards.length > 1) store.board(note.boardId)?.name,
                ]),
                if (echoes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Facts(['${value.type.echo}: ${namesOf(echoes)}']),
                ],
              ],
            ),
          ),
          if (note.card.images.firstOrNull case final image?)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(skin.controlRadius),
                child: SizedBox.square(
                  dimension: 64,
                  child: store.host.picture(image),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class NotePage extends StatelessWidget {
  const NotePage({super.key, required this.store, required this.id});

  final NeighborStore store;
  final String id;

  Future<void> _answer(BuildContext context, Entry<Note> note) async {
    String? chat;
    final done = await attempt(context, () async {
      chat = await store.answer(note);
    });
    if (!done || !context.mounted) return;
    Navigator.pop(context);
    store.host.openChat(chat!);
  }

  Future<void> _gather(BuildContext context, Entry<Note> note) async {
    String? name;
    if (store.groupOf(note) == null) {
      name = await askText(
        context,
        title: 'Gruppe eröffnen',
        action: 'Eröffnen',
        label: 'Name',
        note:
            'Eingeladen wird, wer sich angeschlossen hat. Den Namen der Gruppe '
            'kann der Server lesen, die Nachrichten nicht.',
        initial: note.value.type.label,
        maxLength: 60,
        lines: 1,
      );
      if (name == null || !context.mounted) return;
    }
    await attempt(context, () async {
      final chat = await store.gather(note, name: name);
      if (context.mounted) Navigator.pop(context);
      store.host.openChat(chat);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final note = store.note(id);
      if (note == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.push_pin_outlined,
            text: 'Dieser Zettel hängt nicht mehr',
          ),
        );
      }
      final value = note.value;
      final open = value.isOpen(store.now);
      final echoes = store.echoes(note);
      final joined = echoes.any((e) => e.isOwn);
      return Scaffold(
        appBar: AppBar(
          title: Text(value.type.label),
          actions: [
            CardMenu(
              host: store.host,
              onRemove: store.removeCard,
              card: note.card,
              moderates: store.moderates(note.boardId),
              own: [
                if (open)
                  (
                    Icons.edit_outlined,
                    'Bearbeiten',
                    () => openPage<bool>(
                      context,
                      EditNote(store: store, entry: note),
                    ),
                  ),
                if (open)
                  (
                    Icons.more_time,
                    'Länger hängen lassen',
                    () => attempt(
                      context,
                      () => store.extend(note),
                      done: 'Hängt wieder ${value.type.days} Tage',
                    ),
                  ),
              ],
              onGone: () => Navigator.maybePop(context),
            ),
          ],
        ),
        body: PageList(
          children: [
            SelectableText(
              value.title,
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                store.host.avatar(note.sender, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Facts([
                    note.isOwn ? 'Von dir' : shortName(note.sender),
                    showAgo(note.since),
                    if (open) 'hängt bis ${showDay(value.until)}',
                  ]),
                ),
              ],
            ),
            if (store.isUrgent(note) ||
                value.at != null ||
                value.recipient.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (store.isUrgent(note)) Tag('Eilig', color: skin.danger),
                  if (value.at case final at?)
                    Tag(showWhen(at, store.now), icon: Icons.event_outlined),
                  if (value.recipient.isNotEmpty)
                    Tag(
                      value.recipient == store.host.me.id
                          ? 'Für dich'
                          : 'Für jemand Bestimmten',
                      strong: value.recipient == store.host.me.id,
                    ),
                ],
              ),
            ],
            if (value.text.isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(
                value.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            ],
            if (note.card.images.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Pictures(host: store.host, images: note.card.images),
              ),
            const SizedBox(height: 18),
            if (echoes.isNotEmpty)
              Notice(
                icon: Icons.group_outlined,
                text: '${value.type.echo}: ${namesOf(echoes)}',
              ),
            if (!open) ...[
              Text(
                value.done ? 'Erledigt' : 'Abgelaufen',
                style: TextStyle(color: skin.textMuted),
              ),
              if (note.isOwn) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('note-again'),
                  onPressed: () => attempt(
                    context,
                    () => store.extend(note),
                    done: 'Hängt wieder',
                  ),
                  child: const Text('Noch einmal aufhängen'),
                ),
              ],
            ] else if (note.isOwn) ...[
              if (value.type.echo != null && echoes.isNotEmpty) ...[
                OutlinedButton.icon(
                  key: const Key('note-group'),
                  onPressed: () => _gather(context, note),
                  icon: const Icon(Icons.forum_outlined),
                  label: Text(
                    store.groupOf(note) == null
                        ? 'Gruppe mit allen, die dabei sind'
                        : 'Zur Gruppe',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton.icon(
                key: const Key('note-done'),
                onPressed: () async {
                  if (await attempt(context, () => store.finish(note)) &&
                      context.mounted) {
                    Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.check),
                label: const Text('Erledigt, Zettel abnehmen'),
              ),
            ] else ...[
              if (value.type.echo case final echo?) ...[
                FilledButton.icon(
                  key: const Key('note-echo'),
                  onPressed: () => attempt(
                    context,
                    () => store.echo(note, '$echo: ${value.title}'),
                  ),
                  icon: Icon(joined ? Icons.check : Icons.add),
                  label: Text(joined ? '$echo, zurücknehmen' : echo),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('note-answer'),
                  onPressed: () => _answer(context, note),
                  child: Text(value.type.answer),
                ),
              ] else
                FilledButton(
                  key: const Key('note-answer'),
                  onPressed: () => _answer(context, note),
                  child: Text(value.type.answer),
                ),
            ],
            Replies(store: store, note: note, open: open),
          ],
        ),
      );
    },
  );
}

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

  Future<void> _edit(PluginBoard board) async {
    final mine = _store.myShelf(board.id);
    final text = await askText(
      context,
      title: 'Was verleihst du gern?',
      action: 'Speichern',
      label: 'Eins je Zeile',
      hint: 'Bohrmaschine\nLeiter, 3 Meter\nRaclette für 8',
      note:
          'Das sehen alle in ${board.name}. Wer etwas braucht, schreibt dir, '
          'und du sagst ja oder nein.',
      initial: mine?.value.join('\n') ?? '',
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

  Future<void> _borrow(Entry<List<String>> shelf, String thing) async {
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
    start: _start(_store),
    builder: (context) {
      final wanted = _words.toLowerCase();
      final shelves = [
        for (final shelf in _store.shelves)
          if (!shelf.isOwn)
            (
              shelf,
              [
                for (final thing in shelf.value)
                  if (thing.toLowerCase().contains(wanted)) thing,
              ],
            ),
      ];
      final found = shelves.where((s) => s.$2.isNotEmpty);
      final loans = _store.loans.open;
      return PageList(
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
          for (final (shelf, things) in found) ...[
            Heading(shortName(shelf.sender)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final thing in things)
                  ActionChip(
                    label: Text(thing),
                    onPressed: () => _borrow(shelf, thing),
                  ),
              ],
            ),
          ],
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                _words.isEmpty
                    ? 'Noch hat niemand etwas ins Regal gestellt. Fang du an.'
                    : 'Das hat niemand eingetragen. Häng einen Zettel auf, oft '
                          'liegt es trotzdem in einem Keller.',
                style: TextStyle(color: context.skin.textMuted),
              ),
            ),
          const Heading('Dein Regal'),
          for (final board in _store.boards)
            ListTile(
              key: Key('shelf-edit-${board.id}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.shelves),
              title: Text(
                _store.myShelf(board.id)?.value.join(', ') ?? 'Noch leer',
              ),
              subtitle: _store.boards.length > 1 ? Text(board.name) : null,
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(board),
            ),
        ],
      );
    },
  );
}

const _goodToo = 'Empfehlen auch';

/// Bleibendes: Hausmeister, Müll, Regeln.
class FactsPage extends StatelessWidget {
  FactsPage({super.key, required PluginHost host})
    : store = NeighborStore.of(host);

  final NeighborStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final skin = context.skin;
      final facts = store.facts;
      final dates = store.dates;
      return WithAction(
        actionKey: const Key('fact-new'),
        label: 'Eintragen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditFact(store: store)),
        child: PageList(
          children: [
            if (dates.isNotEmpty) ...[
              const Heading('Nächste Termine'),
              for (final date in dates.take(6))
                DateRow(store: store, date: date),
              SwitchListTile(
                key: const Key('fact-remind'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Am Abend vorher erinnern'),
                value: store.reminds,
                onChanged: (value) =>
                    attempt(context, () => store.setReminds(value)),
              ),
            ],
            for (final type in FactType.values)
              if (facts.where((f) => f.value.type == type).toList()
                  case final some when some.isNotEmpty) ...[
                Heading(type.label),
                for (final fact in some)
                  Panel(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(type.icon, color: skin.accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fact.value.title,
                                style: TextStyle(
                                  color: skin.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (fact.value.text.isNotEmpty)
                                SelectableText(
                                  fact.value.text,
                                  style: TextStyle(color: skin.text),
                                ),
                              if (fact.card.images.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Pictures(
                                    host: store.host,
                                    images: fact.card.images,
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Facts([
                                'von ${fact.isOwn ? 'dir' : shortName(fact.sender)}',
                                if (store.echoes(fact) case final all
                                    when all.isNotEmpty)
                                  '$_goodToo: ${namesOf(all)}',
                              ]),
                              if (type == FactType.tip && !fact.isOwn)
                                TextButton(
                                  key: Key('fact-echo-${fact.id}'),
                                  onPressed: () => attempt(
                                    context,
                                    () => store.echo(
                                      fact,
                                      '$_goodToo: ${fact.value.title}',
                                    ),
                                  ),
                                  child: Text(
                                    store.echoes(fact).any((e) => e.isOwn)
                                        ? 'Zustimmung zurücknehmen'
                                        : 'Kann ich auch empfehlen',
                                  ),
                                ),
                            ],
                          ),
                        ),
                        CardMenu(
                          host: store.host,
                          onRemove: store.removeCard,
                          card: fact.card,
                          moderates: store.moderates(fact.boardId),
                          own: [
                            (
                              Icons.edit_outlined,
                              'Bearbeiten',
                              () => openPage<bool>(
                                context,
                                EditFact(store: store, entry: fact),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            if (facts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.lightbulb_outline,
                  text: 'Hausmeister, Mülltermine, Regeln: noch leer',
                ),
              ),
          ],
        ),
      );
    },
  );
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
