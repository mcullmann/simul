import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'parts.dart';
import 'ride.dart';
import 'routing.dart';
import 'store.dart';

class EditRide extends StatefulWidget {
  const EditRide({
    super.key,
    required this.area,
    required this.store,
    this.entry,
    this.template,
    this.isWayBack = false,
  });

  final RideArea area;
  final RideStore store;
  final Entry<Round>? entry;
  final Round? template;

  /// [template] ist die Gegenrichtung, ihre Abfahrt noch offen.
  final bool isWayBack;

  @override
  State<EditRide> createState() => _EditRideState();
}

class _EditRideState extends State<EditRide> {
  late final Round? _from = widget.entry?.value ?? widget.template;
  late final _form = RoundForm(
    from: _from,
    now: widget.store.now,
    seats: 3,
    spot: widget.entry == null ? '' : widget.store.spotOf(widget.entry!.key),
    note: widget.entry == null
        ? widget.store.car
        : widget.store.noteOf(widget.entry!.key),
    board: widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id,
  );
  late final Ride? _old = _from == null ? null : Ride.of(_from!);
  late PluginPlace? _to = _old?.to;
  late final List<PluginPlace?> _via = [...?_old?.via];
  late int _detour = _old?.detour ?? 10;
  late Luggage _luggage = _old?.luggage ?? Luggage.medium;
  late bool _pets = _old?.pets ?? false;
  late int? _back = _old?.back;
  late final _extras = {...?_old?.extras};
  late final _cost = TextEditingController(
    text: (_old?.cents ?? 0) == 0
        ? ''
        : showCents(_old!.cents).replaceAll(' €', ''),
  );

  /// Länge, wie sie der Fahrer angibt, und Dauer vom Routendienst dazu.
  late final _km = TextEditingController(text: '${_old?.km ?? ''}');
  late int? _minutes = _old?.minutes;

  @override
  void initState() {
    super.initState();
    if (widget.entry == null) {
      _form.taken = 0;
      // Ausfallende Tage gelten nur für die alte Fahrt.
      _form.off = {};
    }
    if (widget.isWayBack) _form.minutes = null;
    if (_form.topic.isEmpty) _form.topic = widget.area.topics.keys.first;
  }

