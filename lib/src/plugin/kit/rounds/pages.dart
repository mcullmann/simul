import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'area.dart';
import 'coming.dart';
import 'filter.dart';
import 'round.dart';
import 'store.dart';
import 'talk.dart';

/// Was auf den Tafeln ansteht, das Nächste zuerst. Themen und Entfernung lassen
/// sich eingrenzen, gewertet wird nichts.
class RoundsPage extends StatefulWidget {
  const RoundsPage({super.key, required this.area, required this.host});

  final RoundArea area;
  final PluginHost host;

  @override
  State<RoundsPage> createState() => _RoundsPageState();
}

class _RoundsPageState extends State<RoundsPage> {
  late final _store = widget.area.storeOf(widget.host);
  RoundFilter _filter = const RoundFilter();

  Future<void> _choose() async {
    final filter = await openSheet<RoundFilter>(
      context,
      FilterSheet(area: widget.area, host: widget.host, filter: _filter),
    );
    if (filter != null && mounted) setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) => RoundStart(
    area: widget.area,
    store: _store,
    builder: (context) {
      final area = widget.area;
      final rounds = _store.rounds;
      final invited = _store.invitedTo;
      final shown = [
        for (final round in rounds)
          if (_filter.passes(area, round.value, _store.now)) round,
      ];
      return WithAction(
        actionKey: const Key('round-new'),
        label: area.offerLabel,
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, area.editRound(_store)),
        child: PageList(
          children: [
            BoardBar(
              key: const Key('round-boards'),
              store: _store,
              words: area.boards,
            ),
            if (invited.isNotEmpty) ...[
              const Heading('Einladungen'),
              for (final round in invited)
                RoundTile(area: area, store: _store, round: round),
            ],
            if (rounds.length > 1 || !_filter.isEmpty)
              _QuickFilter(
                area: area,
                rounds: rounds,
                filter: _filter,
                onChanged: (filter) => setState(() => _filter = filter),
                onMore: _choose,
              ),
            ...roundsByDay(area, _store, shown),
            if (rounds.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(icon: area.icon, text: area.empty),
              )
            else if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.filter_alt_off_outlined,
                  text: 'Dazu steht gerade nichts an der Tafel',
                  action: 'Alles zeigen',
                  onAction: () => setState(() => _filter = const RoundFilter()),
                ),
              )
            else
              const ListEnd(),
          ],
        ),
      );
    },
  );
}

/// Über der Liste: Tage und Themen zum Antippen, alles Weitere im Blatt. Es
/// stehen nur Themen da, zu denen es etwas gibt.
class _QuickFilter extends StatelessWidget {
  const _QuickFilter({
    required this.area,
    required this.rounds,
    required this.filter,
    required this.onChanged,
    required this.onMore,
  });

  final RoundArea area;
  final List<Entry<Round>> rounds;
  final RoundFilter filter;
  final ValueChanged<RoundFilter> onChanged;
  final VoidCallback onMore;

  static Set<T> _toggled<T>(Set<T> set, T value) =>
      set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  @override
  Widget build(BuildContext context) {
    final offered = {for (final round in rounds) round.value.topic};
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        spacing: 8,
        children: [
          ActionChip(
            key: const Key('round-filter'),
            avatar: const Icon(Icons.tune, size: 18),
            label: Text(
              filter.count == 0 ? 'Filter' : 'Filter (${filter.count})',
            ),
            tooltip: 'Suchen und eingrenzen',
            onPressed: onMore,
          ),
          for (final days in NearDays.values)
            FilterChip(
              key: Key('quick-${days.name}'),
              label: Text(days.label),
              selected: filter.near.contains(days),
              onSelected: (_) =>
                  onChanged(filter.copyWith(near: _toggled(filter.near, days))),
            ),
          for (final topic in area.topics.keys)
            if (offered.contains(topic) || filter.topics.contains(topic))
              FilterChip(
                key: Key('quick-$topic'),
                label: Text(area.topicName(topic)),
                selected: filter.topics.contains(topic),
                onSelected: (_) => onChanged(
                  filter.copyWith(topics: _toggled(filter.topics, topic)),
                ),
              ),
        ],
      ),
    );
  }
}

