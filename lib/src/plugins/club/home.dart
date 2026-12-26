import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'desk_pages.dart';
import 'store.dart';

final CalendarWords clubCalendar = CalendarWords(
  types: const {
    'training': ('Training und Probe', Icons.fitness_center_outlined),
    'match': ('Spiel und Auftritt', Icons.emoji_events_outlined),
    'meeting': ('Versammlung', Icons.groups_outlined),
    'work': ('Arbeitseinsatz', Icons.handyman_outlined),
    'party': ('Fest', Icons.celebration_outlined),
    'trip': ('Fahrt', Icons.directions_bus_outlined),
    'other': ('Termin', Icons.event_outlined),
  },
  groupsTitle: 'Gruppen',
  groups: (store) => (store as ClubStore).teams,
  asks: true,
  mayEdit: (store) => (store as ClubStore).writes,
  // Eingelesenes hat eine Kennung aus der Datei, für die keine Gruppenleitung
  // zuständig ist.
  mayImport: (store) => store.leads,
  ownGroups: (store) => store.leads ? null : (store as ClubStore).ledTeams,
  details: true,
  menu: (context, store) => calendarMenu(context, store, clubCalendar),
  more: presenceActions,
);

const clubWords = BoardWords(
  one: 'Verein',
  many: 'Vereine',
  newOne: 'Verein anlegen',
  icon: Icons.diversity_3_outlined,
  headline: 'Euer Verein an einem Ort',
  intro:
      'Aushang, Termine mit Zu- und Absagen, Schichten, Abstimmungen und '
      'Kasse. Leg den Verein an und lade die Mitglieder ein.',
  searchLabel: '',
  nameHint: 'Chor Klangwerk',
  options: [closedBoard],
);

class ClubStart extends StatelessWidget {
  const ClubStart({super.key, required this.host, required this.builder});

  final PluginHost host;
  final Widget Function(ClubStore store) builder;

  @override
  Widget build(BuildContext context) {
    final store = ClubStore.of(host);
    return StoreBuilder(
      store: store,
      start: CircleFounding(store: store, words: clubWords),
      builder: (context) => builder(store),
    );
  }
}

/// Mitteilungen und die Termine, die auf eine Antwort warten.
class ClubHome extends StatefulWidget {
  const ClubHome({super.key, required this.store});

  final ClubStore store;

  @override
  State<ClubHome> createState() => _ClubHomeState();
}

