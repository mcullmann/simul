import 'dart:math';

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
       weeks = {...?from?.weeks},
       off = {...?from?.off},
       least = from?.least,
       end = switch (from?.lasts) {
         final lasts? when lasts < 24 * 60 =>
           (from!.start.hour * 60 + from.start.minute + lasts) % (24 * 60),
         _ => null,
       },
       _long = switch (from?.lasts) {
         final lasts? when lasts >= 24 * 60 => lasts,
         _ => null,
       },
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

  /// Siehe [Scheduled.weeks].
  Set<int> weeks;

  /// Siehe [Scheduled.off].
  Set<DateTime> off;

  /// Mindestzahl einschließlich der eigenen Person.
  int? least;

  /// Uhrzeit des Endes in Minuten seit Mitternacht. Liegt sie vor dem Beginn,
  /// ist der nächste Tag gemeint.
  int? end;

  /// Eine Dauer über einen Tag lässt sich hier nicht wählen, geht beim
  /// Bearbeiten aber auch nicht verloren.
  final int? _long;

  int? get lasts => switch ((end, minutes)) {
    (null, _) || (_, null) => _long,
    (final end?, final start?) => (end - start) % (24 * 60),
  };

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
    if (end != null && end == minutes) return 'Beginn und Ende sind gleich.';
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
    weeks: regular ? weeks : const {},
    lasts: lasts,
    off: regular ? off : const {},
    least: least?.clamp(2, seats + 1),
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
    this.canMonthly = false,
    this.canEnd = true,
  });

  final RoundForm form;
  final DateTime now;
  final VoidCallback onChanged;
  final bool canRepeat;

  /// Bietet neben jeder Woche auch einzelne Wochen im Monat an.
  final bool canMonthly;

  /// Fragt nach dem Ende.
  final bool canEnd;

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
        if (canMonthly) ...[
          const SizedBox(height: 12),
          Choices(
            values: const [0, 1, 2, 3, 4, Scheduled.lastWeek],
            selected: (week) =>
                week == 0 ? form.weeks.isEmpty : form.weeks.contains(week),
            label: (week) => switch (week) {
              0 => 'Jede Woche',
              Scheduled.lastWeek => 'Letzte im Monat',
              _ => '$week. im Monat',
            },
            keyOf: (week) => Key('week-$week'),
            onTap: (week) => _set(
              () => week == 0
                  ? form.weeks.clear()
                  : form.weeks.contains(week)
                  ? form.weeks.remove(week)
                  : form.weeks.add(week),
            ),
          ),
        ],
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
      if (canEnd) EndField(form: form, onChanged: onChanged),
    ],
  );
}

/// Wann es zu Ende ist, freiwillig.
class EndField extends StatelessWidget {
  const EndField({super.key, required this.form, required this.onChanged});

  final RoundForm form;
  final VoidCallback onChanged;

  void _set(int? end) {
    form.end = end;
    onChanged();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: PickField(
      key: const Key('when-end'),
      label: 'Ende (freiwillig)',
      value: switch (form.end) {
        null => null,
        final end when form.minutes != null && end < form.minutes! =>
          '${showMinutes(end)} am nächsten Tag',
        final end => showMinutes(end),
      },
      icon: Icons.schedule_outlined,
      onClear: () => _set(null),
      onTap: () async {
        final picked = await pickTime(context, initial: form.end);
        if (picked != null) _set(picked);
      },
    ),
  );
}

/// Was man angeben kann, aber nicht muss. Zugeklappt nennt [summary], was sonst
/// gilt.
class MoreFields extends StatefulWidget {
  const MoreFields({
    super.key,
    required this.summary,
    required this.children,
    this.open = false,
  });

  final String summary;
  final bool open;
  final List<Widget> children;

  @override
  State<MoreFields> createState() => _MoreFieldsState();
}

class _MoreFieldsState extends State<MoreFields> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      ListTile(
        key: const Key('form-more'),
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'Mehr angeben',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        subtitle: _open ? null : Text(widget.summary),
        trailing: Icon(_open ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() => _open = !_open),
      ),
      if (_open) ...widget.children,
    ],
  );
}

/// Ein freiwilliges Bild. Es steht auf der Tafel.
class PhotoField extends StatelessWidget {
  const PhotoField({
    super.key,
    required this.host,
    required this.image,
    required this.onChanged,
    this.hint = 'Sehen alle auf der Tafel',
  });

  final PluginHost host;
  final CardImage? image;
  final ValueChanged<CardImage?> onChanged;
  final String hint;

  Future<void> _pick(BuildContext context) => attempt(context, () async {
    if ((await host.pickImages()).firstOrNull case final picked?) {
      onChanged(picked);
    }
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading('Foto (freiwillig)', hint: hint),
      if (image case final image?) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(context.skin.cardRadius),
          child: SizedBox(
            height: 160,
            child: switch (image) {
              NewImage(:final bytes) => Image.memory(bytes, fit: BoxFit.cover),
              PluginImage() => host.picture(image),
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            key: const Key('round-photo'),
            onPressed: () => _pick(context),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(image == null ? 'Foto wählen' : 'Anderes Foto'),
          ),
          if (image != null)
            TextButton(
              key: const Key('round-photo-gone'),
              onPressed: () => onChanged(null),
              child: const Text('Entfernen'),
            ),
        ],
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

/// Ab wie vielen Personen es stattfindet.
class LeastField extends StatelessWidget {
  const LeastField({super.key, required this.form, required this.onChanged});

  final RoundForm form;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SwitchListTile(
        key: const Key('round-least'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Nur ab einer Mindestzahl'),
        subtitle: const Text('Fehlt am Vortag noch jemand, erfährst du es'),
        value: form.least != null,
        onChanged: (on) {
          form.least = on ? min(3, form.seats + 1) : null;
          onChanged();
        },
      ),
      if (form.least case final least?)
        NumberField(
          label: 'Mindestens dabei',
          hint: 'Mit dir zusammen',
          value: least.clamp(2, form.seats + 1),
          min: 2,
          max: form.seats + 1,
          onChanged: (value) {
            form.least = value;
            onChanged();
          },
        ),
    ],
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
