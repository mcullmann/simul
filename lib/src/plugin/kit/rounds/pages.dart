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
            if (rounds.length > 1 || _filter.count > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    key: const Key('round-filter'),
                    onPressed: _choose,
                    icon: const Icon(Icons.tune, size: 18),
                    label: Text(
                      _filter.count == 0
                          ? 'Eingrenzen'
                          : 'Eingegrenzt (${_filter.count})',
                    ),
                  ),
                ),
              ),
            ...roundsByDay(area, _store, shown),
            if (rounds.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(icon: area.icon, text: area.empty),
              )
            else
              ListEnd(
                text: shown.isEmpty
                    ? 'Dazu steht gerade nichts an der Tafel.'
                    : 'Das ist alles.',
              ),
          ],
        ),
      );
    },
  );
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
    final skin = context.skin;
    final value = round.value;
    final requests = round.isOwn ? store.requestsFor(round).length : 0;
    final state = _state(requests);
    return Panel(
      key: Key('round-${round.id}'),
      onTap: () => openPage<void>(
        context,
        RoundPage(area: area, store: store, id: round.id),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(area.topicIcon(value.topic), color: skin.accent),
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
                const SizedBox(height: 4),
                Text(
                  [
                    value.isRegular
                        ? value.when(store.now)
                        : '${value.hours} Uhr',
                    if (value.place case final place?) showPlace(place),
                  ].join(' · '),
                  style: TextStyle(color: skin.text),
                ),
                const SizedBox(height: 4),
                Facts([
                  ...area.facts(value),
                  extra,
                  showSeats(value),
                  if (value.lacking > 0) 'ab ${value.least} Personen',
                  round.isOwn ? 'von dir' : shortName(round.sender),
                  if (store.boards.length > 1) store.board(round.boardId)?.name,
                ]),
                if (state != null) ...[
                  const SizedBox(height: 8),
                  Tag(state, strong: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String? _state(int requests) => round.value.cancelled
      ? 'Abgesagt'
      : requests > 0
      ? requests == 1
            ? '1 Anfrage'
            : '$requests Anfragen'
      : switch (store.asked(round)) {
          AskState.sent => 'Angefragt',
          AskState.joined => 'Du bist dabei',
          AskState.declined || null => null,
        };
}

String showSeats(Round round) => switch (round.free) {
  0 => 'voll',
  1 => 'noch 1 Platz',
  final free => 'noch $free Plätze',
};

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
      final skin = context.skin;
      final value = round.value;
      final now = store.now;
      final open = value.isOpen(now);
      final group = store.groupOf(round);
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
                store.host.avatar(round.sender, size: 32),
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
            const SizedBox(height: 16),
            Panel(
              child: Details([
                ('Wann', value.when(now)),
                (
                  area.placeLabel,
                  value.place == null
                      ? null
                      : 'Gebiet ${showPlace(value.place!)}',
                ),
                (
                  'Plätze',
                  value.isFull
                      ? 'alle ${value.seats} vergeben'
                      : '${value.free} von ${value.seats} frei',
                ),
                (
                  'Findet statt',
                  value.least == null
                      ? null
                      : value.lacking > 0
                      ? 'ab ${value.least} Personen, ${_lacking(value)}'
                      : 'ab ${value.least} Personen, erreicht',
                ),
                ...area.details(value),
                if (round.isOwn) (area.spotLabel, store.spotOf(round.key)),
              ]),
            ),
            if (value.text.isNotEmpty) ...[
              const SizedBox(height: 4),
              SelectableText(
                value.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 12),
            ],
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
                  'Den genauen ${area.spotLabel} siehst du nach der Zusage. Deine '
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
    },
  );

  Widget? _actions(
    BuildContext context,
    Entry<Round> round,
    bool open,
    PluginChat? group,
  ) {
    if (group != null) {
      return BottomActions(
        secondary: round.isOwn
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
        note: 'Angefragt',
        primary: OutlinedButton(
          key: const Key('round-out'),
          onPressed: () => attempt(context, () => store.withdraw(round)),
          child: const Text('Anfrage zurückziehen'),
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
            round.value.isFull ? 'Zum Nachrücken melden' : area.askLabel,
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
    await attempt(context, () => store.exclude(round, user.id));
  }

  static String _lacking(Round round) => round.lacking == 1
      ? 'eine Person fehlt noch'
      : '${round.lacking} fehlen noch';

  List<Widget> _own(BuildContext context, Entry<Round> round, bool open) {
    final requests = store.requestsFor(round);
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
      if (requests.isEmpty && open)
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
  int _seats = 1;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final free = widget.round.value.free.clamp(1, 4);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(widget.area.askLabel),
        FormText(
          key: const Key('ask-note'),
          controller: _note,
          label: 'Nachricht (freiwillig)',
          hint: widget.area.askHint,
          lines: 4,
          maxLength: 300,
        ),
        if (widget.area.severalSeats && free > 1) ...[
          const Heading('Personen'),
          Choices(
            values: [for (var i = 1; i <= free; i++) i],
            selected: (n) => n == _seats,
            label: (n) => '$n',
            keyOf: (n) => Key('ask-seats-$n'),
            onTap: (n) => setState(() => _seats = n),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('ask-send'),
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final done = await attempt(
                    context,
                    () => widget.store.ask(
                      widget.round,
                      note: _note.text.trim(),
                      seats: _seats,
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
        .where((w) => w.sender.id == request.userId)
        .firstOrNull;
    final fits = request.round.value.free >= request.seats;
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
        return WithAction(
          actionKey: const Key('wish-new'),
          label: own.isEmpty ? area.wishLabel : 'Gesuch bearbeiten',
          icon: own.isEmpty ? Icons.add : Icons.edit_outlined,
          onPressed: () => openPage<bool>(
            context,
            area.editWish(store, entry: own.firstOrNull),
          ),
          child: PageList(
            children: [
              if (own.isNotEmpty) ...[
                const Heading('Dein Gesuch'),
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
                title: Text(group.name),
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
