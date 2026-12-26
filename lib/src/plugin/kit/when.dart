import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';

const monthNames = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];

/// Ein anderer Tag, auch über Monatsgrenzen und die Zeitumstellung hinweg.
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days, day.hour, day.minute);

/// Ganze Kalendertage von [from] bis [to].
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// „heute“, „morgen“, sonst „Do 24.12.“.
String showDayNear(DateTime day, DateTime now) =>
    switch (daysBetween(now, day)) {
      0 => 'heute',
      1 => 'morgen',
      _ => showDay(day, now: now),
    };

/// „heute, 19:00“ oder „Do 24.12., 19:00“.
String showWhen(DateTime time, DateTime now) =>
    '${showDayNear(time, now)}, ${showTime(time)}';

/// Versteht „19“, „19:30“, „19.30“ und „1930“. Liefert Minuten seit Mitternacht.
int? parseTime(String text) {
  final match = RegExp(
    r'^\s*(\d{1,2})(?:\s*[:.]\s*(\d{2})|(\d{2}))?\s*(?:uhr)?\s*$',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? match[3] ?? '0');
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

/// Ein Monat als Raster von Montag bis Sonntag. [marked] sind Tage, an denen
/// etwas steht.
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.now,
    required this.onMonth,
    required this.onDay,
    this.selected,
    this.first,
    this.last,
    this.marked = const {},
    this.tints = const {},
    this.preview,
  });

  /// Irgendein Tag des Monats.
  final DateTime month;
  final DateTime now;
  final DateTime? selected;

  /// Davor und danach lässt sich nichts wählen.
  final DateTime? first;
  final DateTime? last;
  final Set<DateTime> marked;

  /// Farben der Punkte. Ohne sie gilt die Farbe des Bereichs.
  final Map<DateTime, List<Color>> tints;

  /// Zeigt auf breiten Seiten statt der Punkte, was an einem Tag steht.
  final Widget Function(DateTime day)? preview;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;

  bool _open(DateTime day) =>
      (first == null || !day.isBefore(dayOf(first!))) &&
      (last == null || !day.isAfter(dayOf(last!)));

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final start = DateTime(month.year, month.month);
    final lead = start.weekday - 1;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((lead + count) / 7).ceil();
    // Große Schrift braucht höhere Zeilen.
    final scaled = MediaQuery.textScalerOf(context).scale(15) * 1.1;
    final height = preview == null ? max(44.0, scaled + 14) : scaled + 74;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('month-back'),
              tooltip: 'Monat zurück',
              onPressed: _open(start.subtract(const Duration(hours: 1)))
                  ? () => onMonth(DateTime(month.year, month.month - 1))
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${monthNames[month.month - 1]} ${month.year}',
                key: const Key('month-name'),
                textAlign: TextAlign.center,
                style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              key: const Key('month-next'),
              tooltip: 'Monat vor',
              onPressed: _open(DateTime(month.year, month.month + 1))
                  ? () => onMonth(DateTime(month.year, month.month + 1))
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final name in const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'])
              Expanded(
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var row = 0; row < rows; row++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: switch (row * 7 + column - lead + 1) {
                    final n when n >= 1 && n <= count => _day(
                      context,
                      DateTime(month.year, month.month, n),
                      height,
                    ),
                    _ => SizedBox(height: height),
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget _day(BuildContext context, DateTime day, double height) {
    final skin = context.skin;
    final chosen = selected != null && dayOf(selected!) == day;
    final today = dayOf(now) == day;
    final open = _open(day);
    final color = chosen
        ? skin.onAccent
        : open
        ? skin.text
        : skin.textMuted.withValues(alpha: 0.5);
    final colors = tints[day] ?? const [];
    final dots = !marked.contains(day)
        ? const <Color>[]
        : colors.isEmpty
        ? [skin.accent]
        : colors.take(3).toList();
    final box = BoxDecoration(
      color: chosen ? skin.accent : null,
      border: today && !chosen ? Border.all(color: skin.accent) : null,
      borderRadius: BorderRadius.circular(skin.controlRadius),
    );
    final number = Text(
      '${day.day}',
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        color: color,
        fontSize: 15,
        height: 1.1,
        fontWeight: today || chosen ? FontWeight.w700 : null,
      ),
    );
    return Semantics(
      selected: chosen,
      button: open,
      label: marked.contains(day) ? 'hat Einträge' : null,
      child: InkWell(
        key: Key('day-${day.year}-${day.month}-${day.day}'),
        borderRadius: BorderRadius.circular(skin.controlRadius),
        onTap: open ? () => onDay(day) : null,
        child: SizedBox(
          height: height,
          child: preview == null
              ? Center(
                  child: Container(
                    width: 40,
                    height: height - 6,
                    alignment: Alignment.center,
                    decoration: box,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        number,
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 2,
                          children: [
                            for (final dot in dots)
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: chosen ? skin.onAccent : dot,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.all(3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: box,
                          child: number,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            maxHeight: double.infinity,
                            child: preview!(day),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Fragt nach einem Tag. `null`: abgebrochen.
Future<DateTime?> pickDay(
  BuildContext context, {
  required DateTime now,
  DateTime? initial,
  DateTime? first,
  DateTime? last,
}) => showDialog<DateTime>(
  context: context,
  builder: (_) =>
      _DayDialog(now: now, initial: initial, first: first, last: last),
);

class _DayDialog extends StatefulWidget {
  const _DayDialog({required this.now, this.initial, this.first, this.last});

  final DateTime now;
  final DateTime? initial;
  final DateTime? first;
  final DateTime? last;

  @override
  State<_DayDialog> createState() => _DayDialogState();
}

class _DayDialogState extends State<_DayDialog> {
  late DateTime _month = widget.initial ?? widget.first ?? widget.now;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tag wählen'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: MonthGrid(
          month: _month,
          now: widget.now,
          selected: widget.initial,
          first: widget.first,
          last: widget.last,
          onMonth: (month) => setState(() => _month = month),
          onDay: (day) => Navigator.pop(context, day),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
    ],
  );
}

/// Fragt nach einer Uhrzeit, in Minuten seit Mitternacht. `null`: abgebrochen.
Future<int?> pickTime(BuildContext context, {int? initial}) => showDialog<int>(
  context: context,
  builder: (_) => _TimeDialog(initial: initial),
);

String showMinutes(int minutes) =>
    '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}';

class _TimeDialog extends StatefulWidget {
  const _TimeDialog({this.initial});

  final int? initial;

  @override
  State<_TimeDialog> createState() => _TimeDialogState();
}

class _TimeDialogState extends State<_TimeDialog> {
  late final _text = TextEditingController(
    text: widget.initial == null ? '' : showMinutes(widget.initial!),
  );

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    if (parseTime(_text.text) case final minutes?) {
      Navigator.pop(context, minutes);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Uhrzeit wählen'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('time-text'),
              controller: _text,
              autofocus: true,
              keyboardType: TextInputType.datetime,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _done(),
              decoration: const InputDecoration(
                labelText: 'Uhrzeit',
                hintText: '18:30',
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final hour in const [9, 11, 13, 15, 17, 18, 19, 20])
                  ActionChip(
                    key: Key('time-$hour'),
                    label: Text('$hour:00'),
                    onPressed: () => Navigator.pop(context, hour * 60),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('time-ok'),
        onPressed: parseTime(_text.text) == null ? null : _done,
        child: const Text('Übernehmen'),
      ),
    ],
  );
}

/// Ein Feld, das einen Wert zeigt und beim Antippen danach fragt.
class PickField extends StatelessWidget {
  const PickField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    required this.icon,
    this.onClear,
  });

  final String label;

  /// `null`: noch nichts gewählt.
  final String? value;
  final IconData icon;
  final VoidCallback onTap;

  /// Bietet an, den Wert wieder zu entfernen.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(context.skin.controlRadius),
    onTap: onTap,
    child: InputDecorator(
      isEmpty: value == null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: value == null || onClear == null
            ? null
            : IconButton(
                tooltip: 'Entfernen',
                onPressed: onClear,
                icon: const Icon(Icons.close, size: 18),
              ),
      ),
      child: value == null ? null : Text(value!),
    ),
  );
}

/// Tag und Uhrzeit nebeneinander. [keyName] steht vor den Kennungen.
class DayTimeField extends StatelessWidget {
  const DayTimeField({
    super.key,
    required this.day,
    required this.minutes,
    required this.now,
    required this.onDay,
    required this.onMinutes,
    this.dayLabel = 'Tag',
    this.timeLabel = 'Uhrzeit',
    this.keyName = 'when',
    this.first,
    this.withTime = true,
  });

  final DateTime? day;
  final int? minutes;
  final DateTime now;

  /// Der früheste Tag, sonst heute.
  final DateTime? first;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<int> onMinutes;
  final String dayLabel;
  final String timeLabel;
  final String keyName;
  final bool withTime;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      spacing: 12,
      children: [
        Expanded(
          flex: 3,
          child: PickField(
            key: Key('$keyName-day'),
            label: dayLabel,
            value: day == null ? null : showDay(day!, now: now),
            icon: Icons.event_outlined,
            onTap: () async {
              final picked = await pickDay(
                context,
                now: now,
                initial: day,
                first: first ?? now,
              );
              if (picked != null) onDay(picked);
            },
          ),
        ),
        if (withTime)
          Expanded(
            flex: 2,
            child: PickField(
              key: Key('$keyName-time'),
              label: timeLabel,
              value: minutes == null ? null : showMinutes(minutes!),
              icon: Icons.schedule_outlined,
              onTap: () async {
                final picked = await pickTime(context, initial: minutes);
                if (picked != null) onMinutes(picked);
              },
            ),
          ),
      ],
    ),
  );
}

/// Ein Zeitpunkt aus Tag und Minuten seit Mitternacht.
DateTime timeOn(DateTime day, int minutes) =>
    DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
