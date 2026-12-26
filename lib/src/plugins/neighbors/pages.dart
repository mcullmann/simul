import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';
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

void _open(BuildContext context, NeighborStore store, Entry<Note> note) =>
    openPage<void>(context, NotePage(store: store, id: note.id));

class StreetPage extends StatefulWidget {
  const StreetPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<StreetPage> createState() => _StreetPageState();
}

class _StreetPageState extends State<StreetPage> {
  late final _store = NeighborStore.of(widget.host);
  NoteType? _only;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) {
      final open = _store.open;
      final next = _store.dates.firstOrNull;
      final types = {for (final note in open) note.value.type};
      final only = types.contains(_only) ? _only : null;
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
            if (next case (final day, final fact)?)
              if (day.difference(_store.now).inDays < 7)
                Notice(
                  icon: Icons.event_outlined,
                  text:
                      '${dayOf(day) == dayOf(_store.now)
                          ? 'Heute'
                          : isTomorrow(day, _store.now)
                          ? 'Morgen'
                          : showDay(day)}: '
                      '${fact.value.title}',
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
            for (final note in open)
              if (only == null || note.value.type == only)
                NoteTile(
                  store: _store,
                  note: note,
                  onOpen: () => _open(context, _store, note),
                ),
            if (open.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.nights_stay_outlined,
                  text: 'Alles ruhig',
                ),
              ),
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
    return Panel(
      key: Key('note-${note.id}'),
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(value.type.icon, color: skin.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                  if (store.boards.length > 1) store.board(note.boardId)?.name,
                ]),
                if (echoes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Facts(['${value.type.echo}: ${_names(echoes)}']),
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

/// Wer dabei ist, mit Namen statt mit einer Zahl.
String _names(List<Entry<String>> echoes) {
  final names = [
    for (final echo in echoes) echo.isOwn ? 'du' : shortName(echo.sender),
  ];
  return names.length <= 4
      ? names.join(', ')
      : '${names.take(3).join(', ')} und weitere';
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
            if (value.text.isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(
                value.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            ],
            for (final image in note.card.images)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(skin.cardRadius),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: store.host.picture(image),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            if (echoes.isNotEmpty)
              Notice(
                icon: Icons.group_outlined,
                text: '${value.type.echo}: ${_names(echoes)}',
              ),
            if (!open)
              Text('Erledigt', style: TextStyle(color: skin.textMuted))
            else if (note.isOwn)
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
              )
            else ...[
              if (value.type.echo case final echo?) ...[
                FilledButton.icon(
                  key: const Key('note-echo'),
                  onPressed: () => attempt(context, () => store.echo(note)),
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
          ],
        ),
      );
    },
  );
}

class EditNote extends StatefulWidget {
  const EditNote({super.key, required this.store});

  final NeighborStore store;

  @override
  State<EditNote> createState() => _EditNoteState();
}

class _EditNoteState extends State<EditNote> {
  final _title = TextEditingController();
  final _text = TextEditingController();
  NoteType _type = NoteType.need;
  int? _days;
  List<NewImage> _images = const [];
  late String? _board = widget.store.boards.firstOrNull?.id;

