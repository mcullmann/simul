import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'boards.dart';
import 'edit_note.dart';
import 'note.dart';
import 'note_page.dart';
import 'replies.dart';
import 'store.dart';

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
            )
          else
            const Notice(
              icon: Icons.auto_delete_outlined,
              text:
                  'In Simul sehen andere sie nicht mehr. Dein Gerät entfernt sie '
                  'samt Bildern vom Server, frühestens nach einem Tag. Sofort '
                  'geht es über „Entfernen“ im Menü des Zettels.',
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
    start: startBoards(_store),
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
        onPressed: () => openPage<void>(context, ChooseType(store: _store)),
        child: PageList(
          children: [
            BoardBar(
              key: const Key('neighbor-boards'),
              store: _store,
              words: neighborBoards,
              page: myBoards(_store),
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
            for (final urgent in const [true, false])
              if (shown.where((n) => _store.isUrgent(n) == urgent).toList()
                  case final some when some.isNotEmpty) ...[
                if (urgent) const Heading('Eilig'),
                if (!urgent && some.length < shown.length)
                  const Heading('Aushang'),
                for (final note in some)
                  NoteTile(
                    store: _store,
                    note: note,
                    onOpen: () => openNote(context, _store, note.id),
                  ),
              ],
            if (open.isEmpty)
              _Quiet(store: _store)
            else if (shown.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.search_off,
                  text: 'Nichts gefunden',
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

/// Ein leerer Aushang mit Vorschlägen für den Anfang.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.store});

  final NeighborStore store;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Column(
      children: [
        const EmptyHint(
          icon: Icons.nights_stay_outlined,
          text: 'Alles ruhig. Womit willst du anfangen?',
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final type in const [
              NoteType.offer,
              NoteType.borrow,
              NoteType.idea,
            ])
              ActionChip(
                key: Key('start-${type.name}'),
                avatar: Icon(type.icon, size: 18),
                label: Text(type.label),
                onPressed: () =>
                    openPage<bool>(context, EditNote(store: store, type: type)),
              ),
          ],
        ),
      ],
    ),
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
    final helper = store.helperOf(note);
    final urgent = store.isUrgent(note);
    final muted = TextStyle(color: skin.textMuted, fontSize: 13);
    return Panel(
      key: Key('note-${note.id}'),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(note.sender, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.isOwn ? 'Du' : shortName(note.sender),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Facts([
                      showAgo(note.since),
                      if (store.boards.length > 1)
                        store.board(note.boardId)?.name,
                    ], lines: 1),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                value.type.icon,
                size: 18,
                color: urgent ? skin.danger : skin.accent,
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  value.type.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: urgent ? skin.danger : skin.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
          if (value.at case final at?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Tag(showWhen(at, store.now), icon: Icons.event_outlined),
            ),
          if (helper != null || echoes.isNotEmpty || replies > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                [
                  if (helper != null)
                    helper.id == store.host.me.id
                        ? 'Du hilfst'
                        : '${shortName(helper)} hilft'
                  else if (echoes.isNotEmpty)
                    joinedBy(value.type, echoes),
                  if (replies > 0)
                    replies == 1 ? '1 Antwort' : '$replies Antworten',
                ].join(' · '),
                style: muted,
              ),
            ),
        ],
      ),
    );
  }
}
