import 'package:material_ui/material_ui.dart';

import 'meeting_time.dart';

/// Wählt einen Tag, von heute an tage- oder wochenweise. [name] steht vor den
/// Kennungen der Knöpfe.
class DayRow extends StatelessWidget {
  const DayRow({
    super.key,
    required this.name,
    required this.day,
    required this.now,
    required this.onChanged,
  });

  final String name;
  final DateTime day;
  final DateTime now;
  final void Function(DateTime day) onChanged;

  @override
  Widget build(BuildContext context) {
    final today = DateTime(now.year, now.month, now.day);
    void move(int days) =>
        onChanged(DateTime(day.year, day.month, day.day + days));
    return Row(
      children: [
        IconButton(
          key: Key('$name-day-back'),
          tooltip: 'Tag früher',
          onPressed: day.isAfter(today) ? () => move(-1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            longDay(day, now),
            key: Key('$name-day'),
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          key: Key('$name-day-next'),
          tooltip: 'Tag später',
          onPressed: () => move(1),
          icon: const Icon(Icons.chevron_right),
        ),
        IconButton(
          key: Key('$name-week-next'),
          tooltip: 'Woche später',
          onPressed: () => move(7),
          icon: const Icon(Icons.keyboard_double_arrow_right),
        ),
      ],
    );
  }
}
