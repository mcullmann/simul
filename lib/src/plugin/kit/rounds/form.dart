import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'round.dart';

/// Was beim Anbieten überall gleich ist: Titel, Zeit, Plätze, Ort. Das Plugin
/// hält ein Objekt in seinem Zustand und zeigt die Felder, die es braucht.
class RoundForm {
  RoundForm({
    Round? from,
    required DateTime now,
    this.board,
    String spot = '',
    String note = '',
    int seats = 4,
    bool repeats = false,
  }) : title = TextEditingController(text: from?.title),
       text = TextEditingController(text: from?.text),
       spot = TextEditingController(text: spot),
       note = TextEditingController(text: note),
       topic = from?.topic ?? '',
       seats = from?.seats ?? seats,
       place = from?.place,
       days = {...?from?.days},
       taken = from?.taken ?? 0,
       day = from == null || from.start.isBefore(now)
           ? null
           : dayOf(from.start),
       minutes = from == null ? null : from.start.hour * 60 + from.start.minute,
       regular = from?.isRegular ?? repeats;

  final TextEditingController title;
  final TextEditingController text;
  final TextEditingController spot;
  final TextEditingController note;
  String topic;
  String? board;
  int seats;
  int taken;
  PluginPlace? place;
  DateTime? day;
  int? minutes;
  bool regular;
  Set<int> days;

  void dispose() {
    for (final field in [title, text, spot, note]) {
      field.dispose();
    }
  }

  /// Was noch fehlt, das Erste zuerst.
  String? missing(
    DateTime now, {
    bool needsPlace = true,
    bool needsTitle = true,
  }) {
    if (needsTitle && title.text.trim().isEmpty) return 'Gib einen Titel an.';
    if (regular && days.isEmpty) return 'Wähle die Wochentage.';
    if (!regular && day == null) return 'Wähle einen Tag.';
    if (minutes == null) return 'Wähle eine Uhrzeit.';
    if (!regular && !timeOn(day!, minutes!).isAfter(now)) {
      return 'Der Beginn liegt in der Vergangenheit.';
    }
    if (needsPlace && place == null) return 'Wähle einen Ort.';
    return null;
  }

  Round build(
    DateTime now, {
    String? title,
    Map<String, dynamic> more = const {},
  }) => Round(
    title: title ?? this.title.text.trim(),
    topic: topic,
    text: text.text.trim(),
    start: timeOn(regular ? now : day!, minutes!),
    days: regular ? days : const {},
    until: regular ? now.add(Round.regularLife) : null,
    seats: seats,
    taken: taken,
    place: place,
    more: more,
  );
}

/// Einmal oder an festen Wochentagen, dazu die Uhrzeit.
class RoundTime extends StatelessWidget {
  const RoundTime({
    super.key,
    required this.form,
    required this.now,
    required this.onChanged,
    this.canRepeat = true,
  });

  final RoundForm form;
  final DateTime now;
  final VoidCallback onChanged;
  final bool canRepeat;

  void _set(VoidCallback change) {
    change();
    onChanged();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Wann'),
      if (canRepeat)
        Segments(
          values: const [false, true],
          selected: form.regular,
          label: (regular) => regular ? 'Regelmäßig' : 'Einmalig',
          keyOf: (regular) => Key('regular-$regular'),
          onSelected: (regular) => _set(() => form.regular = regular),
        ),
      if (form.regular) ...[
        const SizedBox(height: 12),
        Choices(
          values: const [1, 2, 3, 4, 5, 6, 7],
          selected: form.days.contains,
          label: (day) => weekdayNames[day - 1],
          keyOf: (day) => Key('weekday-$day'),
          onTap: (day) => _set(
            () => form.days.contains(day)
                ? form.days.remove(day)
                : form.days.add(day),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PickField(
            key: const Key('when-time'),
            label: 'Uhrzeit',
            value: form.minutes == null ? null : showMinutes(form.minutes!),
            icon: Icons.schedule_outlined,
            onTap: () async {
              final picked = await pickTime(context, initial: form.minutes);
              if (picked != null) _set(() => form.minutes = picked);
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Steht ${Round.regularLife.inDays} Tage an der Tafel. Danach kannst '
          'du es neu anbieten.',
          style: TextStyle(color: context.skin.textMuted, fontSize: 13),
        ),
      ] else
        DayTimeField(
          day: form.day,
          minutes: form.minutes,
          now: now,
          onDay: (day) => _set(() => form.day = day),
          onMinutes: (minutes) => _set(() => form.minutes = minutes),
        ),
    ],
  );
}

/// Eine kleine Zahl zum Hoch- und Runterzählen.
class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = Round.maxSeats,
    this.hint,
  });

  final String label;
  final String? hint;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: context.skin.text)),
              if (hint case final hint?)
                Text(
                  hint,
                  style: TextStyle(color: context.skin.textMuted, fontSize: 13),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Weniger',
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 32,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.skin.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Mehr',
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

/// Ort als Gebiet für die Tafel und genau für die Zugesagten.
class RoundPlace extends StatelessWidget {
  const RoundPlace({
    super.key,
    required this.host,
    required this.form,
    required this.onChanged,
    this.spotLabel = 'Treffpunkt',
    this.spotHint = 'Café am Markt, Tisch auf Anna',
  });

  final PluginHost host;
  final RoundForm form;
  final VoidCallback onChanged;
  final String spotLabel;
  final String spotHint;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Wo'),
      PlaceField(
        host: host,
        value: form.place,
        onChanged: (place) {
          form.place = place;
          onChanged();
        },
      ),
      FormText(
        key: const Key('round-spot'),
        controller: form.spot,
        label: '$spotLabel (freiwillig)',
        hint: spotHint,
        helper:
            'Sehen erst die Zugesagten. Auf der Tafel steht nur das Gebiet.',
        maxLength: Meet.maxSpot,
      ),
    ],
  );
}