  @override
  void dispose() {
    _form.dispose();
    _cost.dispose();
    _km.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// `null`: kein lesbarer Betrag.
  int? get _cents {
    final match = RegExp(r'^(\d{1,3})(?:[,.](\d{1,2}))?$')
        .firstMatch(_cost.text.trim());
    return match == null
        ? null
        : int.parse(match[1]!) * 100 +
              int.parse((match[2] ?? '0').padRight(2, '0'));
  }

  /// Leer, solange Start oder Ziel fehlt. So genau, wie es auf der Tafel steht,
  /// sonst käme dort eine andere Grenze heraus.
  List<PluginPlace> get _stops => _form.place == null || _to == null
      ? const []
      : [
          for (final stop in [_form.place!, ..._via.nonNulls, _to!])
            placeFrom(placeToData(stop))!,
        ];

  int? get _length => int.tryParse(_km.text.trim());

  /// Die höchste erlaubte Beteiligung, sobald die Strecke feststeht.
  int? get _limit => _stops.isEmpty
      ? null
      : maxCents(_length?.toDouble() ?? airOf(_stops), _form.seats);

  /// Etwa zehn Cent je Kilometer, auf halbe Euro und nie über der Grenze.
  int? get _proposal {
    if (_limit case final limit?) {
      final cents = min(limit, (_length ?? airOf(_stops)) * 10) ~/ 50 * 50;
      if (cents > 0) return cents;
    }
    return null;
  }

  /// Eine andere Strecke hat eine andere Länge.
  void _route(VoidCallback change) => setState(() {
    change();
    _km.clear();
    _minutes = null;
  });

  String? get _missing {
    if (_form.place == null) return 'Wähle den Start.';
    if (_to == null) return 'Wähle das Ziel.';
    if (samePlace(_form.place!, _to!)) return 'Start und Ziel sind gleich.';
    if (_form.missing(widget.store.now, needsTitle: false) case final text?) {
      return text;
    }
    if (_back case final back? when back == _form.minutes) {
      return 'Hinfahrt und Rückfahrt beginnen zur selben Zeit.';
    }
    if (_km.text.trim().isNotEmpty) {
      if (_length == null || _length! < 1) return 'Gib die Länge in km an.';
      if (_length! > longestRoad(airOf(_stops))) {
        return 'So lang ist diese Strecke kaum.';
      }
    }
    if (_cost.text.trim().isNotEmpty && _cents == null) {
      return 'Gib die Beteiligung als Betrag an.';
    }
    if (_limit case final limit? when (_cents ?? 0) > limit) {
      return 'Höchstens ${showCents(limit)} je Person.';
    }
    return null;
  }

  Future<bool> _save(BuildContext context) async {
    final now = widget.store.now;
    final ride = Ride(
      to: _to!,
      via: _via.nonNulls.toList(),
      detour: _detour,
      luggage: _luggage,
      cents: _cents ?? 0,
      pets: _pets,
      back: _back,
      extras: _extras,
      km: _length,
      minutes: _minutes,
    );
    final round = Ride.read(_form.build(now, title: '', more: ride.toData()))!;
    if (!await checkPersonal(context, round.text) || !context.mounted) {
      return false;
    }
    final car = _form.note.text.trim();
    final text = widget.area.asText(round, now);
    final spot = _form.spot.text.trim();
    return attempt(context, () async {
      if (widget.entry case final entry?) {
        await widget.store.change(
          entry,
          round,
          text: text,
          spot: spot,
          note: car,
        );
      } else {
        await widget.store.offer(
          _form.board!,
          round,
          text: text,
          spot: spot,
          note: car,
        );
      }
      await widget.store.keepCar(car);
    });
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    final skin = context.skin;
    return FormPage(
      title: widget.entry == null ? 'Fahrt anbieten' : 'Fahrt bearbeiten',
      action: widget.entry == null ? 'Anbieten' : 'Speichern',
      missing: _missing,
      onSave: _save,
      children: [
        if (widget.entry == null)
          BoardPicker(
            boards: widget.store.boards,
            value: _form.board,
            label: 'Tafel',
            onChanged: (id) => setState(() => _form.board = id),
          ),
        const Heading('Strecke'),
        PlaceField(
          host: widget.store.host,
          value: _form.place,
          label: 'Start',
          fieldKey: const Key('ride-from'),
          onChanged: (place) => _route(() => _form.place = place),
        ),
        for (final (i, stop) in _via.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: PlaceField(
                    host: widget.store.host,
                    value: stop,
                    label: 'Über',
                    fieldKey: Key('ride-via-$i'),
                    onChanged: (place) => _route(() => _via[i] = place),
                  ),
                ),
                if (i == _via.length - 1)
                  IconButton(
                    tooltip: 'Entfernen',
                    onPressed: () => _route(_via.removeLast),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        PlaceField(
          host: widget.store.host,
          value: _to,
          label: 'Ziel',
          fieldKey: const Key('ride-to'),
          onChanged: (place) => _route(() => _to = place),
        ),
        if (_via.length < 3)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('ride-add-via'),
              onPressed: () => setState(() => _via.add(null)),
              child: const Text('Zwischenhalt hinzufügen'),
            ),
          ),
        FormText(
          key: const Key('ride-km'),
          controller: _km,
          label: 'Länge der Strecke (freiwillig)',
          suffix: 'km',
          number: true,
          maxLength: 4,
          helper: 'Steht als deine Angabe an der Tafel.',
          onChanged: (_) => setState(() => _minutes = null),
        ),
        RoadButton(
          host: widget.store.host,
          stops: _stops,
          onRoad: (road) => setState(() {
            _km.text = '${road.km}';
            _minutes = road.minutes;
          }),
        ),
        const Heading('Anlass'),
        Choices(
          values: area.topics.keys,
          selected: (topic) => topic == _form.topic,
          label: area.topicName,
          keyOf: (topic) => Key('round-$topic'),
          onTap: (topic) => setState(() => _form.topic = topic),
        ),
        RoundTime(form: _form, now: widget.store.now, onChanged: _changed),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PickField(
            key: const Key('ride-back'),
            label: 'Rückfahrt (freiwillig)',
            value: _back == null
                ? null
                : '${showMinutes(_back!)} '
                      '${Ride.backDay(_form.minutes ?? -1, _back!)}',
            icon: Icons.keyboard_return,
            onClear: () => setState(() => _back = null),
            onTap: () async {
              final time = await pickTime(context, initial: _back);
              if (time != null) setState(() => _back = time);
            },
          ),
        ),
        if (_form.regular &&
            widget.store.board(_form.board)?.access != BoardAccess.closed)
          const Notice(
            key: Key('ride-habit'),
            icon: Icons.visibility_outlined,
            title: 'Das verrät, wann du unterwegs bist',
            text:
                'Dieser Tafel kann jeder beitreten. Wer mitliest, sieht deinen '
                'Namen, dein Postleitzahlgebiet und deine festen Zeiten. Für '
                'den Weg zur Arbeit ist eine Tafel nur auf Einladung besser.',
          ),
        const Heading('Mitnehmen'),
        NumberField(
          label: 'Freie Plätze',
          value: _form.seats,
          max: 8,
          onChanged: (seats) => setState(() => _form.seats = seats),
        ),
        const SizedBox(height: 12),
        Text('Umweg bis', style: TextStyle(color: skin.text)),
        const SizedBox(height: 8),
        Choices(
          values: const [2, 5, 10, 20, 40],
          selected: (km) => km == _detour,
          label: (km) => '$km km',
          keyOf: (km) => Key('detour-$km'),
          onTap: (km) => setState(() => _detour = km),
        ),
        const SizedBox(height: 14),
        Text('Gepäck', style: TextStyle(color: skin.text)),
        const SizedBox(height: 8),
        Choices(
          values: Luggage.values,
          selected: (size) => size == _luggage,
          label: (size) => size.label,
          onTap: (size) => setState(() => _luggage = size),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tiere nach Absprache'),
          value: _pets,
          onChanged: (value) => setState(() => _pets = value),
        ),
        const SizedBox(height: 8),
        Text('Gut zu wissen', style: TextStyle(color: skin.text)),
        const SizedBox(height: 8),
        Choices(
          values: RideExtra.values,
          selected: _extras.contains,
          label: (extra) => extra.label,
          keyOf: (extra) => Key('extra-${extra.name}'),
          onTap: (extra) => setState(() {
            if (!_extras.remove(extra)) _extras.add(extra);
          }),
        ),
        const Heading('Beteiligung an den Kosten'),
        FormText(
          key: const Key('ride-cost'),
          controller: _cost,
          label: 'Je Person und Richtung (freiwillig)',
          suffix: '€',
          number: true,
          maxLength: 6,
          onChanged: (_) => _changed(),
        ),
        if (_proposal case final cents? when _cost.text.trim().isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              key: const Key('ride-proposal'),
              label: Text('Vorschlag: ${showCents(cents)}'),
              onPressed: () => setState(
                () => _cost.text = showCents(cents).replaceAll(' €', ''),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          _limit == null
              ? 'Zusammen höchstens $centsPerKm Cent je Kilometer. Darüber '
                    'bräuchte die Fahrt in Deutschland eine Genehmigung.'
              : 'Bei dieser Strecke höchstens ${showCents(_limit!)} je Person, '
                    'gerechnet mit '
                    '${_length == null ? 'der Luftlinie' : 'deiner Länge'}. '
                    'Mehr als $centsPerKm Cent je Kilometer zusammen bräuchten '
                    'in Deutschland eine Genehmigung.'
                    '${_length == null ? ' Ist die Straße länger, trag oben '
                              'die Länge ein.' : ''}',
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        const Heading('Mehr dazu'),
        FormText(
          key: const Key('round-spot'),
          controller: _form.spot,
          label: 'Abfahrtsort (freiwillig)',
          hint: 'Parkplatz am Bahnhof, Ausfahrt Süd',
          helper: 'Sehen erst die Zugesagten.',
          maxLength: Meet.maxSpot,
        ),
        FormText(
          key: const Key('ride-car'),
          controller: _form.note,
          label: '${area.noteLabel} (freiwillig)',
          hint: 'Blauer Kombi, HM AB 123',
          helper: 'Sehen erst die Zugesagten. Simul merkt es sich auf diesem Gerät.',
          maxLength: 100,
        ),
        FormText(
          controller: _form.text,
          label: 'Hinweise für die Tafel (freiwillig)',
          lines: 4,
          maxLength: Round.maxText,
        ),
      ],
    );
  }
}