/// Runden mit einer Überschrift je Tag, Regelmäßiges am Ende.
List<Widget> roundsByDay(
  RoundArea area,
  RoundStore store,
  List<Entry<Round>> rounds, {
  String? Function(Entry<Round> round)? extra,
}) {
  Widget tile(Entry<Round> round) => RoundTile(
    area: area,
    store: store,
    round: round,
    extra: extra?.call(round),
  );
  final now = store.now;
  final regular = [
    for (final round in rounds)
      if (round.value.isRegular) round,
  ];
  DateTime? day;
  return [
    for (final round in rounds)
      if (!round.value.isRegular) ...[
        if (dayOf(round.value.start) != day)
          Heading(_dayName(day = dayOf(round.value.start), now)),
        tile(round),
      ],
    if (regular.isNotEmpty) const Heading('Regelmäßig'),
    for (final round in regular) tile(round),
  ];
}

String _dayName(DateTime day, DateTime now) {
  final name = showDayNear(day, now);
  return name[0].toUpperCase() + name.substring(1);
}

/// Sagt, dass eine Liste hier wirklich aufhört.
class ListEnd extends StatelessWidget {
  const ListEnd({super.key, this.text = 'Das ist alles.'});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: context.skin.textMuted, fontSize: 13),
    ),
  );
}

/// Zeigt die Tafeln, solange es keine gibt.
class RoundStart extends StatelessWidget {
  const RoundStart({
    super.key,
    required this.area,
    required this.store,
    required this.builder,
  });

  final RoundArea area;
  final RoundStore store;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: BoardsView(store: store, words: area.boards, isStart: true),
    builder: builder,
  );
}

/// Eine Runde in einer Liste.
class RoundTile extends StatelessWidget {
  const RoundTile({
    super.key,
    required this.area,
    required this.store,
    required this.round,
    this.extra,
  });

  final RoundArea area;
  final RoundStore store;
  final Entry<Round> round;

  /// Eine weitere Angabe, etwa der Umweg.
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final requests = round.isOwn ? store.requestsFor(round).length : 0;
    final state = _state(requests);
    final own = area.tileBody(context, store, round);
    return Panel(
      key: Key('round-${round.id}'),
      padding: own == null ? EdgeInsets.zero : const EdgeInsets.all(16),
      onTap: () => openPage<void>(
        context,
        RoundPage(area: area, store: store, id: round.id),
      ),
      child: own == null
          ? _body(context, state)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [own, if (state != null) Tag(state, strong: true)],
            ),
    );
  }

  Widget _body(BuildContext context, String? state) {
    final skin = context.skin;
    final value = round.value;
    final image = round.card.images.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (image != null)
          SizedBox(height: 150, child: store.host.picture(image)),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              store.host.avatar(round.sender),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    EmojiText(
                      value.title,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 17,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        value.isRegular
                            ? value.when(store.now)
                            : '${value.hours} Uhr',
                        if (value.place case final place?) showPlace(place),
                      ].join(' · '),
                      style: TextStyle(color: skin.text, fontSize: 15),
                    ),
                    Text(
                      '${round.isOwn ? 'Von dir' : shortName(round.sender)}'
                      ' · ${showSeats(value)}',
                      style: TextStyle(color: skin.text, fontSize: 15),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          area.topicIcon(value.topic),
                          size: 18,
                          color: skin.accent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Facts(
                            [
                              area.topicName(value.topic),
                              ...area.facts(value),
                              extra,
                              if (value.lacking > 0)
                                'ab ${value.least} Personen',
                              if (store.boards.length > 1)
                                store.board(round.boardId)?.name,
                            ],
                            // Große Schrift braucht für dasselbe mehr Zeilen.
                            lines:
                                MediaQuery.textScalerOf(context).scale(10) > 13
                                ? 4
                                : 2,
                          ),
                        ),
                      ],
                    ),
                    if (state != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Tag(state, strong: true),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _state(int requests) => round.value.cancelled
      ? 'Abgesagt'
      : requests > 0
      ? requests == 1
            ? '1 Anfrage'
            : '$requests Anfragen'
      : switch (store.asked(round)) {
          AskState.sent =>
            store.isWaiting(round) ? 'Auf der Warteliste' : 'Angefragt',
          AskState.joined => 'Du bist dabei',
          AskState.declined || null => null,
        };
}

