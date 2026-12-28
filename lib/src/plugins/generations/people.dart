import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'common.dart';
import 'offer.dart';
import 'store.dart';

class PeoplePage extends StatefulWidget {
  PeoplePage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host);

  final GenerationsStore store;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  Topic? _topic;

  GenerationsStore get store => widget.store;

  @override
  Widget build(BuildContext context) => LargeText(
    store: store,
    child: CirclePage(store: store, builder: _page),
  );

  Widget _page(BuildContext context) {
    final all = store.others;
    final others = [
      for (final other in all)
        if (_topic == null ||
            other.$1.value.roles.any((role) => role.topic == _topic))
          other,
    ];
    return PageList(
      children: [
        BoardBar(store: store, words: circles),
        LargeQuestion(store: store),
        if (store.reports.isNotEmpty) _ReportsPanel(store: store),
        _Mine(store: store),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: store.isLoading
                ? const Center(child: CircularProgressIndicator())
                : const EmptyHint(
                    icon: Icons.diversity_1_outlined,
                    text: 'Hier stehen die Einträge der anderen',
                  ),
          )
        else
          const Heading('Im Kreis'),
        if (all.length >= manyEntries || _topic != null) ...[
          Choices<Topic?>(
            values: const [null, ...Topic.values],
            selected: (topic) => topic == _topic,
            label: (topic) => topic?.label ?? 'Alle',
            keyOf: (topic) => Key('topic-${topic?.name ?? 'all'}'),
            onTap: (topic) => setState(() => _topic = topic),
          ),
          const SizedBox(height: 12),
          if (others.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Dazu steht hier gerade nichts.'),
            ),
        ],
        for (final (offer, fits) in others)
          _OfferTile(store: store, entry: offer, fits: fits),
      ],
    );
  }
}

class _Mine extends StatelessWidget {
  const _Mine({required this.store});

  final GenerationsStore store;

  Future<void> _remove(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Eintrag entfernen?',
      text: 'Gespräche und Geschichten bleiben.',
      action: 'Entfernen',
    );
    if (sure && context.mounted) await attempt(context, store.withdraw);
  }

  @override
  Widget build(BuildContext context) {
    final mine = store.mine;
    if (mine == null) {
      return Panel(
        title: 'Was möchtest du?',
        hint:
            'Mit einem kurzen Eintrag finden dich die anderen, und du siehst, '
            'wer zu dir passt.',
        child: FilledButton(
          key: const Key('offer-new'),
          onPressed: () => openLarge(context, store, EditOffer(store: store)),
          child: const Text('Eintrag anlegen'),
        ),
      );
    }
    final days = daysBetween(store.now, mine.value.until);
    return Panel(
      title: 'Dein Eintrag',
      hint: days <= 14
          ? 'Läuft ${showDayNear(mine.value.until, store.now)} ab'
          : 'Zu sehen bis ${showDay(mine.value.until, now: store.now)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mine.value.roles.map((role) => role.label).join(', '),
            style: TextStyle(color: context.skin.text),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (days <= 14)
                FilledButton(
                  key: const Key('offer-extend'),
                  onPressed: () =>
                      attempt(context, store.extend, done: 'Verlängert'),
                  child: const Text('Verlängern'),
                ),
              OutlinedButton(
                key: const Key('offer-edit'),
                onPressed: () => openLarge(
                  context,
                  store,
                  EditOffer(store: store, offer: mine.value),
                ),
                child: const Text('Bearbeiten'),
              ),
              TextButton(
                key: const Key('offer-remove'),
                onPressed: () => _remove(context),
                child: const Text('Entfernen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({
    required this.store,
    required this.entry,
    required this.fits,
  });

  final GenerationsStore store;
  final Entry<Offer> entry;
  final Set<Role> fits;

  Future<void> _write(BuildContext context) async {
    if (!await isAdult(context, store) || !context.mounted) return;
    final text = await askText(
      context,
      title: '${shortName(entry.sender)} schreiben',
      action: 'Senden',
      label: 'Ein paar Worte',
      hint: 'Wer du bist und worüber du gern reden würdest',
      maxLength: 1000,
      lines: 6,
      required: false,
    );
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.write(entry, text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final offer = entry.value;
    final name = shortName(entry.sender);
    final chat = store.chats
        .where((c) => c.peer == entry.sender.id && !c.isGroup)
        .firstOrNull;
    final here = store.mine?.value.place;
    return Panel(
      key: Key('offer-${entry.sender.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(entry.sender),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Facts([
                      if (offer.age case final age?) age.label,
                      offer.ways.map((way) => way.label).join(', '),
                      if (offer.place case final place?)
                        here == null
                            ? showPlace(place)
                            : '${place.name}, ${showDistance(here, place)}',
                    ], lines: 3),
                  ],
                ),
              ),
              CircleMenu(store: store, card: entry.card),
            ],
          ),
          if (fits.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Tag('Passt zu deinem Eintrag', strong: true),
          ],
          const SizedBox(height: 4),
          for (final role in offer.roles)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(role.icon, size: 20, color: skin.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      fits.contains(role) ? role.fit(name) : role.sentence,
                      style: TextStyle(
                        color: skin.text,
                        height: 1.35,
                        fontWeight: fits.contains(role)
                            ? FontWeight.w700
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (offer.topics.isNotEmpty) ...[
            const SizedBox(height: 10),
            EmojiText(offer.topics, style: TextStyle(color: skin.text)),
          ],
          if (offer.about.isNotEmpty) ...[
            const SizedBox(height: 8),
            EmojiText(
              offer.about,
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton(
            key: Key('write-${entry.sender.id}'),
            onPressed: chat == null
                ? () => _write(context)
                : () => store.host.openChat(chat.id),
            child: Text(chat == null ? 'Schreiben' : 'Zum Gespräch'),
          ),
        ],
      ),
    );
  }
}