/// Einen Platz suchen.
class EditRideWish extends StatefulWidget {
  const EditRideWish({
    super.key,
    required this.area,
    required this.store,
    this.entry,
  });

  final RideArea area;
  final RideStore store;
  final Entry<Wish>? entry;

  @override
  State<EditRideWish> createState() => _EditRideWishState();
}

class _EditRideWishState extends State<EditRideWish> {
  late final Wish? _old = widget.entry?.value;
  late final RideWish? _ride = _old == null ? null : RideWish.of(_old);

  /// Ein neues Gesuch beginnt mit dem, was gerade gesucht wird.
  late final _search = _old == null ? widget.store.search : const RideSearch();
  late PluginPlace? _from = _old?.place ?? _search.from;
  late PluginPlace? _to = _ride?.to ?? _search.to;
  late DateTime? _day = _ride?.day ?? _search.day;
  late int? _after = _ride?.after ?? _search.after;
  late int _seats = _ride?.seats ?? _search.seats;
  late final _days = {...?_ride?.days};
  late bool _regular = _days.isNotEmpty;
  late String _topic =
      _old?.topics.firstOrNull ?? widget.area.topics.keys.first;
  late final _text = TextEditingController(text: _old?.text);
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String? get _missing => _from == null
      ? 'Wähle den Start.'
      : _to == null
      ? 'Wähle das Ziel.'
      : samePlace(_from!, _to!)
      ? 'Start und Ziel sind gleich.'
      : _regular && _days.isEmpty
      ? 'Wähle die Wochentage.'
      : !_regular && _day == null
      ? 'Wähle einen Tag.'
      : null;

