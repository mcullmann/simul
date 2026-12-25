import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'ride.dart';

class EditRide extends StatefulWidget {
  const EditRide({
    super.key,
    required this.area,
    required this.store,
    this.entry,
    this.template,
  });

  final RideArea area;
  final RoundStore store;
  final Entry<Round>? entry;
  final Round? template;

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
    board: widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id,
  );
  late final Ride? _old = _from == null ? null : Ride.of(_from!);
  late PluginPlace? _to = _old?.to;
  late final List<PluginPlace?> _via = [...?_old?.via];
  late int _detour = _old?.detour ?? 10;
  late Luggage _luggage = _old?.luggage ?? Luggage.medium;
  late bool _pets = _old?.pets ?? false;
  late int? _back = _old?.back;
  late final _cost = TextEditingController(
    text: (_old?.cents ?? 0) == 0
        ? ''
        : showCents(_old!.cents).replaceAll(' €', ''),
  );

  @override
  void initState() {
    super.initState();
    if (widget.entry == null) _form.taken = 0;
    if (_form.topic.isEmpty) _form.topic = widget.area.topics.keys.first;
  }

  @override
  void dispose() {
    _form.dispose();
    _cost.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  int get _cents {
    final match = RegExp(r'^(\d{1,3})(?:[,.](\d{1,2}))?$')
        .firstMatch(_cost.text.trim());
    return match == null
        ? 0
        : int.parse(match[1]!) * 100 +
              int.parse((match[2] ?? '0').padRight(2, '0'));
  }

  /// Die höchste erlaubte Beteiligung, sobald die Strecke feststeht.
  int? get _limit {
    if (_form.place == null || _to == null) return null;
    final km = lengthOf([_form.place!, ..._via.nonNulls, _to!]);
    return maxCents(km, _form.seats);
  }

  String? get _missing {
    if (_form.place == null) return 'Wähle den Start.';
    if (_to == null) return 'Wähle das Ziel.';
    if (_form.missing(widget.store.now, needsTitle: false) case final text?) {
      return text;
    }
    if (_limit case final limit? when _cents > limit) {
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
      cents: _cents,
      pets: _pets,
      back: _back,
    );
    final round = _form.build(
      now,
      title: '${_form.place!.name} nach ${_to!.name}',
      more: ride.toData(),
    );
    if (!await checkPersonal(context, round.text) || !context.mounted) {
      return false;
    }
    final text = widget.area.asText(round, now);
    final spot = _form.spot.text.trim();
    return attempt(
      context,
      () => widget.entry == null
          ? widget.store.offer(_form.board!, round, text: text, spot: spot)
          : widget.store.change(widget.entry!, round, text: text, spot: spot),
    );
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
          onChanged: (place) => setState(() => _form.place = place),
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
                    onChanged: (place) => setState(() => _via[i] = place),
                  ),
                ),
                if (i == _via.length - 1)
                  IconButton(
                    tooltip: 'Entfernen',
                    onPressed: () => setState(_via.removeLast),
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
          onChanged: (place) => setState(() => _to = place),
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
            label: 'Rückfahrt am selben Tag (freiwillig)',
            value: _back == null ? null : showMinutes(_back!),
            icon: Icons.keyboard_return,
            onClear: () => setState(() => _back = null),
            onTap: () async {
              final time = await pickTime(context, initial: _back);
              if (time != null) setState(() => _back = time);
            },
          ),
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
        const Heading('Beteiligung an den Kosten'),
        FormText(
          key: const Key('ride-cost'),
          controller: _cost,
          label: 'Je Person (freiwillig)',
          suffix: '€',
          number: true,
          maxLength: 6,
          onChanged: (_) => _changed(),
        ),
        const SizedBox(height: 6),
        Text(
          _limit == null
              ? 'Zusammen höchstens $centsPerKm Cent je Kilometer. Darüber '
                    'bräuchte die Fahrt in Deutschland eine Genehmigung.'
              : 'Bei dieser Strecke höchstens ${showCents(_limit!)} je Person, '
                    'geschätzt. Mehr als $centsPerKm Cent je Kilometer '
                    'zusammen bräuchten in Deutschland eine Genehmigung.',
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        const Heading('Mehr dazu'),
        FormText(
          key: const Key('round-spot'),
          controller: _form.spot,
          label: 'Abfahrtsort (freiwillig)',
          hint: 'Parkplatz am Bahnhof, blauer Kombi',
          helper: 'Sehen erst die Zugesagten.',
          maxLength: Meet.maxSpot,
        ),
        FormText(
          controller: _form.text,
          label: 'Hinweise (freiwillig)',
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
  final RoundStore store;
  final Entry<Wish>? entry;

  @override
  State<EditRideWish> createState() => _EditRideWishState();
}

class _EditRideWishState extends State<EditRideWish> {
  late final Wish? _old = widget.entry?.value;
  late final RideWish? _ride = _old == null ? null : RideWish.of(_old);
  late PluginPlace? _from = _old?.place;
  late PluginPlace? _to = _ride?.to;
  late DateTime? _day = _ride?.day;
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
      ).toData(),
    );
    return attempt(
      context,
      () =>
          widget.store.seek(_board!, wish, text: widget.area.wishAsText(wish)),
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
      FormText(
        controller: _text,
        label: 'Hinweise (freiwillig)',
        hint: 'Zeitfenster, Gepäck, wie viele ihr seid',
        lines: 4,
        maxLength: Wish.maxText,
      ),
    ],
  );
}
