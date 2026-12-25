import 'package:material_ui/material_ui.dart';

import '../api.dart';

/// Auswahl aus einer Liste. [none] steht für „nichts gewählt“, ohne ihn muss
/// etwas gewählt sein.
class Picker<T extends Object> extends StatelessWidget {
  const Picker({
    super.key,
    required this.label,
    required this.values,
    required this.value,
    required this.show,
    required this.onChanged,
    this.none,
  });

  final String label;
  final List<T> values;
  final T? value;
  final String Function(T value) show;
  final ValueChanged<T?> onChanged;
  final String? none;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T?>(
    // Ohne neuen Schlüssel behielte das Feld seine alte Auswahl.
    key: ValueKey((label, value)),
    initialValue: values.contains(value) ? value : null,
    isExpanded: true,
    borderRadius: BorderRadius.circular(context.skin.controlRadius),
    decoration: InputDecoration(labelText: label),
    items: [
      if (none case final none?)
        DropdownMenuItem(
          child: Text(none, style: TextStyle(color: context.skin.textMuted)),
        ),
      for (final value in values)
        DropdownMenuItem(
          value: value,
          child: Text(
            show(value),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: onChanged,
  );
}