/// Der eigene Eintrag in drei kurzen Schritten.
class EditOffer extends StatefulWidget {
  const EditOffer({super.key, required this.store, this.offer});

  final GenerationsStore store;
  final Offer? offer;

  @override
  State<EditOffer> createState() => _EditOfferState();
}

class _EditOfferState extends State<EditOffer> {
  late Offer _offer =
      widget.offer ??
      Offer(ways: const {Way.text, Way.call}, until: widget.store.now);
  late final _topics = TextEditingController(text: _offer.topics);
  late final _about = TextEditingController(text: _offer.about);
  late final Set<String> _boards = widget.offer == null
      ? {?widget.store.boards.firstOrNull?.id}
      : {for (final own in widget.store.ownOffers) own.boardId};
  final _scroll = ScrollController();
  int _step = 0;
  bool _busy = false;

  static const _last = 2;

  @override
  void dispose() {
    _topics.dispose();
    _about.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Set<T> _toggle<T>(Set<T> all, T value) =>
      all.contains(value) ? ({...all}..remove(value)) : {...all, value};

  bool get _forAnyone => _boards.any(widget.store.isForAnyone);

  String? get _missing => switch (_step) {
    0 => _offer.roles.isEmpty ? 'Wähle, was du möchtest.' : null,
    1 => _offer.missing,
    _ => _boards.isEmpty ? 'Wähle einen Kreis.' : null,
  };

  Future<void> _next() async {
    if (_missing case final missing?) return showNote(context, missing);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (_step < _last) return setState(() => _step++);
    final (topics, about) = (_topics.text.trim(), _about.text.trim());
    if (!await isAdult(context, widget.store) || !mounted) return;
    if (!await checkPersonal(context, '$topics\n$about') || !mounted) return;
    setState(() => _busy = true);
    final done = await attempt(
      context,
      () => widget.store.save(
        _offer.copyWith(topics: topics, about: about),
        _boards,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) setState(() => _step--);
    },
    child: Scaffold(
      appBar: AppBar(title: Text('Dein Eintrag, ${_step + 1} von 3')),
      body: KeyedSubtree(
        key: ValueKey(_step),
        child: PageList(
          width: 620,
          children: switch (_step) {
            0 => _roles(),
            1 => _ways(),
            _ => _words(),
          },
        ),
      ),
      bottomNavigationBar: BottomActions(
        width: 620,
        note: _missing,
        secondary: _step == 0
            ? null
            : OutlinedButton(
                key: const Key('offer-back'),
                onPressed: _busy ? null : () => setState(() => _step--),
                child: const Text('Zurück'),
              ),
        primary: FilledButton(
          key: const Key('offer-next'),
          onPressed: _busy ? null : _next,
          child: Text(_step == _last ? 'Veröffentlichen' : 'Weiter'),
        ),
      ),
    ),
  );

  List<Widget> _roles() => [
    const Heading('Was möchtest du?', hint: 'Mehreres ist möglich.'),
    for (final role in Role.values)
      CheckboxListTile(
        key: Key('role-${role.name}'),
        contentPadding: EdgeInsets.zero,
        secondary: Icon(role.icon),
        title: Text(role.sentence),
        value: _offer.roles.contains(role),
        onChanged: (_) => setState(
          () => _offer = _offer.copyWith(roles: _toggle(_offer.roles, role)),
        ),
      ),
  ];

  List<Widget> _ways() => [
    const Heading('Wie möchtet ihr reden?'),
    Choices(
      values: Way.values,
      selected: _offer.ways.contains,
      label: (way) => way.label,
      icon: (way) => way.icon,
      keyOf: (way) => Key('way-${way.name}'),
      onTap: (way) => setState(
        () => _offer = _offer.copyWith(ways: _toggle(_offer.ways, way)),
      ),
    ),
    if (_offer.ways.contains(Way.meet)) ...[
      const SizedBox(height: 12),
      PlaceField(
        host: widget.store.host,
        value: _offer.place,
        onChanged: (place) =>
            setState(() => _offer = _offer.copyWith(place: () => place)),
      ),
    ],
    const Heading('Dein Alter', hint: 'Freiwillig, nur ungefähr'),
    Choices(
      values: AgeBand.values,
      selected: (age) => age == _offer.age,
      label: (age) => age.label,
      keyOf: (age) => Key('age-${age.name}'),
      onTap: (age) => setState(
        () =>
            _offer = _offer.copyWith(age: () => age == _offer.age ? null : age),
      ),
    ),
  ];

  List<Widget> _words() => [
    const Heading('Worüber redest du gern?', hint: 'Freiwillig'),
    FormText(
      key: const Key('offer-topics'),
      controller: _topics,
      label: 'Themen',
      hint: 'Eisenbahn, Garten, Nähen',
      maxLength: Offer.maxTopics,
      lines: 2,
    ),
    FormText(
      key: const Key('offer-about'),
      controller: _about,
      label: 'Über dich',
      helper: 'Adresse, Telefonnummer und Vermögen gehören nicht hierher.',
      maxLength: Offer.maxAbout,
      lines: 6,
    ),
    if (widget.store.boards.length > 1) ...[
      const Heading('In welche Kreise?'),
      Choices(
        values: widget.store.boards,
        selected: (board) => _boards.contains(board.id),
        label: (board) => board.name,
        keyOf: (board) => Key('offer-board-${board.id}'),
        onTap: (board) => setState(() {
          if (!_boards.remove(board.id)) _boards.add(board.id);
        }),
      ),
    ],
    const SizedBox(height: 16),
    if (_forAnyone)
      const Notice(
        key: Key('offer-anyone'),
        icon: Icons.groups_outlined,
        text:
            'In einen offenen Kreis kommt jeder hinein, auch wer nichts Gutes '
            'will. Dort stehen dein Alter und dein Ort deshalb nicht. Nenn sie '
            'erst, wenn du jemanden kennst.',
      )
    else
      const Notice(
        text:
            'Deinen Namen, deine Matrix-ID und diesen Eintrag sehen alle im '
            'Kreis.',
      ),
  ];
}

class _ReportsPanel extends StatelessWidget {
  const _ReportsPanel({required this.store});

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => Panel(
    title: store.reports.length == 1
        ? 'Eine Meldung aus deinem Kreis'
        : '${store.reports.length} Meldungen aus deinen Kreisen',
    child: OutlinedButton(
      key: const Key('reports-open'),
      onPressed: () => openLarge(context, store, ReportsPage(store: store)),
      child: const Text('Ansehen'),
    ),
  );
}

/// Was Mitglieder der Ansprechperson gemeldet haben.
class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key, required this.store});

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Meldungen')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final reports = store.reports;
        final outside = reports.where((r) => !r.isMember).toList();
        return PageList(
          children: [
            if (reports.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.flag_outlined,
                  text: 'Hier stehen Meldungen aus deinen Kreisen',
                ),
              ),
            for (final report in reports)
              if (report.isMember) _tile(context, report),
            if (outside.isNotEmpty)
              const Heading(
                'Von Leuten, die nicht im Kreis sind',
                hint: 'Sie sind schon gegangen oder waren nie dabei.',
              ),
            for (final report in outside) _tile(context, report),
          ],
        );
      },
    ),
  );

  Widget _tile(BuildContext context, Report report) {
    final skin = context.skin;
    final card = report.card;
    return Panel(
      key: Key('report-${report.signal.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Facts([report.board.name, showAgo(report.signal.at, now: store.now)]),
          const SizedBox(height: 8),
          Text('${shortName(report.from)} meldet:'),
          SelectableText(
            report.from.id,
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 4),
          EmojiText('„${report.reason}“', style: TextStyle(color: skin.text)),
          const SizedBox(height: 10),
          Text(
            card == null
                ? 'Der Eintrag ist nicht mehr da oder noch nicht geladen.'
                : 'Eintrag von ${shortName(card.sender)}:',
            style: TextStyle(color: skin.textMuted),
          ),
          if (card != null)
            EmojiText(
              '„${{'t': card.text}.text('t', 600)}“',
              style: TextStyle(color: skin.text),
            ),
          Row(
            children: [
              TextButton(
                key: Key('report-done-${report.signal.id}'),
                onPressed: () =>
                    attempt(context, () => store.finishReport(report)),
                child: const Text('Erledigt'),
              ),
              const Spacer(),
              if (card != null) CircleMenu(store: store, card: card),
            ],
          ),
        ],
      ),
    );
  }
}