class _ClubHomeState extends State<ClubHome> {
  bool _older = false;
  bool _others = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final all = store.news;
    final edge = store.now.subtract(const Duration(days: 90));
    final mine = [
      for (final news in all)
        if (_others || store.newsConcerns(news.value)) news,
    ];
    final fresh = [
      for (final news in mine)
        if (_older || news.value.pinned || news.value.since.isAfter(edge)) news,
    ];
    final others = all.any((news) => !store.newsConcerns(news.value));
    final waiting = store.waiting;
    return WithAction(
      actionKey: const Key('news-new'),
      label: 'Mitteilung schreiben',
      icon: Icons.edit_outlined,
      onPressed: store.writes
          ? () => openPage<bool>(context, EditNews(store: store))
          : null,
      child: PageList(
        children: [
          for (final board in store.invitations)
            InvitationPanel(store: store, board: board),
          CircleBar(
            store: store,
            icon: Icons.diversity_3_outlined,
            onMembers: () => store.host.openSection('members'),
          ),
          if (waiting.isNotEmpty) const Heading('Deine Antwort fehlt'),
          for (final next in waiting.take(3))
            OccasionTile(
              store: store,
              words: clubCalendar,
              next: next,
              dated: true,
            ),
          if (waiting.length > 3)
            TextButton(
              onPressed: () => store.host.openSection('calendar'),
              child: Text('${waiting.length - 3} weitere im Kalender'),
            ),
          Heading(
            'Aushang',
            trailing: !others
                ? null
                : TextButton(
                    key: const Key('news-others'),
                    onPressed: () => setState(() => _others = !_others),
                    child: Text(_others ? 'Nur meine Gruppen' : 'Alle Gruppen'),
                  ),
          ),
          for (final news in fresh) _tile(context, news),
          if (fresh.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: EmptyHint(
                icon: Icons.campaign_outlined,
                text: store.writes
                    ? 'Hier stehen deine Mitteilungen an alle'
                    : 'Hier stehen die Mitteilungen des Vereins',
              ),
            ),
          if (fresh.length < mine.length)
            Center(
              child: TextButton(
                key: const Key('news-older'),
                onPressed: () => setState(() => _older = true),
                child: const Text('Ältere zeigen'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, Shared<News> news) {
    final skin = context.skin;
    final value = news.value;
    final read = store.readers(news.key).contains(store.host.me.id);
    return Panel(
      key: Key('news-${news.key}'),
      onTap: () =>
          openPage<void>(context, NewsPage(store: store, id: news.key)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: EmojiText(
                  value.title,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (value.pinned)
                Icon(
                  Icons.push_pin_outlined,
                  size: 18,
                  color: skin.textMuted,
                  semanticLabel: 'Angeheftet',
                ),
              UnsentMark([news.card]),
            ],
          ),
          if (value.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            EmojiText(
              value.text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          if (value.images.whereType<PluginImage>().firstOrNull
              case final image?) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(skin.controlRadius),
              child: SizedBox(
                height: 160,
                width: double.infinity,
                child: store.host.picture(image),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Facts([
            shortName(news.by),
            showAgo(value.since, now: store.now),
            store.teamNames(value.groups),
            if (value.images.length > 1) '${value.images.length} Bilder',
            if (value.asks && read) 'von dir bestätigt',
          ]),
          if (value.asks && !read) ...[
            const SizedBox(height: 8),
            const Tag('Bitte bestätigen', strong: true),
          ],
        ],
      ),
    );
  }

  ClubStore get store => widget.store;
}

class NewsPage extends StatelessWidget {
  const NewsPage({super.key, required this.store, required this.id});

  final ClubStore store;
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final news = store.newsItem(id);
      if (news == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.campaign_outlined,
            text: 'Diese Mitteilung gibt es nicht mehr',
          ),
        );
      }
      final skin = context.skin;
      final value = news.value;
      final readers = store.readers(id);
      final read = readers.contains(store.host.me.id);
      final audience = store.audience(value);
      final edits = store.mayEditNews(news);
      final images = value.images.whereType<PluginImage>().toList();
      final waiting = [
        for (final member in audience)
          if (!readers.contains(member.user.id)) shortName(member.user),
      ];
      return Scaffold(
        appBar: AppBar(
          title: const Text('Mitteilung'),
          actions: [
            if (edits)
              PopupMenuButton<VoidCallback>(
                key: const Key('news-menu'),
                tooltip: 'Mehr',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () => openPage<bool>(
                      context,
                      EditNews(store: store, news: news),
                    ),
                    child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
                  ),
                  PopupMenuItem(
                    value: () async {
                      final sure = await confirm(
                        context,
                        title: 'Mitteilung entfernen?',
                        text: 'Sie verschwindet für alle.',
                        action: 'Entfernen',
                      );
                      if (!sure || !context.mounted) return;
                      if (await attempt(context, () => store.drop(news)) &&
                          context.mounted) {
                        Navigator.pop(context);
                      }
                    },
                    child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                  ),
                ],
              ),
          ],
        ),
        bottomNavigationBar: !value.asks || read
            ? null
            : BottomActions(
                primary: FilledButton(
                  key: const Key('news-ack'),
                  onPressed: () =>
                      attempt(context, () => store.acknowledge(news)),
                  child: const Text('Zur Kenntnis genommen'),
                ),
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
            const SizedBox(height: 8),
            Facts([
              'Von ${shortName(news.by)}',
              showDay(value.since),
              store.teamNames(value.groups),
              if (value.edition > 1) 'geändert ${showAgo(news.card.at)}',
              if (value.asks && read) 'von dir bestätigt',
            ]),
            const SizedBox(height: 16),
            SelectableText(
              value.text,
              style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
            ),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, image) in images.indexed)
                    Semantics(
                      button: true,
                      label: 'Bild ${i + 1} von ${images.length}',
                      child: GestureDetector(
                        key: Key('news-image-$i'),
                        onTap: () => openPage<void>(
                          context,
                          PhotoView(
                            host: store.host,
                            title: value.title,
                            images: images,
                            start: i,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            skin.controlRadius,
                          ),
                          child: SizedBox.square(
                            dimension: images.length == 1 ? 280 : 130,
                            child: store.host.picture(image),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (store.chat case final chat?) ...[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('news-chat'),
                  onPressed: () => store.host.openChat(chat.id),
                  icon: const Icon(Icons.forum_outlined, size: 20),
                  label: const Text('Im Gespräch antworten'),
                ),
              ),
            ],
            // Wer etwas nicht gelesen hat, geht nur die Aufsicht etwas an.
            if (value.asks && edits) ...[
              const Heading('Bestätigt'),
              Panel(
                child: Details([
                  (
                    'Gelesen',
                    [
                      for (final member in audience)
                        if (readers.contains(member.user.id))
                          shortName(member.user),
                    ].join(', '),
                  ),
                  ('Offen', waiting.join(', ')),
                ]),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class EditNews extends StatefulWidget {
  const EditNews({super.key, required this.store, this.news});

  final ClubStore store;
  final Shared<News>? news;

  @override
  State<EditNews> createState() => _EditNewsState();
}

class _EditNewsState extends State<EditNews> {
  late final _title = TextEditingController(text: widget.news?.value.title);
  late final _text = TextEditingController(text: widget.news?.value.text);
  late bool _asks = _old?.asks ?? false;
  late bool _pinned = _old?.pinned ?? false;
  late final _images = [...?_old?.images];
  late final _groups = {
    ...?_old?.groups,
    if (_old == null && _own?.length == 1) _own!.keys.single,
  };

  /// Ob alle von der Änderung erfahren.
  bool _tells = false;

  News? get _old => widget.news?.value;

  /// Die einzigen Gruppen, für die jemand schreiben darf. `null`: für alle.
  Map<String, String>? get _own =>
      widget.store.leads ? null : widget.store.ledTeams;

  Future<void> _pick() => attempt(context, () async {
    final some = await widget.store.host.pickImages();
    if (!mounted || some.isEmpty) return;
    final free = News.maxImages - _images.length;
    setState(() => _images.addAll(some.take(free)));
    if (some.length > free) {
      showNote(context, 'Höchstens ${News.maxImages} Bilder');
    }
  });

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.news == null ? 'Mitteilung schreiben' : 'Bearbeiten',
    action: widget.news == null ? 'Aushängen' : 'Speichern',
    missing: _title.text.trim().isEmpty
        ? 'Gib eine Überschrift an.'
        : _own != null && _groups.isEmpty
        ? 'Wähle eine Gruppe.'
        : null,
    onSave: (context) => attempt(
      context,
      () => widget.store.saveNews(
        News(
          _title.text.trim(),
          _text.text.trim(),
          asks: _asks,
          groups: _groups.toList(),
          pinned: _pinned,
          edition: (_old?.edition ?? 1) + (_tells ? 1 : 0),
          images: _images,
          since: widget.news?.value.since ?? widget.store.now,
        ),
        key: widget.news?.key,
      ),
    ),
    children: [
      FormText(
        key: const Key('news-title'),
        controller: _title,
        label: 'Überschrift',
        maxLength: News.maxTitle,
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        key: const Key('news-text'),
        controller: _text,
        label: 'Text',
        lines: 12,
        maxLength: News.maxText,
      ),
      if (_own ?? widget.store.teams case final groups
          when groups.isNotEmpty) ...[
        Heading(
          'Gruppen',
          hint: _own == null
              ? 'Ohne Auswahl gilt es für alle.'
              : 'Du schreibst für die Gruppen, die du leitest.',
        ),
        Choices(
          values: groups.keys,
          selected: _groups.contains,
          label: (id) => groups[id]!,
          keyOf: (id) => Key('news-group-$id'),
          onTap: (id) => setState(() {
            if (!_groups.remove(id)) _groups.add(id);
          }),
        ),
        const SizedBox(height: 8),
        Text(
          'Lesen können alle Mitglieder alles. Die Auswahl bestimmt, wem es '
          'gezeigt und gemeldet wird.',
          style: TextStyle(color: context.skin.textMuted),
        ),
      ],
      const Heading(
        'Bilder (freiwillig)',
        hint: 'Den Aufnahmeort entfernt Simul.',
      ),
      if (_images.isNotEmpty) ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, image) in _images.indexed)
              SizedBox.square(
                dimension: 96,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        context.skin.controlRadius,
                      ),
                      child: switch (image) {
                        NewImage(:final bytes) => Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                        ),
                        PluginImage() => widget.store.host.picture(image),
                      },
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: IconButton.filledTonal(
                        key: Key('news-image-gone-$i'),
                        tooltip: 'Bild entfernen',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _images.removeAt(i)),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('news-images'),
          onPressed: _images.length >= News.maxImages ? null : _pick,
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
          label: const Text('Bilder wählen'),
        ),
      ),
      const SizedBox(height: 12),
      SwitchListTile(
        key: const Key('news-pinned'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Oben anheften'),
        value: _pinned,
        onChanged: (value) => setState(() => _pinned = value),
      ),
      SwitchListTile(
        key: const Key('news-asks'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Um Bestätigung bitten'),
        subtitle: const Text(
          'Die Liste zeigt Simul nur der Aufsicht und der Gruppenleitung',
        ),
        value: _asks,
        onChanged: (value) => setState(() => _asks = value),
      ),
      if (_old != null)
        SwitchListTile(
          key: const Key('news-tells'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Änderung melden'),
          subtitle: Text(
            _asks
                ? 'Alle werden benachrichtigt und bestätigen noch einmal'
                : 'Alle werden benachrichtigt',
          ),
          value: _tells,
          onChanged: (value) => setState(() => _tells = value),
        ),
    ],
  );
}
