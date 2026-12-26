import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'book_store.dart';
import 'common.dart';
import 'edit_story.dart';
import 'export.dart';
import 'offer.dart';
import 'store.dart';
import 'stories.dart';

/// Das eigene Lebensbuch und die, in denen man mitliest.
class BookView extends StatefulWidget {
  const BookView({super.key, required this.store, required this.books});

  final GenerationsStore store;
  final BookStore books;

  @override
  State<BookView> createState() => _BookViewState();
}

class _BookViewState extends State<BookView> {
  int _skipped = 0;
  String _query = '';
  bool _saving = false;

  GenerationsStore get store => widget.store;
  BookStore get books => widget.books;

  void _tell(String prompt) => openLarge<void>(
    context,
    store,
    EditStory(store: store, books: books, prompt: prompt),
  );

  Future<void> _pick() async {
    final prompt = await openLarge<String>(
      context,
      store,
      PromptsPage(open: books.open()),
    );
    if (prompt != null && mounted) _tell(prompt);
  }

  Future<void> _export() async {
    setState(() => _saving = true);
    await exportBook(context, books);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!books.ready) return const Center(child: CircularProgressIndicator());
    final open = books.open();
    final all = books.stories;
    final found = [
      for (final story in all)
        if (_query.isEmpty || story.value.matches(_query)) story,
    ];
    final questions = books.questionsIn(books.mine);
    return PageList(
      children: [
        if (books.error case final error?)
          Notice(icon: Icons.error_outline, text: error),
        for (final board in books.invitations)
          _Invitation(books: books, board: board),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 16),
            child: Text(
              'Dein Leben in kleinen Geschichten. Niemand liest es, bis du '
              'jemanden einlädst.',
              style: TextStyle(
                color: context.skin.textMuted,
                fontSize: 16,
                height: 1.4,
              ),
            ),
          ),
        if (open.isNotEmpty)
          Panel(
            title: open[_skipped % open.length],
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('book-tell'),
                  onPressed: () => _tell(open[_skipped % open.length]),
                  child: const Text('Erzählen'),
                ),
                OutlinedButton(
                  key: const Key('book-next'),
                  // Sieben weiter, damit nicht nur die Kindheit drankommt.
                  onPressed: () => setState(() => _skipped += 7),
                  child: const Text('Andere Frage'),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('book-own'),
              onPressed: () => _tell(''),
              child: const Text('Etwas anderes erzählen'),
            ),
            if (open.isNotEmpty)
              TextButton(
                key: const Key('book-prompts'),
                onPressed: _pick,
                child: const Text('Alle Fragen'),
              ),
          ],
        ),
        Drafts(store: store, onOpen: _tell),
        if (questions.isNotEmpty) const Heading('Das möchten sie wissen'),
        for (final question in questions)
          ListTile(
            key: Key('question-${question.card.id}'),
            contentPadding: EdgeInsets.zero,
            title: EmojiText(question.value),
            subtitle: Text('Von ${shortName(question.sender)}'),
            trailing: CardMenu(
              host: books.host,
              card: question.card,
              moderates: books.moderates(question.boardId),
              onRemove: books.removeCard,
            ),
            onTap: () => _tell(question.value),
          ),
        if (all.length >= manyEntries)
          SearchField(
            key: const Key('book-search'),
            label: 'Im Lebensbuch suchen',
            onChanged: (text) => setState(() => _query = text.trim()),
          ),
        ...bookPages(store, books, found),
        if (all.isNotEmpty) ...[
          const Heading('Dein Buch'),
          _Readers(store: store, books: books),
          Panel(
            title: 'Heb eine Kopie auf',
            hint:
                'Dein Buch liegt verschlüsselt auf deinem Server. Verlierst du '
                'das Konto oder deinen Wiederherstellungsschlüssel, hilft nur '
                'eine Kopie.',
            child: OutlinedButton(
              key: const Key('book-export'),
              onPressed: _saving ? null : _export,
              child: Text(
                _saving
                    ? 'Wird zusammengestellt …'
                    : books.host.canSaveFile
                    ? 'Als Datei speichern'
                    : 'Text kopieren',
              ),
            ),
          ),
        ],
        if (books.shared.isNotEmpty) const Heading('Du liest mit bei'),
        for (final board in books.shared)
          ListTile(
            key: Key('shared-${board.id}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.auto_stories_outlined,
              color: context.skin.accent,
            ),
            title: Text(books.ownerName(board)),
            subtitle: Text(switch (books.storiesIn([board]).length) {
              0 => 'Noch nichts erzählt',
              1 => 'Eine Geschichte',
              final count => '$count Geschichten',
            }),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openLarge<void>(
              context,
              store,
              SharedBookPage(store: store, books: books, boardId: board.id),
            ),
          ),
      ],
    );
  }
}

