import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'book.dart';
import 'book_store.dart';
import 'common.dart';
import 'edit_story.dart';
import 'offer.dart';
import 'prompts.dart';
import 'store.dart';

/// Erzählen: im Kreis oder für sich im eigenen Lebensbuch.
class StoriesPage extends StatefulWidget {
  StoriesPage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host),
      books = BookStore.of(host);

  final GenerationsStore store;
  final BookStore books;

  @override
  State<StoriesPage> createState() => _StoriesPageState();
}

class _StoriesPageState extends State<StoriesPage> {
  /// `null`: noch nicht gewählt. Ohne Kreis beginnt es beim Lebensbuch, das
  /// braucht niemanden sonst.
  bool? _inBook;

  GenerationsStore get store => widget.store;
  BookStore get books => widget.books;

  @override
  Widget build(BuildContext context) => LargeText(
    store: store,
    child: ListenableBuilder(
      listenable: Listenable.merge([store, books]),
      builder: (context, _) {
        final inBook = _inBook ?? (store.ready && store.boards.isEmpty);
        final invited = books.invitations.length;
        return Column(
          children: [
            LayoutBuilder(
              builder: (context, box) => Padding(
                padding: EdgeInsets.fromLTRB(
                  sideMargin(box.maxWidth, 680),
                  12,
                  sideMargin(box.maxWidth, 680),
                  0,
                ),
                child: Segments(
                  values: const [false, true],
                  selected: inBook,
                  label: (book) => !book
                      ? 'Im Kreis'
                      : invited == 0
                      ? 'Lebensbuch'
                      : 'Lebensbuch ($invited)',
                  keyOf: (book) => Key(book ? 'view-book' : 'view-circle'),
                  onSelected: (book) => setState(() => _inBook = book),
                ),
              ),
            ),
            Expanded(
              child: inBook
                  ? BookView(store: store, books: books)
                  : CirclePage(
                      store: store,
                      builder: (_) => _CircleStories(store, books),
                    ),
            ),
          ],
        );
      },
    ),
  );
}

class _CircleStories extends StatefulWidget {
  const _CircleStories(this.store, this.books);

  final GenerationsStore store;
  final BookStore books;

  @override
  State<_CircleStories> createState() => _CircleStoriesState();
}

class _CircleStoriesState extends State<_CircleStories> {
  String _query = '';

  GenerationsStore get store => widget.store;

  void _tell({String prompt = '', String? boardId}) => openLarge<void>(
    context,
    store,
    EditStory(
      store: store,
      books: widget.books,
      prompt: prompt,
      boardId: boardId ?? store.boards.firstOrNull?.id,
    ),
  );

  Future<void> _pick() async {
    final prompt = await openLarge<String>(
      context,
      store,
      PromptsPage(open: allPrompts),
    );
    if (prompt != null && mounted) _tell(prompt: prompt);
  }

  Future<void> _wish() async {
    if (!await isAdult(context, store) || !mounted) return;
    final board = await pickBoard(context, store.boards);
    if (board == null || !mounted) return;
    final text = await askText(
      context,
      title: 'Frage an den Kreis',
      action: 'Fragen',
      label: 'Was möchtest du wissen?',
      hint: 'Wie war das, als …',
      maxLength: Story.maxPrompt,
    );
    if (text == null || !mounted) return;
    if (!await checkPersonal(context, text) || !mounted) return;
    await attempt(context, () => store.wish(board, text));
  }