/// Eine Runde mit allem, was darin zu entscheiden ist.
class RoundPage extends StatelessWidget {
  const RoundPage({
    super.key,
    required this.area,
    required this.store,
    required this.id,
  });

  final RoundArea area;
  final RoundStore store;
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final round = store.round(id);
      if (round == null) {
        return Scaffold(
          appBar: AppBar(),
          body: EmptyHint(
            icon: area.icon,
            text: 'Das steht nicht mehr an der Tafel',
          ),
        );
      }
      final open = round.value.isOpen(store.now);
      final group = store.groupOf(round);
      return _WithMeet(
        host: store.host,
        group: group,
        owner: round.sender.id,
        builder: (context, meet, was) =>
            _page(context, round, open, group, meet, was),
      );
    },
  );

  Widget _page(
    BuildContext context,
    Entry<Round> round,
    bool open,
    PluginChat? group,
    Meet? meet,
    Slot? was,
  ) {
    final skin = context.skin;
    final value = round.value;
    final now = store.now;
    final spot = round.isOwn ? store.spotOf(round.key) : meet?.spot ?? '';
    final joined = round.isOwn || group != null;
    final others = joined || !open
        ? const <Entry<Round>>[]
        : store.clashes(value, except: round.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(area.topicName(value.topic)),
        actions: [
          CardMenu(
            host: store.host,
            card: round.card,
            moderates: store.moderates(round.boardId),
            onGone: () => Navigator.maybePop(context),
            onRemove: (card) => round.isOwn
                ? store.discard(
                    round,
                    text: area.asText(value.copyWith(cancelled: true), now),
                  )
                : store.removeCard(card),
            own: [
              if (open)
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    area.editRound(store, entry: round),
                  ),
                ),
              ...area.ownMenu(context, store, round),
              (
                Icons.replay,
                'Noch einmal anbieten',
                () => openPage<bool>(
                  context,
                  area.editRound(store, template: value),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _actions(context, round, open, group),
      body: PageList(
        children: [
          if (round.card.images.firstOrNull case final image?)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(skin.cardRadius),
                child: SizedBox(height: 220, child: store.host.picture(image)),
              ),
            ),
          SelectableText(
            value.title,
            style: TextStyle(
              color: skin.text,
              fontSize: 23,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              store.host.avatar(round.sender, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Facts([
                  round.isOwn ? 'Von dir' : 'Von ${shortName(round.sender)}',
                  showAgo(round.since, now: now),
                ]),
              ),
            ],
          ),
          if (value.cancelled)
            const Notice(text: 'Abgesagt.', strong: true)
          else if (!open)
            Notice(
              text: value.closed
                  ? 'Es werden keine Anfragen mehr angenommen.'
                  : 'Das hat schon begonnen.',
            ),
          if (store.host.canSaveFile && store.calendarIsOld(round, spot: spot))
            Notice(
              key: const Key('calendar-old'),
              icon: Icons.event_repeat_outlined,
              text: 'Die gespeicherte Kalenderdatei stimmt nicht mehr.',
              actions: [
                TextButton(
                  key: const Key('calendar-again'),
                  onPressed: () => _calendar(context, round, spot),
                  child: const Text('Neu speichern'),
                ),
              ],
            ),
          if (others.isNotEmpty)
            Notice(
              key: const Key('round-clash'),
              icon: Icons.event_busy_outlined,
              text:
                  'Zur selben Zeit hast du schon etwas vor: '
                  '${others.map((r) => '${r.value.title} '
                      '(${r.value.when(now)})').join(', ')}',
            ),
          const SizedBox(height: 16),
          ?area.head(context, store, round),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                _Line(
                  icon: Icons.event_outlined,
                  label: 'Wann',
                  value: value.when(now),
                  note: switch (was) {
                    final was? => 'Verlegt, bisher ${was.plainWhen(now)}',
                    null => value.skips(now),
                  },
                  action: joined && !value.cancelled && store.host.canSaveFile
                      ? IconButton(
                          key: const Key('round-calendar'),
                          tooltip: 'In den Kalender',
                          icon: const Icon(Icons.event_available_outlined),
                          onPressed: () => _calendar(context, round, spot),
                        )
                      : null,
                ),
                if ((area.placeLabel, value.place) case (
                  final label?,
                  final place?,
                ))
                  _Line(
                    icon: Icons.map_outlined,
                    label: label,
                    value: 'Gebiet ${showPlace(place)}',
                  ),
                if (joined && spot.isNotEmpty)
                  _Line(
                    icon: Icons.place_outlined,
                    label: area.spotLabelFor(value),
                    value: spot,
                    note: 'Sehen nur die Zugesagten',
                    action: IconButton(
                      key: const Key('round-map'),
                      tooltip: 'Auf der Karte zeigen',
                      icon: const Icon(Icons.near_me_outlined),
                      onPressed: () => _map(context, value, spot),
                    ),
                  ),
                _Line(
                  icon: Icons.groups_outlined,
                  label: 'Plätze',
                  value: area.seatsLabel(value),
                  note: value.least == null
                      ? null
                      : value.lacking > 0
                      ? 'Findet ab ${value.least} Personen statt, '
                            '${_lacking(value)}'
                      : 'Mindestzahl von ${value.least} erreicht',
                ),
              ],
            ),
          ),
          if (area.details(value) case final more
              when more.any((row) => row.$2?.isNotEmpty ?? false))
            Panel(child: Details(more)),
          if (value.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText(
              value.text,
              style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
            ),
            const SizedBox(height: 12),
          ],
          ...area.extras(context, store, round),
          if (group != null && !value.cancelled) ...[
            const Heading('Wer dabei ist'),
            ComingList(
              host: store.host,
              chatId: group.id,
              what: value,
              now: now,
              owner: round.sender.id,
              onExclude: round.isOwn
                  ? (context, user) => _exclude(context, round, user)
                  : null,
            ),
          ],
          if (round.isOwn)
            ..._own(context, round, open)
          else ...[
            if (group == null && open) ...[
              Text(
                'Den genauen ${area.spotLabelFor(value)} siehst du nach der Zusage. Deine '
                'Anfrage sieht nur ${shortName(round.sender)}.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              ...area.advice(context, store, value),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _calendar(
    BuildContext context,
    Entry<Round> round,
    String spot,
  ) => openSheet<void>(
    context,
    _CalendarSheet(area: area, store: store, round: round, spot: spot),
  );

  /// Zeigt vorher, was an die Karte geht. „Tisch auf Anna“ muss niemand wissen.
  Future<void> _map(BuildContext context, Round round, String spot) async {
    final place = round.place;
    final address = await askText(
      context,
      title: 'Auf der Karte zeigen',
      action: 'Karte öffnen',
      label: 'Adresse',
      note:
          'Der Anbieter der Karte erfährt, was hier steht. Lass Namen und '
          'Hinweise weg.',
      initial: place == null || spot.contains(place.name)
          ? spot
          : '$spot, ${place.postcode} ${place.name}',
      lines: 2,
    );
    if (address == null || !context.mounted) return;
    await attempt(context, () async {
      if (!await store.host.openMap(address) && context.mounted) {
        showNote(context, 'Der Link zur Karte ist kopiert.');
      }
    });
  }

  Widget? _actions(
    BuildContext context,
    Entry<Round> round,
    bool open,
    PluginChat? group,
  ) {
    if (group != null) {
      return BottomActions(
        secondary: round.isOwn || round.value.cancelled
            ? null
            : OutlinedButton(
                key: const Key('round-out'),
                onPressed: () => leaveRound(context, store, group, round),
                child: const Text('Absagen'),
              ),
        primary: FilledButton(
          key: const Key('round-chat'),
          onPressed: () {
            Navigator.of(context).popUntil((route) => route.isFirst);
            store.host.openChat(group.id);
          },
          child: const Text('Zum Gespräch'),
        ),
      );
    }
    if (round.isOwn || !open) return null;
    return switch (store.asked(round)) {
      AskState.sent => BottomActions(
        note: store.isWaiting(round) ? 'Auf der Warteliste' : 'Angefragt',
        primary: OutlinedButton(
          key: const Key('round-out'),
          onPressed: () => attempt(context, () => store.withdraw(round)),
          child: Text(
            store.isWaiting(round)
                ? 'Nicht mehr warten'
                : 'Anfrage zurückziehen',
          ),
        ),
      ),
      AskState.declined => const BottomActions(
        primary: Text('Diesmal klappt es nicht.'),
      ),
      _ => BottomActions(
        note: round.value.isFull ? 'Zurzeit voll' : null,
        primary: FilledButton(
          key: const Key('round-ask'),
          onPressed: () =>
              openSheet<void>(context, _AskSheet(area, store, round)),
          child: Text(
            round.value.isFull ? 'Auf die Warteliste' : area.askLabel,
          ),
        ),
      ),
    };
  }

  Future<void> _exclude(
    BuildContext context,
    Entry<Round> round,
    PluginUser user,
  ) async {
    final sure = await confirm(
      context,
      title: '${shortName(user)} ausschließen?',
      text:
          'Der Platz wird frei. Was bisher in der Gruppe stand, auch der '
          'Treffpunkt, kann ${shortName(user)} weiterhin kennen.',
      action: 'Ausschließen',
    );
    if (!sure || !context.mounted) return;
    final done = await attempt(context, () => store.exclude(round, user.id));
    if (!done || !context.mounted || store.spotOf(round.key).isEmpty) return;
    await openSheet<void>(
      context,
      SpotSheet(
        area: area,
        store: store,
        round: round,
        hint:
            '${shortName(user)} kennt den bisherigen. Einen neuen lesen nur '
            'noch die anderen.',
      ),
    );
  }

  static String _lacking(Round round) => round.lacking == 1
      ? 'eine Person fehlt noch'
      : '${round.lacking} fehlen noch';

  List<Widget> _own(BuildContext context, Entry<Round> round, bool open) {
    final all = store.requestsFor(round);
    final requests = all.where(store.hasRoom).toList();
    final waiting = [
      for (final request in all)
        if (!store.hasRoom(request)) request,
    ];
    final wishes = open ? store.wishesFor(round) : const <Entry<Wish>>[];
    return [
      if (open && store.expires(round))
        Notice(
          key: const Key('round-expires'),
          icon: Icons.event_repeat_outlined,
          text:
              'Steht noch bis ${showDay(round.value.until!, now: store.now)} '
              'an der Tafel.',
          actions: [
            TextButton(
              key: const Key('round-extend'),
              onPressed: () => attempt(context, () => store.extend(round)),
              child: const Text('Verlängern'),
            ),
          ],
        ),
      if (requests.isNotEmpty) const Heading('Anfragen'),
      for (final request in requests)
        RequestPanel(area: area, store: store, request: request),
      if (waiting.isNotEmpty)
        const Heading(
          'Warteliste',
          hint:
              'In der Reihenfolge des Eingangs. Wird ein Platz frei, erfährst '
              'du es und entscheidest selbst.',
        ),
      for (final request in waiting)
        RequestPanel(area: area, store: store, request: request),
      if (all.isEmpty && open)
        Text(
          'Anfragen stehen hier und unter „Meine“.',
          style: TextStyle(color: context.skin.textMuted),
        ),
      if (wishes.isNotEmpty) ...[
        Heading(
          'Dazu passt',
          hint: 'Wer eingeladen ist und anfragt, ist sofort dabei.',
        ),
        for (final wish in wishes)
          WishTile(area: area, store: store, wish: wish, round: round),
      ],
      if (open) ...[
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('round-close'),
              onPressed: () => attempt(
                context,
                () => store.change(
                  round,
                  round.value.copyWith(closed: true),
                  text: round.card.text,
                ),
                done: 'Es werden keine Anfragen mehr angenommen',
              ),
              child: const Text('Keine Anfragen mehr'),
            ),
            TextButton(
              key: const Key('round-cancel'),
              onPressed: () => _cancel(context, round),
              child: const Text('Absagen'),
            ),
          ],
        ),
      ] else if (round.value.closed && !round.value.cancelled) ...[
        const SizedBox(height: 18),
        OutlinedButton(
          key: const Key('round-reopen'),
          onPressed: () => attempt(
            context,
            () => store.change(
              round,
              round.value.copyWith(closed: false),
              text: round.card.text,
            ),
          ),
          child: const Text('Wieder öffnen'),
        ),
      ],
    ];
  }

  Future<void> _cancel(BuildContext context, Entry<Round> round) async {
    final sure = await confirm(
      context,
      title: '${round.value.title} absagen?',
      text:
          'Der Eintrag verschwindet von der Tafel. Wer schon zugesagt hat, '
          'liest die Absage im Gespräch.',
      action: 'Absagen',
    );
    if (!sure || !context.mounted) return;
    final cancelled = round.value.copyWith(cancelled: true);
    await attempt(
      context,
      () => store.cancel(round, text: area.asText(cancelled, store.now)),
    );
  }
}

