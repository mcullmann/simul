import 'package:material_ui/material_ui.dart';

import '../kit.dart';
import 'calendar.dart';
import 'occasion.dart';
import 'occasion_page.dart';
import 'store.dart';

class EditOccasion extends StatefulWidget {
  const EditOccasion({
    super.key,
    required this.store,
    required this.words,
    this.item,
    this.day,
    this.only,
    this.preset,
    this.intro,
  });

  final CircleStore store;
  final CalendarWords words;

  /// Was geändert wird. Sonst entsteht ein neuer Termin, vorgewählt an [day].
  final Shared<Occasion>? item;
  final DateTime? day;

  /// Ändert von der Reihe [item] nur diesen Tag.
  final DateTime? only;

  /// Womit ein neuer Termin ausgefüllt ist.
  final Occasion? preset;

  /// Steht über dem Formular.
  final String? intro;

  @override
  State<EditOccasion> createState() => _EditOccasionState();
}

class _EditOccasionState extends State<EditOccasion> {
  late final Occasion? _old = widget.item?.value ?? widget.preset;
  late final _title = TextEditingController(text: _old?.title);
  late final _place = TextEditingController(text: _old?.place);
  late final _note = TextEditingController(text: _old?.note);
  late final _born = TextEditingController(text: '${_old?.born ?? ''}');
  late String _type = _old?.type ?? widget.words.types.keys.first;
  late DateTime _day =
      widget.only ?? _old?.day ?? widget.day ?? dayOf(widget.store.now);
  late bool _allDay = _old != null && _old.minutes == null;
  late int? _minutes = _old?.minutes;
  late int _length = _old?.length ?? 60;
  late DateTime? _last = _old?.last == null
      ? null
      : widget.only == null
      ? _old!.last
      : _old!.lastOn(_day);
  late Repeat _repeat = widget.only != null
      ? Repeat.none
      : _old?.repeat ?? Repeat.none;
  late final _weekdays = {
    if (_old?.weekdays case final days? when days.isNotEmpty)
      ...days
    else
      _day.weekday,
  };
  late DateTime? _until = _old?.until;
  late int? _remind = _old?.remind;
  late final _groups = {...?_old?.groups};
  late bool _asks = _old?.asks ?? widget.words.asks;