  @override
  Widget build(BuildContext context) {
    final all = store.stories;
    final stories = [
      for (final story in all)
        if (_query.isEmpty || story.value.matches(_query)) story,
    ];
    return PageList(
      children: [
        Panel(
          title: store.prompt,
          hint: 'Die Frage dieser Woche',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: const Key('story-weekly'),
                onPressed: () => _tell(prompt: store.prompt),
                child: const Text('Erzählen'),
              ),
              OutlinedButton(
                key: const Key('story-prompts'),
                onPressed: _pick,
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
              key: const Key('story-own'),
              onPressed: _tell,
              child: const Text('Etwas anderes erzählen'),
            ),
            OutlinedButton(
              key: const Key('wish-new'),
              onPressed: _wish,
              child: const Text('Etwas fragen'),
            ),
          ],
        ),
        Drafts(
          store: store,
          onOpen: (prompt) => _tell(prompt: prompt),
        ),
        if (store.wishes.isNotEmpty) const Heading('Fragen aus dem Kreis'),
        for (final wish in store.wishes)
          ListTile(
            key: Key('wish-${wish.card.id}'),
            contentPadding: EdgeInsets.zero,
            title: EmojiText(wish.value),
            subtitle: Text(
              '${wish.isOwn ? 'Du' : shortName(wish.sender)}, '
              '${showAgo(wish.since, now: store.now)}',
            ),
            trailing: CircleMenu(store: store, card: wish.card),
            onTap: () => _tell(prompt: wish.value, boardId: wish.boardId),
          ),
        if (all.isNotEmpty) const Heading('Erzählt'),
        if (all.length >= manyEntries)
          SearchField(
            key: const Key('story-search'),
            label: 'In den Geschichten suchen',
            onChanged: (text) => setState(() => _query = text.trim()),
          ),
        for (final story in stories)
          StoryTile(store: store, books: widget.books, entry: story),
        if (all.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: EmptyHint(
              icon: Icons.menu_book_outlined,
              text: 'Hier stehen die Geschichten aus dem Kreis',
            ),
          )
        else if (stories.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Dazu ist nichts geladen.'),
          ),
        if (all.isNotEmpty && store.hasOlder)
          TextButton(
            onPressed: store.isLoading
                ? null
                : () => attempt(context, store.loadOlder),
            child: const Text('Ältere laden'),
          ),
      ],
    );
  }
}

/// Angefangenes, nur auf diesem Gerät.
class Drafts extends StatelessWidget {
  const Drafts({super.key, required this.store, required this.onOpen});

  final GenerationsStore store;
  final ValueChanged<String> onOpen;

  Future<void> _drop(BuildContext context, String prompt) async {
    final sure = await confirm(
      context,
      title: 'Entwurf entfernen?',
      text: 'Was du dazu geschrieben hast, ist dann weg.',
      action: 'Entfernen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => store.keepDraft(prompt, ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final drafts = store.drafts.entries.toList().reversed.toList();
    if (drafts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Angefangen', hint: 'Nur auf diesem Gerät'),
        for (final MapEntry(key: prompt, value: text) in drafts)
          ListTile(
            key: Key('draft-$prompt'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_note_outlined),
            title: Text(prompt.isEmpty ? 'Ohne Frage' : prompt),
            subtitle: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              tooltip: 'Entwurf entfernen',
              onPressed: () => _drop(context, prompt),
              icon: const Icon(Icons.delete_outline),
            ),
            onTap: () => onOpen(prompt),
          ),
      ],
    );
  }
}

/// Der Fragenvorrat nach Lebensabschnitten. Liefert die gewählte Frage.
class PromptsPage extends StatelessWidget {
  const PromptsPage({super.key, required this.open});

  /// Was zur Wahl steht.
  final List<String> open;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Wähle eine Frage')),
    body: PageList(
      children: [
        Text(
          'Manche Fragen rühren an. Überspring, was du nicht magst.',
          style: TextStyle(color: context.skin.textMuted),
        ),
        for (final chapter in Chapter.values)
          if (chapter.prompts.any(open.contains)) ...[
            Heading(chapter.label),
            for (final prompt in chapter.prompts)
              if (open.contains(prompt))
                ListTile(
                  key: Key('prompt-$prompt'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(prompt),
                  onTap: () => Navigator.pop(context, prompt),
                ),
          ],
      ],
    ),
  );
}

/// Fotos einer Geschichte, zum Antippen.
class StoryPhotos extends StatelessWidget {
  const StoryPhotos({super.key, required this.host, required this.images});