  Future<bool> _save(BuildContext context) async {
    final text = _text.text.trim();
    if (!await checkPersonal(context, text) || !context.mounted) return false;
    final now = widget.store.now;
    final wish = Wish(
      topics: [_topic],
      text: text,
      place: _from,
      radius: 1000,
      // Nach dem Tag ist ein einmaliges Gesuch erledigt.
      until: _regular ? now.add(Wish.life) : addDays(_day!, 1),
      more: RideWish(
        to: _to!,
        day: _regular ? null : _day,
        days: _regular ? _days : const {},
        after: _after,
        seats: _seats,
      ).toData(),
    );
    return attempt(
      context,
      () => widget.store.seek(
        _board!,
        wish,
        text: widget.area.wishAsText(wish),
        entry: widget.entry,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Platz suchen',
    action: widget.entry == null ? 'Veröffentlichen' : 'Speichern',
    missing: _missing,
    onSave: _save,
    children: [
      if (widget.entry == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'Tafel',
          onChanged: (id) => setState(() => _board = id),
        ),
      const Heading('Strecke'),
      PlaceField(
        host: widget.store.host,
        value: _from,
        label: 'Start',
        fieldKey: const Key('ride-from'),
        onChanged: (place) => setState(() => _from = place),
      ),
      const SizedBox(height: 10),
      PlaceField(
        host: widget.store.host,
        value: _to,
        label: 'Ziel',
        fieldKey: const Key('ride-to'),
        onChanged: (place) => setState(() => _to = place),
      ),
      const Heading('Anlass'),
      Choices(
        values: widget.area.topics.keys,
        selected: (topic) => topic == _topic,
        label: widget.area.topicName,
        onTap: (topic) => setState(() => _topic = topic),
      ),
      const Heading('Wann'),
      Segments(
        values: const [false, true],
        selected: _regular,
        label: (regular) => regular ? 'Regelmäßig' : 'Einmalig',
        keyOf: (regular) => Key('regular-$regular'),
        onSelected: (regular) => setState(() => _regular = regular),
      ),
      const SizedBox(height: 12),
      if (_regular)
        Choices(
          values: const [1, 2, 3, 4, 5, 6, 7],
          selected: _days.contains,
          label: (day) => weekdayNames[day - 1],
          keyOf: (day) => Key('weekday-$day'),
          onTap: (day) => setState(() {
            if (!_days.remove(day)) _days.add(day);
          }),
        )
      else
        PickField(
          key: const Key('ride-day'),
          label: 'Tag',
          value: _day == null ? null : showDay(_day!),
          icon: Icons.event_outlined,
          onTap: () async {
            final day = await pickDay(
              context,
              now: widget.store.now,
              initial: _day,
              first: widget.store.now,
            );
            if (day != null) setState(() => _day = day);
          },
        ),
      const SizedBox(height: 12),
      PickField(
        key: const Key('ride-after'),
        label: 'Frühestens ab (freiwillig)',
        value: _after == null ? null : showMinutes(_after!),
        icon: Icons.schedule_outlined,
        onClear: () => setState(() => _after = null),
        onTap: () async {
          final time = await pickTime(context, initial: _after);
          if (time != null) setState(() => _after = time);
        },
      ),
      NumberField(
        label: 'Personen',
        value: _seats,
        max: 8,
        onChanged: (seats) => setState(() => _seats = seats),
      ),
      FormText(
        controller: _text,
        label: 'Hinweise (freiwillig)',
        hint: 'Gepäck, Kindersitz, wie flexibel du bist',
        lines: 4,
        maxLength: Wish.maxText,
      ),
    ],
  );
}

/// Einstieg, Ausstieg, Richtung und Tage in einer Anfrage.
class AskFields extends StatelessWidget {
  const AskFields({
    super.key,
    required this.host,
    required this.round,
    required this.more,
    required this.onChanged,
  });

  final PluginHost host;
  final Round round;
  final Map<String, dynamic> more;
  final VoidCallback onChanged;

  void _set(String key, Object? value) {
    if (value == null) {
      more.remove(key);
    } else {
      more[key] = value;
    }
    onChanged();
  }

  void _turn(Way way) {
    // Gegenrichtung: Einstieg und Ausstieg tauschen mit.
    if ((way == Way.back) != (more['way'] == Way.back.name)) {
      final from = more['from'];
      more['from'] = more['to'];
      more['to'] = from;
    }
    _set('way', way.name);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ask = RideAsk.of(more);
    final ride = Ride.of(round);
    final days = weekdaysFrom(more);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TooDear(round: round),
        if (ride?.back != null) ...[
          // Umbrechen statt kürzen, auch bei großer Schrift.
          Choices(
            values: Way.values,
            selected: (way) => way == (ask?.way ?? Way.out),
            label: (way) => way.label,
            keyOf: (way) => Key('way-${way.name}'),
            onTap: _turn,
          ),
          const SizedBox(height: 14),
        ],
        for (final (key, label) in const [
          ('from', 'Einstieg'),
          ('to', 'Ausstieg'),
        ])
          Padding(
            // Nach dem Tauschen beginnt das Feld neu.
            key: ValueKey('$key ${more['way']}'),
            padding: const EdgeInsets.only(bottom: 10),
            child: PlaceField(
              host: host,
              value: placeFrom(more[key]),
              label: label,
              fieldKey: Key('ask-$key'),
              onChanged: (place) =>
                  _set(key, place == null ? null : placeToData(place)),
            ),
          ),
        if (ask != null && ride != null && !samePlace(ask.from, ask.to))
          for (final fit in ask.fits(round))
            Text(
              '${ride.back == null
                  ? ''
                  : fit.leg.isBack
                  ? 'Zurück: '
                  : 'Hin: '}'
              'Einstieg ${showAbout(fit.pickup)}, ${showDetour(fit, ride)}',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
        if (round.isRegular) ...[
          const Heading('An welchen Tagen'),
          Choices(
            values: round.days.toList()..sort(),
            selected: days.contains,
            label: (day) => weekdayNames[day - 1],
            keyOf: (day) => Key('ask-day-$day'),
            onTap: (day) => _set('days', [
              for (final other in round.days)
                if (days.contains(other) != (other == day)) '$other',
            ]),
          ),
        ],
      ],
    );
  }
}