/// Die Karte mit Ort und Zeit aus der Gruppe, sobald man in ihr ist, und die
/// alte Zeit, wenn man einer Verlegung noch zustimmen muss.
class _WithMeet extends StatelessWidget {
  const _WithMeet({
    required this.host,
    required this.group,
    required this.owner,
    required this.builder,
  });

  final PluginHost host;
  final PluginChat? group;
  final String owner;
  final Widget Function(BuildContext context, Meet? meet, Slot? was) builder;

  @override
  Widget build(BuildContext context) => switch (group) {
    null => builder(context, null, null),
    final group => ChatCards(
      host: host,
      chatId: group.id,
      builder: (context, cards) {
        final meet = Meet.latest(cards, owner)?.$2;
        final me = host.me.id;
        return builder(
          context,
          meet,
          meet?.movedFor(me, lastArrival(cards, me)),
        );
      },
    ),
  };
}

/// Eine wichtige Angabe mit Symbol und, wo es etwas zu tun gibt, einem Knopf.
class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.label,
    required this.value,
    this.note,
    this.action,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? note;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final small = TextStyle(color: skin.textMuted, fontSize: 13);
    return Row(
      children: [
        Icon(icon, color: skin.accent, size: 22),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: small),
              SelectableText(
                value,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 16,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (note case final note?) Text(note, style: small),
            ],
          ),
        ),
        ?action,
      ],
    );
  }
}

