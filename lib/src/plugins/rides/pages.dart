import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'ride.dart';

/// Fahrten suchen: von, nach, Tag, Uhrzeit und Personen. Gezeigt wird, was mit
/// einem Umweg geht, den der Fahrer erlaubt.
class RidesPage extends StatefulWidget {
  const RidesPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<RidesPage> createState() => _RidesPageState();
}

class _RidesPageState extends State<RidesPage> {
  static const _area = RideArea();
  late final _store = _area.ridesOf(widget.host);

  /// Zählt mit, wenn Start und Ziel von außen gesetzt werden, damit die
  /// Textfelder sie übernehmen.
  int _set = 0;

  /// Zeigt statt des Formulars nur eine Zeile, damit Platz für Treffer ist.
  late bool _isSmall = _store.search.hasRoute;

  RideSearch get _search => _store.search;

  void _look({
    PluginPlace? Function()? from,
    PluginPlace? Function()? to,
    DateTime? Function()? day,
    int? Function()? after,
    int? seats,
  }) => _store.look(
    RideSearch(
      from: from == null ? _search.from : from(),
      to: to == null ? _search.to : to(),
      day: day == null ? _search.day : day(),
      after: after == null ? _search.after : after(),
      seats: seats ?? _search.seats,
    ),
  );

  void _replace(RideSearch search) {
    setState(() => _set++);
    _store.look(search);
  }