/// Die Geschichten nach Lebensabschnitten.
List<Widget> bookPages(
  GenerationsStore store,
  BookStore books,
  List<Entry<Story>> stories,
) => [
  for (final (chapter, part) in BookStore.inOrder(stories)) ...[
    Heading(chapter?.label ?? 'Weiteres'),
    for (final story in part)
      StoryTile(store: store, books: books, entry: story),
  ],
];

class _Invitation extends StatelessWidget {
  const _Invitation({required this.books, required this.board});

  final BookStore books;
  final PluginBoard board;

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: books.host.members(board.id),
    builder: (context, members) {
      final from = (members.data ?? const <PluginMember>[])
          .where((m) => !m.isOwn && !m.invited)
          .map((m) => '${shortName(m.user)} (${m.user.id})')
          .join(', ');
      return Panel(
        title: 'Einladung in ein Lebensbuch',
        hint: [
          if (from.isNotEmpty) 'Von $from.',
          'Nimmst du an, sehen alle, die dort mitlesen, deinen Namen und deine '
              'Matrix-ID.',
        ].join(' '),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: Key('book-accept-${board.id}'),
              onPressed: () =>
                  attempt(context, () => books.host.joinBoard(board)),
              child: const Text('Mitlesen'),
            ),
            TextButton(
              onPressed: () =>
                  attempt(context, () => books.host.leaveBoard(board.id)),
              child: const Text('Ablehnen'),
            ),
          ],
        ),
      );
    },
  );
}

class _Readers extends StatelessWidget {
  const _Readers({required this.store, required this.books});

  final GenerationsStore store;
  final BookStore books;

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Wer mitliest',
    hint: switch (books.readers) {
      0 => 'Nur du',
      1 => 'Eine Person außer dir',
      final count => '$count Personen außer dir',
    },
    child: OutlinedButton(
      key: const Key('book-readers'),
      onPressed: () => openLarge<void>(
        context,
        store,
        ReadersPage(store: store, books: books),
      ),
      child: Text(books.readers == 0 ? 'Jemanden einladen' : 'Verwalten'),
    ),
  );
}

/// Wer im eigenen Lebensbuch liest.
class ReadersPage extends StatelessWidget {
  const ReadersPage({super.key, required this.store, required this.books});

  final GenerationsStore store;
  final BookStore books;

  static final _id = RegExp(r'^@[^\s:]+:[^\s:]+(:\d+)?$');

  Future<void> _byId(BuildContext context) async {
    final id = await askText(
      context,
      title: 'Wen lädst du ein?',
      action: 'Weiter',
      label: 'Matrix-ID',
      hint: '@name:server.de',
      maxLength: 255,
      lines: 1,
      valid: _id.hasMatch,
    );
    if (id == null || !context.mounted) return;
    await _invite(context, id, id);
  }

  Future<void> _invite(BuildContext context, String id, String name) async {
    final sure = await confirm(
      context,
      title: 'Darf $name alles lesen?',
      // Den Namen wählt jeder selbst, die Matrix-ID nicht.
      text:
          '${name == id ? '' : 'Matrix-ID: $id\n\n'}'
          '$name liest und hört dann dein ganzes Lebensbuch, auch Älteres, '
          'und kann es speichern. Du kannst das später beenden, aber was schon '
          'gelesen ist, bleibt bekannt.',
      action: 'Einladen',
    );
    if (!sure || !context.mounted) return;
    await attempt(
      context,
      () => books.invite(id),
      done: '$name ist eingeladen',
    );
  }