/// Speichert den Termin als Kalenderdatei.
class _CalendarSheet extends StatefulWidget {
  const _CalendarSheet({
    required this.area,
    required this.store,
    required this.round,
    required this.spot,
  });

  final RoundArea area;
  final RoundStore store;
  final Entry<Round> round;
  final String spot;

  @override
  State<_CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<_CalendarSheet> {
  late bool _withSpot = widget.store.spotInCalendar(widget.round);

  Future<void> _save() async {
    var saved = false;
    final done = await attempt(context, () async {
      saved = await widget.store.saveCalendar(
        widget.round,
        fileName: '${widget.area.one}.ics',
        spot: _withSpot ? widget.spot : '',
      );
    });
    if (!done || !saved || !mounted) return;
    showNote(context, 'Gespeichert. Öffne die Datei mit deinem Kalender.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(
        'In den Kalender',
        hint: widget.round.value.isRegular
            ? 'Die Datei enthält Titel und Zeiten der Termine, solange sie an '
                  'der Tafel stehen.'
            : 'Die Datei enthält Titel und Zeit, aber keine Namen.',
      ),
      if (widget.spot.isNotEmpty)
        SwitchListTile(
          key: const Key('calendar-spot'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${widget.area.spotLabelFor(widget.round.value)} eintragen',
          ),
          subtitle: const Text(
            'Viele Kalender gleichen sich mit einer Cloud ab. Deren Betreiber '
            'liest die Adresse dann mit.',
          ),
          value: _withSpot,
          onChanged: (value) => setState(() => _withSpot = value),
        ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('calendar-save'),
        onPressed: _save,
        child: const Text('Datei speichern'),
      ),
    ],
  );
}