  /// Auf welchen Kalendertag der erste Termin fällt, wenn der gewählte nicht zu
  /// den Wochentagen gehört.
  DateTime get _first {
    var day = _day;
    if (!_repeat.inWeeks) return day;
    while (!_weekdays.contains(day.weekday)) {
      day = addDays(day, 1);
    }
    return day;
  }

  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Gib einen Titel an.';
    if (_birthday) {
      final text = _born.text.trim();
      final year = int.tryParse(text);
      return text.isEmpty ||
              year != null && year >= 1900 && year <= widget.store.now.year
          ? null
          : 'Gib das Geburtsjahr mit vier Ziffern an, etwa 1984.';
    }
    if (!_allDay && _minutes == null) return 'Wähle eine Uhrzeit.';
    return null;
  }

  bool get _birthday => widget.words.birthdays && _type == 'birthday';

  @override
  void dispose() {
    for (final field in [_title, _place, _note, _born]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<bool> _save(BuildContext context) {
    final old = _old;
    final first = _birthday ? _day : _first;
    final repeats = !_birthday && _repeat != Repeat.none;
    final occasion = Occasion(
      title: _title.text.trim(),
      type: _type,
      day: first,
      minutes: _allDay || _birthday ? null : _minutes,
      length: _length,
      last: _birthday || !(_last?.isAfter(first) ?? false) ? null : _last,
      repeat: _birthday ? Repeat.yearly : _repeat,
      weekdays: _repeat.inWeeks && _weekdays.length > 1 ? _weekdays : const {},
      until: repeats ? _until : null,
      skipped: widget.only == null ? old?.skipped ?? const {} : const {},
      off: widget.only == null ? old?.off ?? const {} : const {},
      place: _birthday ? '' : _place.text.trim(),
      note: _note.text.trim(),
      groups: _groups.toList(),
      asks: _asks && !_birthday,
      answerBy: old?.answerBy,
      places: old?.places,
      meet: old?.meet,
      tasks: old?.tasks ?? const [],
      rides: old?.rides ?? false,
      remind: _remind,
      born: _birthday ? int.tryParse(_born.text.trim()) : null,
      moved: widget.only != null || (old?.moved ?? false),
    );
    return attempt(
      context,
      () => widget.only == null
          ? widget.store.save(occasion, key: widget.item?.key)
          : widget.store.saveDay(widget.item!, widget.only!, occasion),
    );
  }

  /// „20:30“, mit dem Tag danach, wenn es über Mitternacht geht.
  String? get _end {
    final start = _minutes;
    if (start == null) return null;
    final end = start + _length;
    return end < 24 * 60
        ? showMinutes(end)
        : '${showMinutes(end % (24 * 60))} am Tag danach';
  }

  Future<void> _pickEnd() async {
    final start = _minutes!;
    final end = await pickTime(context, initial: (start + _length) % (24 * 60));
    if (end == null) return;
    setState(() => _length = end > start ? end - start : end - start + 1440);
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final groups = words.groups(widget.store);
    final now = widget.store.now;
    // Geburtstage und Laufendes liegen in der Vergangenheit.
    final first = _birthday ? DateTime(1900) : addDays(dayOf(now), -365);
    return FormPage(
      title: widget.only != null
          ? 'Nur ${showDay(widget.only!)}'
          : widget.item == null
          ? 'Termin eintragen'
          : 'Termin bearbeiten',
      action: 'Speichern',
      missing: _missing,
      onSave: _save,
      children: [
        if (widget.intro case final intro?)
          Notice(icon: Icons.visibility_outlined, text: intro),
        Choices(
          values: words.types.keys,
          selected: (type) => type == _type,
          label: (type) => words.types[type]!.$1,
          keyOf: (type) => Key('type-$type'),
          onTap: (type) => setState(() => _type = type),
        ),
        const SizedBox(height: 8),
        FormText(
          key: const Key('event-title'),
          controller: _title,
          label: _birthday ? 'Wer hat Geburtstag?' : 'Titel',
          maxLength: Occasion.maxTitle,
          onChanged: (_) => setState(() {}),
        ),
        const Heading('Wann'),
        if (!_birthday)
          SwitchListTile(
            key: const Key('event-all-day'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Ganztägig'),
            value: _allDay,
            onChanged: (value) => setState(() => _allDay = value),
          ),
        DayTimeField(
          keyName: 'event',
          day: _day,
          minutes: _minutes,
          now: now,
          first: first,
          withTime: !_allDay && !_birthday,
          timeLabel: 'Beginn',
          onDay: (day) => setState(() {
            if (_weekdays.length == 1) {
              _weekdays
                ..clear()
                ..add(day.weekday);
            }
            // Mehrtägiges behält seine Dauer.
            if (_last case final last? when last.isAfter(_day)) {
              _last = addDays(day, daysBetween(_day, last));
            }
            _day = day;
          }),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        if (_birthday)
          FormText(
            key: const Key('event-born'),
            controller: _born,
            label: 'Geburtsjahr (freiwillig)',
            hint: '1984',
            number: true,
            maxLength: 4,
            onChanged: (_) => setState(() {}),
          )
        else ...[
          const SizedBox(height: 12),
          if (!_allDay && _minutes != null && _last == null) ...[
            PickField(
              key: const Key('event-end'),
              label: 'Ende',
              value: _end,
              icon: Icons.schedule_outlined,
              onTap: _pickEnd,
            ),
            const SizedBox(height: 12),
          ],
          PickField(
            key: const Key('event-last'),
            label: 'Letzter Tag (bei mehreren)',
            value: _last == null ? null : showDay(_last!, now: now),
            icon: Icons.event_outlined,
            onClear: () => setState(() => _last = null),
            onTap: () async {
              final day = await pickDay(
                context,
                now: now,
                initial: _last ?? _day,
                first: _day,
              );
              if (day != null) {
                setState(() => _last = day.isAfter(_day) ? day : null);
              }
            },
          ),
          if (widget.only == null) ...[
            const Heading('Wiederholung'),
            Choices(
              values: Repeat.values,
              selected: (repeat) => repeat == _repeat,
              label: (repeat) => repeat.label,
              keyOf: (repeat) => Key('repeat-${repeat.name}'),
              onTap: (repeat) => setState(() => _repeat = repeat),
            ),
            if (_repeat.inWeeks) ...[
              const SizedBox(height: 12),
              Choices(
                values: const [1, 2, 3, 4, 5, 6, 7],
                selected: _weekdays.contains,
                label: weekdayShort,
                keyOf: (day) => Key('weekday-$day'),
                onTap: (day) => setState(() {
                  if (_weekdays.length > 1 || !_weekdays.contains(day)) {
                    if (!_weekdays.remove(day)) _weekdays.add(day);
                  }
                }),
              ),
            ],
            if (_repeat != Repeat.none)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: PickField(
                  key: const Key('event-until'),
                  label: 'Bis (freiwillig)',
                  value: _until == null ? null : showDay(_until!),
                  icon: Icons.event_outlined,
                  onClear: () => setState(() => _until = null),
                  onTap: () async {
                    final day = await pickDay(
                      context,
                      now: now,
                      initial: _until,
                      first: _day,
                    );
                    if (day != null) setState(() => _until = day);
                  },
                ),
              ),
          ],
        ],
        if (groups.isNotEmpty) ...[
          Heading(words.groupsTitle, hint: 'Ohne Auswahl gilt es für alle.'),
          Choices(
            values: groups.keys,
            selected: _groups.contains,
            label: (id) => groups[id]!,
            keyOf: (id) => Key('event-group-$id'),
            onTap: (id) => setState(() {
              if (!_groups.remove(id)) _groups.add(id);
            }),
          ),
        ],
        const Heading(
          'Erinnerung',
          hint: 'Wen der Termin betrifft, den erinnert Simul auf seinem Gerät.',
        ),
        Choices(
          values: {
            null,
            0,
            if (!_allDay && !_birthday) ...{15, 60},
            1440,
            Occasion.noReminder,
            _remind,
          },
          selected: (remind) => remind == _remind,
          label: (remind) => remindText(
            Occasion(
              title: '',
              day: _day,
              minutes: _allDay || _birthday ? null : 0,
              remind: remind,
            ),
          ),
          keyOf: (remind) => Key('remind-${remind ?? 'evening'}'),
          onTap: (remind) => setState(() => _remind = remind),
        ),
        if (!_birthday) ...[
          const Heading('Mehr dazu'),
          SwitchListTile(
            key: const Key('event-asks'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Um Antwort bitten'),
            subtitle: const Text('Wen der Termin betrifft, sagt zu oder ab'),
            value: _asks,
            onChanged: (value) => setState(() => _asks = value),
          ),
          FormText(
            key: const Key('event-place'),
            controller: _place,
            label: 'Ort (freiwillig)',
            maxLength: 160,
          ),
        ],
        FormText(
          controller: _note,
          label: 'Notiz (freiwillig)',
          lines: 4,
          maxLength: 2000,
        ),
      ],
    );
  }
}