  Future<void> _remove(BuildContext context, PluginUser user) async {
    final name = shortName(user);
    final sure = await confirm(
      context,
      title: '$name nicht mehr mitlesen lassen?',
      text:
          'Neues sieht $name dann nicht mehr. Was schon gelesen oder '
          'gespeichert ist, holt das nicht zurück.',
      action: 'Beenden',
    );
    if (sure && context.mounted) {
      await attempt(context, () => books.exclude(user.id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Wer mitliest')),
    body: ListenableBuilder(
      listenable: Listenable.merge([store, books]),
      builder: (context, _) {
        final people = books.people;
        final known = {for (final member in people) member.user.id};
        final others = {
          for (final chat in store.chats)
            if (!chat.isGroup && !chat.isRequest)
              if (chat.peer case final peer? when !known.contains(peer))
                peer: chat.name,
        };
        return PageList(
          children: [
            const Notice(
              icon: Icons.lock_outline,
              text:
                  'Einladen kannst nur du. Alle, die mitlesen, sehen '
                  'einander und die Fragen der anderen.',
            ),
            for (final member in people)
              ListTile(
                key: Key('reader-${member.user.id}'),
                contentPadding: EdgeInsets.zero,
                leading: books.host.avatar(member.user),
                title: Text(shortName(member.user)),
                subtitle: Text(
                  member.invited
                      ? '${member.user.id}, eingeladen'
                      : member.user.id,
                ),
                trailing: TextButton(
                  key: Key('reader-gone-${member.user.id}'),
                  onPressed: () => _remove(context, member.user),
                  child: const Text('Beenden'),
                ),
              ),
            const Heading('Jemanden einladen'),
            for (final MapEntry(key: id, value: name) in others.entries)
              ListTile(
                key: Key('reader-add-$id'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_add_outlined),
                title: Text(name),
                subtitle: Text(id),
                onTap: () => _invite(context, id, name),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('reader-id'),
                onPressed: () => _byId(context),
                child: const Text('Mit einer Matrix-ID einladen'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Ein fremdes Lebensbuch, zum Lesen und Fragen.
class SharedBookPage extends StatelessWidget {
  const SharedBookPage({
    super.key,
    required this.store,
    required this.books,
    required this.boardId,
  });

  final GenerationsStore store;
  final BookStore books;
  final String boardId;

  Future<void> _ask(BuildContext context, PluginBoard board) async {
    final text = await askText(
      context,
      title: 'Frag ${books.ownerName(board)}',
      action: 'Fragen',
      label: 'Was möchtest du wissen?',
      hint: 'Wie war das, als …',
      note: 'Die Frage sehen alle, die in diesem Buch mitlesen.',
      maxLength: Story.maxPrompt,
    );
    if (text == null || !context.mounted) return;
    await attempt(context, () => books.ask(board, text), done: 'Gefragt');
  }

  Future<void> _leave(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Nicht mehr mitlesen?',
      text: 'Zurück kommst du nur mit einer neuen Einladung.',
      action: 'Beenden',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => books.host.leaveBoard(boardId)) &&
        context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, books]),
    builder: (context, _) {
      final board = books.board(boardId);
      if (board == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Lebensbuch')),
          body: const Center(child: Text('Du liest hier nicht mehr mit.')),
        );
      }
      final stories = books.storiesIn([board]);
      final questions = books.questionsIn([board]);
      return Scaffold(
        appBar: AppBar(title: Text('Lebensbuch, ${books.ownerName(board)}')),
        body: PageList(
          children: [
            // Den Namen wählt jeder selbst, die Matrix-ID nicht.
            Text(
              books.ownerOf(board) ?? '',
              style: TextStyle(color: context.skin.textMuted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('book-ask'),
                  onPressed: () => _ask(context, board),
                  child: const Text('Etwas fragen'),
                ),
                TextButton(
                  key: const Key('book-leave'),
                  onPressed: () => _leave(context),
                  child: const Text('Nicht mehr mitlesen'),
                ),
              ],
            ),
            if (stories.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: books.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : const EmptyHint(
                        icon: Icons.auto_stories_outlined,
                        text:
                            'Hier ist noch nichts zu lesen. Älteres erscheint, '
                            'sobald das andere Gerät wieder läuft.',
                      ),
              ),
            ...bookPages(store, books, stories),
            if (questions.isNotEmpty) const Heading('Noch offene Fragen'),
            for (final question in questions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: EmojiText(question.value),
                subtitle: Text(
                  question.isOwn
                      ? 'Von dir'
                      : 'Von ${shortName(question.sender)}',
                ),
                trailing: CardMenu(
                  host: books.host,
                  card: question.card,
                  onRemove: books.removeCard,
                ),
              ),
          ],
        ),
      );
    },
  );
}