class _AskSheet extends StatefulWidget {
  const _AskSheet(this.area, this.store, this.round);

  final RoundArea area;
  final RoundStore store;
  final Entry<Round> round;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _note = TextEditingController();
  late final _more = {...widget.area.askStart(widget.store, widget.round)};
  int _seats = 1;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round.value;
    final free = round.freeIn(widget.store.partsOf(round, _more));
    final most = free.clamp(1, 4);
    final seats = _seats.clamp(1, most);
    final missing = widget.area.askMissing(widget.round, _more);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(widget.area.askLabel),
        ...widget.area.advice(context, widget.store, round),
        ...widget.area.askFields(
          context,
          widget.store,
          widget.round,
          _more,
          () => setState(() {}),
        ),
        FormText(
          key: const Key('ask-note'),
          controller: _note,
          label: 'Nachricht (freiwillig)',
          hint: widget.area.askHint,
          lines: 4,
          maxLength: 300,
        ),
        if (widget.area.severalSeats && most > 1) ...[
          const Heading('Personen'),
          Choices(
            values: [for (var i = 1; i <= most; i++) i],
            selected: (n) => n == seats,
            label: (n) => '$n',
            keyOf: (n) => Key('ask-seats-$n'),
            onTap: (n) => setState(() => _seats = n),
          ),
        ],
        if (missing ??
                (free == 0 && !round.isFull
                    ? 'Dafür ist gerade alles belegt. Du kommst auf die '
                          'Warteliste.'
                    : null)
            case final hint?) ...[
          const SizedBox(height: 12),
          Text(hint, style: TextStyle(color: context.skin.textMuted)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('ask-send'),
          onPressed: _busy || missing != null
              ? null
              : () async {
                  setState(() => _busy = true);
                  final done = await attempt(
                    context,
                    () => widget.store.ask(
                      widget.round,
                      note: _note.text.trim(),
                      seats: seats,
                      more: _more,
                    ),
                    done: 'Anfrage gesendet',
                  );
                  if (!context.mounted) return;
                  if (done) {
                    Navigator.pop(context);
                  } else {
                    setState(() => _busy = false);
                  }
                },
          child: const Text('Anfragen'),
        ),
      ],
    );
  }
}