  @override
  Widget build(BuildContext context) => RoundStart(
    area: _area,
    store: _store,
    builder: (context) {
      final now = _store.now;
      final rounds = _store.rounds;
      final invited = _store.invitedTo;
      final fits = {
        for (final round in rounds)
          if (_search.match(round.value, now) case (shown: true, :final fit))
            round: fit,
      };
      return WithAction(
        actionKey: const Key('round-new'),
        label: _area.offerLabel,
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, _area.editRound(_store)),
        child: PageList(
          children: [
            BoardBar(
              key: const Key('round-boards'),
              store: _store,
              words: _area.boards,
            ),
            const SizedBox(height: 10),
            if (_isSmall && _search.hasRoute)
              _line(context)
            else
              _form(context),
            if (_search.isEmpty && _store.alerts.isNotEmpty) ..._alerts(),
            if (invited.isNotEmpty) ...[
              const Heading('Einladungen'),
              for (final round in invited)
                RoundTile(area: _area, store: _store, round: round),
            ],
            if (_search.hasRoute)
              ..._hits(context, fits)
            else ...[
              ...roundsByDay(_area, _store, fits.keys.toList()),
              if (fits.isEmpty)
                _none(
                  rounds.isEmpty
                      ? _area.empty
                      : 'Dazu gibt es gerade keine Fahrt.',
                )
              else
                const ListEnd(),
            ],
          ],
        ),
      );
    },
  );

  Widget _none(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: EmptyHint(icon: Icons.directions_car_outlined, text: text),
  );

  /// Die laufende Suche in einer Zeile. Antippen öffnet das Formular.
  Widget _line(BuildContext context) => Panel(
    key: const Key('ride-search'),
    padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
    onTap: () => setState(() => _isSmall = false),
    child: Row(
      children: [
        Icon(Icons.search, color: context.skin.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _search.route,
                style: TextStyle(
                  color: context.skin.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Facts([_search.facts]),
            ],
          ),
        ),
        _swap(),
      ],
    ),
  );

  Widget _swap() => IconButton(
    key: const Key('ride-swap'),
    tooltip: 'Start und Ziel tauschen',
    onPressed: _search.from == null && _search.to == null
        ? null
        : () => _replace(_search.swapped),
    icon: const Icon(Icons.swap_vert),
  );

  Widget _form(BuildContext context) {
    final search = _search;
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  key: ValueKey(_set),
                  children: [
                    PlaceField(
                      host: widget.host,
                      value: search.from,
                      label: 'Von',
                      fieldKey: const Key('ride-from'),
                      onChanged: (place) => _look(from: () => place),
                    ),
                    const SizedBox(height: 10),
                    PlaceField(
                      host: widget.host,
                      value: search.to,
                      label: 'Nach',
                      fieldKey: const Key('ride-to'),
                      onChanged: (place) => _look(to: () => place),
                    ),
                  ],
                ),
              ),
              _swap(),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: PickField(
                  key: const Key('ride-day'),
                  label: 'Tag',
                  value: search.day == null
                      ? null
                      : showDayNear(search.day!, _store.now),
                  icon: Icons.event_outlined,
                  onClear: () => _look(day: () => null),
                  onTap: () async {
                    final day = await pickDay(
                      context,
                      now: _store.now,
                      initial: search.day,
                      first: _store.now,
                    );
                    if (day != null) _look(day: () => day);
                  },
                ),
              ),
              Expanded(
                child: PickField(
                  key: const Key('ride-after'),
                  label: 'Ab',
                  value: search.after == null
                      ? null
                      : showMinutes(search.after!),
                  icon: Icons.schedule_outlined,
                  onClear: () => _look(after: () => null),
                  onTap: () async {
                    final time = await pickTime(context, initial: search.after);
                    if (time != null) _look(after: () => time);
                  },
                ),
              ),
            ],
          ),
          NumberField(
            label: 'Personen',
            value: search.seats,
            max: 8,
            onChanged: (seats) => _look(seats: seats),
          ),
          if (search.hasRoute) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('ride-go'),
                onPressed: () => setState(() => _isSmall = true),
                child: const Text('Fahrten zeigen'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Treffer zu einer Strecke, danach dieselbe Strecke an anderen Tagen.
  List<Widget> _hits(BuildContext context, Map<Entry<Round>, Fit?> fits) {
    final hits = fits.keys.toList();
    int by(num a, num b) => a.compareTo(b);
    switch (_store.sort) {
      case RideSort.time:
        // Steht schon nach der Abfahrt.
        break;
      case RideSort.detour:
        hits.sort((a, b) => by(fits[a]!.detour, fits[b]!.detour));
      case RideSort.price:
        int cents(Entry<Round> round) =>
            partOf(Ride.of(round.value)!.cents, fits[round]!.share);
        hits.sort((a, b) => by(cents(a), cents(b)));
    }
    final others = [
      if (_search.day != null)
        for (final round in _store.rounds)
          if (!fits.containsKey(round) &&
              _search.anyDay.match(round.value, _store.now).shown)
            round,
    ];
    return [
      Heading(switch (hits.length) {
        0 => 'Keine passende Fahrt',
        1 => '1 passende Fahrt',
        final count => '$count passende Fahrten',
      }),
      if (hits.length > 1) ...[
        Choices(
          values: RideSort.values,
          selected: (sort) => sort == _store.sort,
          label: (sort) => sort.label,
          keyOf: (sort) => Key('sort-${sort.name}'),
          onTap: _store.order,
        ),
        const SizedBox(height: 12),
      ],
      if (_store.sort == RideSort.time && _search.day == null)
        ...roundsByDay(_area, _store, hits)
      else
        for (final round in hits)
          RoundTile(area: _area, store: _store, round: round),
      _next(context),
      if (others.isNotEmpty) ...[
        const Heading('An anderen Tagen'),
        ...roundsByDay(_area, _store, others),
      ],
      const ListEnd(),
    ];
  }

  /// Was man tun kann, wenn nichts passt oder man noch wartet.
  Widget _next(BuildContext context) {
    final alert = _store.alertFor(_search);
    return Panel(
      title: 'Auf eine Fahrt warten',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            alert == null
                ? 'Simul meldet neue Fahrten auf dieser Strecke. Die Suche '
                      'bleibt auf diesem Gerät. Ein Gesuch lesen dagegen alle '
                      'an der Tafel, dann kann dich jemand einladen.'
                : 'Simul meldet neue Fahrten auf dieser Strecke, solange es '
                      'läuft. Die Suche bleibt auf diesem Gerät.',
            style: TextStyle(color: context.skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (alert == null)
                OutlinedButton(
                  key: const Key('alert-add'),
                  onPressed: () =>
                      attempt(context, () => _store.remember(_search)),
                  child: const Text('Bescheid sagen'),
                )
              else
                OutlinedButton(
                  key: const Key('alert-remove'),
                  onPressed: () => _store.forget(alert),
                  child: const Text('Nicht mehr melden'),
                ),
              TextButton(
                key: const Key('ride-seek'),
                onPressed: () =>
                    openPage<bool>(context, _area.editWish(_store)),
                child: const Text('Gesuch aufgeben'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _alerts() => [
    const Heading('Gemerkte Suchen'),
    for (final alert in _store.alerts)
      Panel(
        key: Key('alert-${alert.search.route}'),
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        onTap: () {
          _isSmall = true;
          _replace(alert.search);
        },
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.search.route,
                    style: TextStyle(
                      color: context.skin.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Facts([
                    alert.search.facts,
                    switch (_store.hits(alert.search).length) {
                      0 => 'noch keine Fahrt',
                      1 => '1 Fahrt',
                      final count => '$count Fahrten',
                    },
                  ]),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Nicht mehr melden',
              onPressed: () => _store.forget(alert),
              icon: const Icon(Icons.close, size: 20),
            ),
          ],
        ),
      ),
  ];
}
