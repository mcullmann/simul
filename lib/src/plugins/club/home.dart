import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';

final clubCalendar = CalendarWords(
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
  mayEdit: (store) => store.leads,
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

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final all = store.news;
    final edge = store.now.subtract(const Duration(days: 90));
    final fresh = [
      for (final news in all)
        if (_older || news.value.since.isAfter(edge)) news,
    ];
    final waiting = store.waiting;
    return WithAction(
      actionKey: const Key('news-new'),
      label: 'Mitteilung schreiben',
      icon: Icons.edit_outlined,
      onPressed: store.leads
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
          const Heading('Aushang'),
          for (final news in fresh) _tile(context, news),
          if (fresh.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: EmptyHint(
                icon: Icons.campaign_outlined,
                text: store.leads
                    ? 'Hier stehen deine Mitteilungen an alle'
                    : 'Hier stehen die Mitteilungen des Vereins',
              ),
            ),
          if (fresh.length < all.length)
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
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          const SizedBox(height: 6),
          Facts([
            shortName(news.by),
            showAgo(value.since, now: store.now),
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
      final waiting = [
        for (final member in store.members)
          if (!member.invited && !readers.contains(member.user.id))
            shortName(member.user),
      ];
      return Scaffold(
        appBar: AppBar(
          title: const Text('Mitteilung'),
          actions: [
            if (store.leads)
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
              if (value.asks && read) 'von dir bestätigt',
            ]),
            const SizedBox(height: 16),
            SelectableText(
              value.text,
              style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
            ),
            // Wer etwas nicht gelesen hat, geht nur die Aufsicht etwas an.
            if (value.asks && store.leads) ...[
              const Heading('Bestätigt'),
              Panel(
                child: Details([
                  (
                    'Gelesen',
                    [
                      for (final member in store.members)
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
  late bool _asks = widget.news?.value.asks ?? false;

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
    missing: _title.text.trim().isEmpty ? 'Gib eine Überschrift an.' : null,
    onSave: (context) => attempt(
      context,
      () => widget.store.saveNews(
        News(
          _title.text.trim(),
          _text.text.trim(),
          asks: _asks,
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
      SwitchListTile(
        key: const Key('news-asks'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Um Bestätigung bitten'),
        subtitle: const Text(
          'Wer bestätigt hat, sieht nur die Aufsicht als Liste',
        ),
        value: _asks,
        onChanged: (value) => setState(() => _asks = value),
      ),
    ],
  );
}