/// Eine Anfrage zum Entscheiden.
class RequestPanel extends StatefulWidget {
  const RequestPanel({
    super.key,
    required this.area,
    required this.store,
    required this.request,
    this.named = false,
  });

  final RoundArea area;
  final RoundStore store;
  final Request request;

  /// Nennt auch, worum es geht.
  final bool named;

  @override
  State<RequestPanel> createState() => _RequestPanelState();
}

class _RequestPanelState extends State<RequestPanel> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    await attempt(context, action);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final request = widget.request;
    final store = widget.store;
    final user = store.person(request.userId);
    final wish = store.wishes
        .where(
          (w) =>
              w.sender.id == request.userId &&
              (!store.manyWishes ||
                  store.matches(request.round.value, w.value)),
        )
        .firstOrNull;
    final fits = store.hasRoom(request);
    return Panel(
      key: Key('request-${request.userId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(user, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shortName(user),
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Facts([
                      if (widget.named) request.round.value.title,
                      if (request.seats > 1) '${request.seats} Personen',
                      showAgo(request.signal.at, now: store.now),
                    ]),
                  ],
                ),
              ),
            ],
          ),
          if (widget.area.askFacts(request.round.value, request.more)
              case final facts when facts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              facts.join('\n'),
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          if (request.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            EmojiText(
              request.note,
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          if (wish != null) ...[
            const SizedBox(height: 6),
            Facts([
              widget.area.wishTitle(wish.value),
              ...widget.area.wishFacts(wish.value),
            ]),
          ],
          if (!fits) ...[
            const SizedBox(height: 6),
            Text(
              'Zurzeit ist nicht genug Platz.',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: Key('accept-${request.userId}'),
                onPressed: _busy || !fits
                    ? null
                    : () => _run(() => store.accept(request)),
                child: const Text('Zusagen'),
              ),
              OutlinedButton(
                key: Key('decline-${request.userId}'),
                onPressed: _busy
                    ? null
                    : () => _run(() => store.decline(request)),
                child: const Text('Ablehnen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ein Gesuch in einer Liste. Mit [round] kann man dazu einladen.
class WishTile extends StatelessWidget {
  const WishTile({
    super.key,
    required this.area,
    required this.store,
    required this.wish,
    this.round,
  });

  final RoundArea area;
  final RoundStore store;
  final Entry<Wish> wish;
  final Entry<Round>? round;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = wish.value;
    final invited = round != null && store.isInvited(round!, wish.sender.id);
    return Panel(
      key: Key('wish-${wish.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          store.host.avatar(wish.sender, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  wish.isOwn ? 'Du' : shortName(wish.sender),
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
                Text(
                  area.wishTitle(value),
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
                    style: TextStyle(color: skin.text, height: 1.4),
                  ),
                ],
                const SizedBox(height: 6),
                Facts([
                  ...area.wishFacts(value),
                  for (final time in value.times) time.label,
                  if (value.place case final place?) showPlace(place),
                  if (store.boards.length > 1) store.board(wish.boardId)?.name,
                ], lines: 4),
                if (round case final round?) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    key: Key('invite-${wish.sender.id}'),
                    onPressed: invited
                        ? null
                        : () => attempt(
                            context,
                            () => store.invite(round, wish.sender.id),
                          ),
                    child: Text(invited ? 'Eingeladen' : 'Einladen'),
                  ),
                ],
              ],
            ),
          ),
          if (round == null)
            CardMenu(
              host: store.host,
              card: wish.card,
              moderates: store.moderates(wish.boardId),
              own: [
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    area.editWish(store, entry: wish),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Was andere suchen, und das eigene Gesuch.
class WishesPage extends StatelessWidget {
  const WishesPage({super.key, required this.area, required this.host});

  final RoundArea area;
  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final store = area.storeOf(host);
    return RoundStart(
      area: area,
      store: store,
      builder: (context) {
        final own = store.myWishes;
        final others = [
          for (final wish in store.wishes)
            if (!wish.isOwn) wish,
        ];
        final old = store.manyWishes ? null : own.firstOrNull;
        return WithAction(
          actionKey: const Key('wish-new'),
          label: old == null ? area.wishLabel : 'Gesuch bearbeiten',
          icon: old == null ? Icons.add : Icons.edit_outlined,
          onPressed: () =>
              openPage<bool>(context, area.editWish(store, entry: old)),
          child: PageList(
            children: [
              if (own.isNotEmpty) ...[
                Heading(own.length == 1 ? 'Dein Gesuch' : 'Deine Gesuche'),
                for (final wish in own) ...[
                  WishTile(area: area, store: store, wish: wish),
                  for (final round in store.roundsFor(wish))
                    RoundTile(area: area, store: store, round: round),
                ],
              ],
              if (others.isNotEmpty) Heading(area.wishes),
              for (final wish in others)
                WishTile(area: area, store: store, wish: wish),
              if (own.isEmpty && others.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: EmptyHint(
                    icon: Icons.person_search_outlined,
                    text: area.emptyWishes,
                  ),
                )
              else if (others.isNotEmpty)
                const ListEnd(),
            ],
          ),
        );
      },
    );
  }
}

/// Alles, woran man beteiligt ist.
class MyRoundsPage extends StatelessWidget {
  const MyRoundsPage({super.key, required this.area, required this.host});

  final RoundArea area;
  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final store = area.storeOf(host);
    return RoundStart(
      area: area,
      store: store,
      builder: (context) {
        final requests = store.requests;
        final mine = store.mine;
        final joined = store.attending;
        final sent = [
          for (final round in store.rounds)
            if (!round.isOwn && store.asked(round) == AskState.sent) round,
        ];
        final listed = {
          for (final round in [...mine, ...joined]) round.id,
        };
        final past = [
          for (final group in store.groups)
            if (!listed.contains(RoundStore.groupId(group))) group,
        ];
        final nothing =
            requests.isEmpty &&
            mine.isEmpty &&
            joined.isEmpty &&
            sent.isEmpty &&
            past.isEmpty;
        List<Widget> part(String title, List<Entry<Round>> rounds) => [
          if (rounds.isNotEmpty) Heading(title),
          for (final round in rounds)
            RoundTile(area: area, store: store, round: round),
        ];
        return PageList(
          children: [
            if (requests.isNotEmpty) const Heading('Zu entscheiden'),
            for (final request in requests)
              RequestPanel(
                area: area,
                store: store,
                request: request,
                named: true,
              ),
            ...part('Du bist dabei', joined),
            ...part('Von dir angeboten', mine),
            ...part('Angefragt', sent),
            if (past.isNotEmpty) const Heading('Frühere und feste Gruppen'),
            for (final group in past)
              ListTile(
                key: Key('past-${group.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(area.icon),
                title: Text(store.titleOf(group) ?? group.name),
                subtitle: Text(
                  group.members == 1 ? 'Nur du' : '${group.members} Personen',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => host.openChat(group.id),
              ),
            if (nothing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.event_available_outlined,
                  text: 'Hier steht, was du anbietest und wo du dabei bist',
                ),
              ),
          ],
        );
      },
    );
  }
}
