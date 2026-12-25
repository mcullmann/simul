import 'package:material_ui/material_ui.dart';

import '../kit.dart';
import 'calendar.dart';
import 'occasion.dart';
import 'store.dart';

class EditOccasion extends StatefulWidget {
  const EditOccasion({
    super.key,
    required this.store,
    required this.words,
    this.item,
    this.day,
  });

  final CircleStore store;
  final CalendarWords words;

  /// Was geändert wird. Sonst entsteht ein neuer Termin, vorgewählt an [day].
  final Shared<Occasion>? item;
  final DateTime? day;

  @override
  State<EditOccasion> createState() => _EditOccasionState();
}

class _EditOccasionState extends State<EditOccasion> {
  late final Occasion? _old = widget.item?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _place = TextEditingController(text: _old?.place);
  late final _note = TextEditingController(text: _old?.note);
  late final _born = TextEditingController(text: '${_old?.born ?? ''}');
  late String _type = _old?.type ?? widget.words.types.keys.first;
  late DateTime _day = _old?.day ?? widget.day ?? dayOf(widget.store.now);
  late bool _allDay = _old != null && _old.minutes == null;
  late int? _minutes = _old?.minutes;
  late int _length = _old?.length ?? 60;
  late DateTime? _last = _old?.last;
  late Repeat _repeat = _old?.repeat ?? Repeat.none;
  late DateTime? _until = _old?.until;
  late final _groups = {...?_old?.groups};
  late bool _asks = _old?.asks ?? widget.words.asks;

  bool get _birthday => widget.words.birthdays && _type == 'birthday';

  @override
  void dispose() {
    for (final field in [_title, _place, _note, _born]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<bool> _save(BuildContext context) => attempt(
    context,
    () => widget.store.save(
      Occasion(
        title: _title.text.trim(),
        type: _type,
        day: _day,
        minutes: _allDay || _birthday ? null : _minutes,
        length: _length,
        last: _birthday || !(_last?.isAfter(_day) ?? false) ? null : _last,
        repeat: _birthday ? Repeat.yearly : _repeat,
        until: _birthday || _repeat == Repeat.none ? null : _until,
        skipped: _old?.skipped ?? const {},
        place: _place.text.trim(),
        note: _note.text.trim(),
        groups: _groups.toList(),
        asks: _asks && !_birthday,
        born: _birthday ? int.tryParse(_born.text.trim()) : null,
      ),
      key: widget.item?.key,
    ),
  );

  static String _span(int minutes) => minutes < 60
      ? '$minutes Min.'
      : minutes % 60 == 0
      ? '${minutes ~/ 60} Std.'
      : '${minutes ~/ 60},5 Std.';

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final groups = words.groups(widget.store);
    final now = widget.store.now;
    // Geburtstage und Laufendes liegen in der Vergangenheit.
    final first = _birthday ? DateTime(1900) : addDays(dayOf(now), -365);
    return FormPage(
      title: _old == null ? 'Termin eintragen' : 'Termin bearbeiten',
      action: 'Speichern',
      missing: _title.text.trim().isEmpty
          ? 'Gib einen Titel an.'
          : !_allDay && !_birthday && _minutes == null
          ? 'Wähle eine Uhrzeit.'
          : null,
      onSave: _save,
      children: [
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
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        if (_birthday)
          FormText(
            key: const Key('event-born'),
            controller: _born,
            label: 'Geburtsjahr (freiwillig)',
            number: true,
            maxLength: 4,
          )
        else ...[
          if (!_allDay) ...[
            const SizedBox(height: 12),
            Choices(
              values: {30, 60, 90, 120, 180, if (_length % 30 == 0) _length},
              selected: (minutes) => minutes == _length,
              label: _span,
              keyOf: (minutes) => Key('length-$minutes'),
              onTap: (minutes) => setState(() => _length = minutes),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PickField(
                key: const Key('event-last'),
                label: 'Letzter Tag (bei mehreren)',
                value: _last == null ? null : showDay(_last!),
                icon: Icons.event_outlined,
                onClear: () => setState(() => _last = null),
                onTap: () async {
                  final day = await pickDay(
                    context,
                    now: now,
                    initial: _last,
                    first: _day,
                  );
                  if (day != null) setState(() => _last = day);
                },
              ),
            ),
          const Heading('Wiederholung'),
          Choices(
            values: Repeat.values,
            selected: (repeat) => repeat == _repeat,
            label: (repeat) => repeat.label,
            keyOf: (repeat) => Key('repeat-${repeat.name}'),
            onTap: (repeat) => setState(() => _repeat = repeat),
          ),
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
        if (!_birthday) ...[
          const Heading('Mehr dazu'),
          SwitchListTile(
            key: const Key('event-asks'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Um Antwort bitten'),
            subtitle: const Text('Alle können zu- oder absagen'),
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
