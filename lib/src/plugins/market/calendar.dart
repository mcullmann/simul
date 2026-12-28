import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'days.dart';

/// Ein Monat zum Blättern. Zwei Tipps wählen einen Zeitraum, vergebene Tage sind
/// durchgestrichen.
class SpanCalendar extends StatefulWidget {
  const SpanCalendar({
    super.key,
    required this.booked,
    required this.onChanged,
    this.value,
    this.today,
  });

  final List<DaySpan> booked;
  final DaySpan? value;

  /// Ohne sie ist der Kalender nur zum Ansehen.
  final ValueChanged<DaySpan?>? onChanged;

  /// Nur für Tests.
  final DateTime? today;

  @override
  State<SpanCalendar> createState() => _SpanCalendarState();
}

class _SpanCalendarState extends State<SpanCalendar> {
  late final DateTime _today = dayOf(widget.today ?? DateTime.now());
  late DateTime _month = DateTime.utc(
    (widget.value?.from ?? _today).year,
    (widget.value?.from ?? _today).month,
  );

  /// Der erste Tipp, solange der zweite fehlt.
  DateTime? _start;

  bool _taken(DateTime day) => widget.booked.any((b) => b.contains(day));

  void _tap(DateTime day) {
    final start = _start;
    if (start == null) {
      _start = day;
      widget.onChanged!(DaySpan(day, day));
      return;
    }
    final span = DaySpan(start, day);
    if (widget.booked.any(span.overlaps)) {
      // Dazwischen ist etwas vergeben: Die Wahl beginnt neu.
      _start = day;
      widget.onChanged!(DaySpan(day, day));
      return;
    }
    _start = null;
    widget.onChanged!(span);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final days = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final cells = <Widget>[
      for (final name in weekdays)
        Center(
          child: Text(
            name,
            style: TextStyle(color: skin.textMuted, fontSize: 12),
          ),
        ),
      for (var i = 1; i < _month.weekday; i++) const SizedBox(),
      for (var i = 1; i <= days; i++)
        _day(skin, DateTime.utc(_month.year, _month.month, i)),
    ];
    final atStart = !_month.isAfter(DateTime.utc(_today.year, _today.month));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Voriger Monat',
              onPressed: atStart ? null : () => _turn(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${monthNames[_month.month - 1]} ${_month.year}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Nächster Monat',
              onPressed: () => _turn(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 42,
          ),
          children: cells,
        ),
      ],
    );
  }

  void _turn(int by) =>
      setState(() => _month = DateTime.utc(_month.year, _month.month + by));

  Widget _day(SkinTokens skin, DateTime day) {
    final taken = _taken(day);
    final past = day.isBefore(_today);
    final chosen = widget.value?.contains(day) ?? false;
    final enabled = !taken && !past && widget.onChanged != null;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: enabled,
        selected: chosen,
        label: '${showDay(day)}${taken ? ', vergeben' : ''}',
        child: Material(
          color: chosen ? skin.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(skin.controlRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('day-${dayKey(day)}'),
            onTap: enabled ? () => _tap(day) : null,
            child: Center(
              child: ExcludeSemantics(
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    color: chosen
                        ? skin.onAccent
                        : (taken || past ? skin.textMuted : skin.text),
                    decoration: taken ? TextDecoration.lineThrough : null,
                    fontWeight: day == _today ? FontWeight.w800 : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