  int get _span => _days ?? _type.days;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  static final _away = RegExp(
    r'(im urlaub|verreist|nicht (zu hause|da)|wohnung.{0,20}leer)',
  );

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    final board = widget.store.board(_board)!;
    // Im geschlossenen Haus sind Hausnummern und Namen normal.
    if (board.access != BoardAccess.closed) {
      if (!await checkPersonal(context, '$title\n$text')) return false;
      if (!context.mounted) return false;
    }
    if (_away.hasMatch('$title\n$text'.toLowerCase()) && board.members > 5) {
      final sure = await confirm(
        context,
        title: 'Abwesenheit öffentlich machen?',
        text:
            'Den Zettel lesen ${board.members} Leute. Wer zum Blumengießen '
            'sucht, nennt die genauen Tage besser erst im Gespräch.',
        action: 'Trotzdem aufhängen',
      );
      if (!sure || !context.mounted) return false;
    }
    return attempt(
      context,
      () => widget.store.hang(
        board.id,
        Note(
          type: _type,
          title: title,
          text: text,
          until: widget.store.now.add(Duration(days: _span)),
        ),
        _images,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Zettel aufhängen',
    action: 'Aufhängen',
    missing: _title.text.trim().isEmpty ? 'Schreib, worum es geht.' : null,
    onSave: _save,
    children: [
      Choices(
        values: NoteType.values,
        selected: (type) => type == _type,
        label: (type) => type.label,
        icon: (type) => type.icon,
        keyOf: (type) => Key('type-${type.name}'),
        onTap: (type) => setState(() => _type = type),
      ),
      const SizedBox(height: 8),
      FormText(
        key: const Key('note-title'),
        controller: _title,
        label: 'Worum geht es?',
        hint: _type.example,
        maxLength: Note.maxTitle,
        lines: 3,
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        key: const Key('note-text'),
        controller: _text,
        label: 'Mehr dazu',
        maxLength: Note.maxText,
        lines: 8,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => attempt(context, () async {
              final picked = await widget.store.host.pickImages();
              if (picked.isNotEmpty && mounted) {
                setState(() => _images = picked.take(4).toList());
              }
            }),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(
              _images.isEmpty ? 'Bild dazu' : 'Bilder: ${_images.length}',
            ),
          ),
          if (_images.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => _images = const []),
              child: const Text('Entfernen'),
            ),
        ],
      ),
      const Heading('Wie lange soll er hängen?'),
      Choices(
        values: {1, 3, 7, 14, 30, _type.days}.toList()..sort(),
        selected: (days) => days == _span,
        label: (days) => days == 1 ? '1 Tag' : '$days Tage',
        onTap: (days) => setState(() => _days = days),
      ),
      const SizedBox(height: 12),
      const Notice(
        icon: Icons.sell_outlined,
        text:
            'Zum Verkaufen, Verschenken oder für längeres Verleihen mit '
            'Kalender passt der Marktplatz besser.',
      ),
      BoardPicker(
        boards: widget.store.boards,
        value: _board,
        label: 'Wo?',
        onChanged: (id) => setState(() => _board = id),
      ),
    ],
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
      return PageList(
        children: [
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
              for (final (day, fact) in dates.take(6))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: SizedBox(
                    width: 76,
                    child: Text(
                      dayOf(day) == dayOf(store.now)
                          ? 'Heute'
                          : isTomorrow(day, store.now)
                          ? 'Morgen'
                          : showDay(day),
                      style: TextStyle(
                        color: skin.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(fact.value.title),
                  subtitle: fact.value.weeks == 0
                      ? null
                      : Text(Fact.rhythm(fact.value.weeks)),
                ),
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
                              const SizedBox(height: 4),
                              Facts([
                                'von ${fact.isOwn ? 'dir' : shortName(fact.sender)}',
                              ]),
                            ],
                          ),
                        ),
                        CardMenu(
                          host: store.host,
                          onRemove: store.removeCard,
                          card: fact.card,
                          moderates: store.moderates(fact.boardId),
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

class EditFact extends StatefulWidget {
  const EditFact({super.key, required this.store});

  final NeighborStore store;

  @override
  State<EditFact> createState() => _EditFactState();
}

class _EditFactState extends State<EditFact> {
  final _title = TextEditingController();
  final _text = TextEditingController();
  FactType _type = FactType.contact;
  DateTime? _first;
  int _weeks = 2;
  late String? _board = widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Gut zu wissen',
    action: 'Eintragen',
    missing: _title.text.trim().isEmpty ? 'Gib dem Eintrag einen Namen.' : null,
    onSave: (context) => attempt(
      context,
      () => widget.store.addFact(
        _board!,
        Fact(
          type: _type,
          title: _title.text.trim(),
          text: _text.text.trim(),
          first: _first,
          weeks: _first == null ? 0 : _weeks,
        ),
      ),
    ),
    children: [
      Choices(
        values: FactType.values,
        selected: (type) => type == _type,
        label: (type) => type.label,
        icon: (type) => type.icon,
        keyOf: (type) => Key('fact-${type.name}'),
        onTap: (type) => setState(() => _type = type),
      ),
      FormText(
        key: const Key('fact-title'),
        controller: _title,
        label: 'Name',
        hint: _type == FactType.bins ? 'Biotonne' : 'Hausmeister Herr Krüger',
        maxLength: Note.maxTitle,
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        controller: _text,
        label: 'Mehr dazu',
        maxLength: Note.maxText,
        lines: 6,
      ),
      const Heading('Termin'),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.event_outlined),
        title: Text(_first == null ? 'Kein Termin' : showDay(_first!)),
        trailing: _first == null
            ? null
            : IconButton(
                tooltip: 'Termin entfernen',
                onPressed: () => setState(() => _first = null),
                icon: const Icon(Icons.close),
              ),
        onTap: () async {
          final today = dayOf(widget.store.now);
          final day = await pickDay(
            context,
            now: widget.store.now,
            initial: _first ?? today,
            first: today,
            last: DateTime(today.year + 2),
          );
          if (day != null && mounted) setState(() => _first = day);
        },
      ),
      if (_first != null)
        Choices(
          values: const [0, 1, 2, 3, 4],
          selected: (weeks) => weeks == _weeks,
          label: Fact.rhythm,
          onTap: (weeks) => setState(() => _weeks = weeks),
        ),
      BoardPicker(
        boards: widget.store.boards,
        value: _board,
        label: 'Wo?',
        onChanged: (id) => setState(() => _board = id),
      ),
    ],
  );
}
