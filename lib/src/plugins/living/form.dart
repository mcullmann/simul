import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import 'home.dart';

/// Ein Betrag, wie er in einem Feld steht.
String moneyText(int? cents) =>
    cents == null ? '' : showMoney(cents, '').trim();

String roomsText(int? halves) => halves == null ? '' : roomsNumber(halves);

/// Ein Feld, in dem etwas steht, das [read] nicht lesen kann.
bool isBad(TextEditingController field, int? Function(String) read) =>
    field.text.trim().isNotEmpty && read(field.text) == null;

/// Zwei schmale Felder nebeneinander, bei großer Schrift untereinander.
class FormPair extends StatelessWidget {
  const FormPair(this.a, this.b, {super.key});

  final Widget a;
  final Widget b;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3
      ? Column(children: [a, b])
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(child: a),
            Expanded(child: b),
          ],
        );
}

/// Ein Tag zum Antippen, wieder entfernbar.
class DayRow extends StatelessWidget {
  const DayRow({
    super.key,
    required this.label,
    required this.value,
    required this.now,
    required this.onChanged,
    this.initial,
    this.empty = 'Offen',
  });

  final String label;
  final String empty;
  final DateTime? value;
  final DateTime now;

  /// Was der Kalender ohne [value] zeigt.
  final DateTime? initial;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final today = dayOf(now);
    final start = value ?? initial;
    final day = await pickDay(
      context,
      now: now,
      initial: start == null || start.isBefore(today) ? today : start,
      first: today,
      last: DateTime(today.year + 3),
    );
    if (day != null && context.mounted) onChanged(day);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.event_outlined),
    title: Text(label),
    subtitle: Text(value == null ? empty : showDay(value!)),
    trailing: value == null
        ? null
        : IconButton(
            tooltip: 'Entfernen',
            onPressed: () => onChanged(null),
            icon: const Icon(Icons.close),
          ),
    onTap: () => _pick(context),
  );
}

class KmSlider extends StatelessWidget {
  const KmSlider({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Text('Im Umkreis von $value km Luftlinie'),
      Slider(
        min: 1,
        max: 100,
        divisions: 99,
        value: value.toDouble().clamp(1, 100),
        onChanged: onChanged == null ? null : (km) => onChanged!(km.round()),
      ),
    ],
  );
}