  final PluginHost host;
  final List<CardImage> images;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (i, image) in images.whereType<PluginImage>().indexed)
        SizedBox.square(
          dimension: 120,
          child: Semantics(
            button: true,
            label: 'Foto ${i + 1}',
            child: InkWell(
              key: Key('story-photo-$i'),
              onTap: () => openPage<void>(
                context,
                Scaffold(
                  appBar: AppBar(
                    title: Text('Foto ${i + 1} von ${images.length}'),
                  ),
                  body: InteractiveViewer(
                    maxScale: 5,
                    child: Center(
                      child: host.picture(image, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(context.skin.controlRadius),
                child: host.picture(image),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Eine Geschichte, in Listen gekürzt, mit [whole] ganz.
class StoryTile extends StatelessWidget {
  const StoryTile({
    super.key,
    required this.store,
    required this.books,
    required this.entry,
    this.whole = false,
  });

  final GenerationsStore store;
  final BookStore books;
  final Entry<Story> entry;
  final bool whole;

  static const _short = 420;

  bool get _inBook => books.board(entry.boardId) != null;

  Future<void> _answer(BuildContext context) async {
    if (!await isAdult(context, store) || !context.mounted) return;
    final text = await askText(
      context,
      title: '${shortName(entry.sender)} antworten',
      action: 'Senden',
      label: 'Nur für euch beide',
      hint: 'Was du gern noch wissen würdest',
      maxLength: 1000,
      lines: 6,
    );
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.writeAbout(entry, text)),
    );
  }

  void _edit(BuildContext context) => openLarge<void>(
    context,
    store,
    EditStory(store: store, books: books, entry: entry),
  );

  /// Dieselbe Geschichte noch einmal an anderer Stelle.
  void _copy(BuildContext context) => openLarge<void>(
    context,
    store,
    EditStory(
      store: store,
      books: books,
      from: entry.value,
      boardId: _inBook ? store.boards.firstOrNull?.id : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final story = entry.value;
    final short = !whole && story.text.length > _short;
    final own = [
      (Icons.edit_outlined, 'Bearbeiten', () => _edit(context)),
      if (!_inBook)
        (
          Icons.auto_stories_outlined,
          'Auch in mein Lebensbuch',
          () => _copy(context),
        )
      else if (store.boards.isNotEmpty)
        (
          Icons.diversity_1_outlined,
          'Auch in einem Kreis erzählen',
          () => _copy(context),
        ),
    ];
    return Panel(
      key: Key('story-${entry.card.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!_inBook) ...[
                store.host.avatar(entry.sender, size: 36),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Facts([
                  if (!_inBook) entry.isOwn ? 'Du' : shortName(entry.sender),
                  if (_inBook)
                    'Erzählt am ${showDay(entry.since)}'
                  else
                    showAgo(entry.since, now: store.now),
                  if (story.year case final year?) 'Es war $year',
                ]),
              ),
              if (_inBook)
                CardMenu(
                  host: store.host,
                  card: entry.card,
                  moderates: books.moderates(entry.boardId),
                  own: own,
                  onRemove: books.removeCard,
                )
              else
                CircleMenu(store: store, card: entry.card, own: own),
            ],
          ),
          if (story.prompt.isNotEmpty) ...[
            const SizedBox(height: 8),
            EmojiText(
              story.prompt,
              style: TextStyle(
                color: skin.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (story.sound case final sound?) ...[
            const SizedBox(height: 12),
            store.host.sound(sound),
          ],
          if (story.images.isNotEmpty) ...[
            const SizedBox(height: 12),
            StoryPhotos(host: store.host, images: story.images),
          ],
          if (story.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            if (short)
              EmojiText(
                '${String.fromCharCodes(story.text.runes.take(_short))} …',
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.55),
              )
            else
              SelectableText(
                story.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.55),
              ),
          ],
          if (short || !entry.isOwn && !_inBook) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (short)
                  FilledButton(
                    key: Key('read-${entry.card.id}'),
                    onPressed: () => openLarge<void>(
                      context,
                      store,
                      _StoryPage(store: store, books: books, entry: entry),
                    ),
                    child: const Text('Weiterlesen'),
                  ),
                if (!entry.isOwn && !_inBook)
                  OutlinedButton(
                    key: Key('answer-${entry.card.id}'),
                    onPressed: () => _answer(context),
                    child: const Text('Nachfragen'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Eine lange Geschichte auf eigener Seite.
class _StoryPage extends StatelessWidget {
  const _StoryPage({
    required this.store,
    required this.books,
    required this.entry,
  });

  final GenerationsStore store;
  final BookStore books;
  final Entry<Story> entry;

  Entry<Story>? get _now => [
    ...store.stories,
    ...books.storiesIn(books.boards),
  ].where((s) => s.id == entry.id && s.boardId == entry.boardId).firstOrNull;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(entry.isOwn ? 'Deine Geschichte' : 'Geschichte'),
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([store, books]),
      builder: (context, _) => PageList(
        children: [
          if (_now case final now?)
            StoryTile(store: store, books: books, entry: now, whole: true)
          else
            const Text('Diese Geschichte ist nicht mehr da.'),
        ],
      ),
    ),
  );
}
