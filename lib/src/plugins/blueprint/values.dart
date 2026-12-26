import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'blueprint.dart';

/// Ausgefüllte Felder. Je nach Art ein Text, eine Zahl, `true` oder `false`,
/// eine Liste von Texten, ein [DateTime] oder ein [PluginPlace].
typedef Values = Map<String, Object>;

/// Ob ein Feld bei diesen Angaben gefragt ist.
bool isShown(List<BlueprintField> fields, BlueprintField field, Values values) {
  final rule = field.showIf;
  if (rule == null) return true;
  final (other, wanted) = rule;
  // Hängt das andere Feld selbst von etwas ab, zählt auch das.
  if (!isShown(fields, fields.firstWhere((f) => f.id == other), values)) {
    return false;
  }
  return switch (values[other]) {
    final List<String> chosen => chosen.any(wanted.contains),
    null => wanted.contains(false),
    final value => wanted.contains(value),
  };
}

bool _inRange(BlueprintField field, num value) =>
    value.isFinite &&
    value.abs() <= 1e12 &&
    (field.min == null || value >= field.min!) &&
    (field.max == null || value <= field.max!);

/// Liest Angaben aus einer fremden Karte. Was nicht zum Feld passt, fehlt.
Values readValues(List<BlueprintField> fields, Map<dynamic, dynamic> json) {
  final values = <String, Object>{};
  for (final field in fields) {
    final raw = json[field.id];
    final Object? value = switch (field.type) {
      FieldType.text || FieldType.long => switch (json.text(
        field.id,
        field.maxLength,
      )) {
        '' => null,
        final text => text,
      },
      FieldType.number => raw is num && _inRange(field, raw) ? raw : null,
      FieldType.choice => field.options.contains(raw) ? raw as String : null,
      FieldType.choices => switch ([
        for (final option in field.options)
          if (json.texts(field.id, max: 40).contains(option)) option,
      ]) {
        [] => null,
        final chosen => chosen,
      },
      FieldType.yesno => raw is bool ? raw : null,
      FieldType.date => json.time(field.id),
      FieldType.place => placeFrom(raw),
    };
    if (value != null && isShown(fields, field, values)) {
      values[field.id] = value;
    }
  }
  return values;
}

/// Für eine Karte. Was gerade nicht gefragt ist, geht nicht mit.
Map<String, dynamic> writeValues(List<BlueprintField> fields, Values values) =>
    {
      for (final field in fields)
        if (isShown(fields, field, values))
          if (values[field.id] case final value?)
            field.id: switch (value) {
              DateTime() => value.millisecondsSinceEpoch,
              PluginPlace() => placeToData(value),
              _ => value,
            },
    };

/// Was noch fehlt, oder `null`.
String? missingIn(List<BlueprintField> fields, Values values) {
  for (final field in fields) {
    if (!isShown(fields, field, values)) continue;
    final value = values[field.id];
    // Ein Schalter, der sein muss, ist eine Bestätigung.
    if (field.required && (value == null || value == false)) {
      return '„${field.label}“ fehlt noch';
    }
    if (value is num && !_inRange(field, value)) {
      return switch ((field.min, field.max)) {
        (final min?, final max?) =>
          '„${field.label}“ geht von ${showNumber(min)} bis ${showNumber(max)}',
        (final min?, _) => '„${field.label}“ ist mindestens ${showNumber(min)}',
        (_, final max?) => '„${field.label}“ ist höchstens ${showNumber(max)}',
        _ => '„${field.label}“ ist zu groß',
      };
    }
  }
  return null;
}

/// Mit Komma, ohne überflüssige Stellen.
String showNumber(num value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0$'), '')
      .replaceFirst('.', ',');
}

/// Versteht „1.250“, „1250,50“ und „12.5“.
num? parseNumber(String text) {
  var clean = text.trim().replaceAll(' ', '');
  if (RegExp(r'^-?\d{1,3}(\.\d{3})+(,\d+)?$').hasMatch(clean)) {
    clean = clean.replaceAll('.', '');
  }
  return RegExp(r'^-?\d+([.,]\d+)?$').hasMatch(clean)
      ? num.tryParse(clean.replaceFirst(',', '.'))
      : null;
}

/// Eine Angabe zum Lesen. `null`: Es gibt nichts zu zeigen.
String? showValue(BlueprintField field, Object? value) => switch (value) {
  null => null,
  final bool yes => yes ? 'Ja' : 'Nein',
  final num number =>
    '${showNumber(number)}${field.unit.isEmpty ? '' : ' ${field.unit}'}',
  final DateTime day => showDay(day),
  final PluginPlace place => showPlace(place),
  final List<String> all => all.join(', '),
  _ => '$value',
};

/// Kurz für die Zeile unter der Überschrift. Bei Ja und Nein zählt nur das Ja,
/// Zahlen sagen, was sie bedeuten.
String? showFact(BlueprintField field, Object? value) => switch (value) {
  true => field.label,
  false => null,
  num() => '${field.label} ${showValue(field, value)}',
  _ => showValue(field, value),
};

/// Die Felder zum Ausfüllen.
class FieldForm extends StatefulWidget {
  const FieldForm({
    super.key,
    required this.host,
    required this.fields,
    required this.values,
    required this.onChanged,
  });

  final PluginHost host;
  final List<BlueprintField> fields;
  final Values values;
  final ValueChanged<Values> onChanged;

  @override
  State<FieldForm> createState() => _FieldFormState();
}

class _FieldFormState extends State<FieldForm> {
  late final _texts = {
    for (final field in widget.fields)
      if (const {
        FieldType.text,
        FieldType.long,
        FieldType.number,
      }.contains(field.type))
        field.id: TextEditingController(
          text: switch (widget.values[field.id]) {
            final num n => showNumber(n),
            final String s => s,
            _ => '',
          },
        ),
  };

  @override
  void dispose() {
    for (final controller in _texts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _set(BlueprintField field, Object? value) => widget.onChanged({
    for (final MapEntry(:key, value: old) in widget.values.entries)
      if (key != field.id) key: old,
    field.id: ?value,
  });

  Future<void> _pickDay(BlueprintField field) async {
    final today = dayOf(DateTime.now());
    final chosen = widget.values[field.id] as DateTime?;
    final day = await showDatePicker(
      context: context,
      initialDate: chosen ?? today,
      firstDate: DateTime(today.year - 100),
      lastDate: DateTime(today.year + 10),
    );
    if (day != null && mounted) _set(field, day);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final field in widget.fields)
        if (isShown(widget.fields, field, widget.values))
          KeyedSubtree(key: Key('field-${field.id}'), child: _input(field)),
    ],
  );

  Widget _input(BlueprintField field) {
    final value = widget.values[field.id];
    final label = field.required ? field.label : '${field.label} (freiwillig)';
    return switch (field.type) {
      FieldType.text || FieldType.long => FormText(
        controller: _texts[field.id]!,
        label: label,
        hint: field.hint.isEmpty ? null : field.hint,
        lines: field.type == FieldType.long ? 6 : 1,
        maxLength: field.maxLength,
        onChanged: (text) =>
            _set(field, text.trim().isEmpty ? null : text.trim()),
      ),
      FieldType.number => FormText(
        controller: _texts[field.id]!,
        label: label,
        hint: field.hint.isEmpty ? null : field.hint,
        suffix: field.unit.isEmpty ? null : field.unit,
        maxLength: 14,
        number: true,
        onChanged: (text) => _set(field, parseNumber(text)),
      ),
      FieldType.choice || FieldType.choices => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(label, hint: field.hint.isEmpty ? null : field.hint),
          Choices(
            values: field.options,
            selected: (option) => value is List<String>
                ? value.contains(option)
                : value == option,
            label: (option) => option,
            keyOf: (option) => Key('option-${field.id}-$option'),
            onTap: (option) {
              if (field.type == FieldType.choice) {
                return _set(field, value == option ? null : option);
              }
              final chosen = (value as List<String>?) ?? const [];
              final next = [
                for (final other in field.options)
                  if ((other == option) != chosen.contains(other)) other,
              ];
              _set(field, next.isEmpty ? null : next);
            },
          ),
        ],
      ),
      FieldType.yesno => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(field.label),
        subtitle: field.hint.isEmpty ? null : Text(field.hint),
        value: value == true,
        onChanged: (on) => _set(field, on),
      ),
      FieldType.date => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.event_outlined),
        title: Text(label),
        subtitle: Text(switch (value) {
          final DateTime day => showDay(day),
          _ => field.hint.isEmpty ? 'Tag auswählen' : field.hint,
        }),
        trailing: value == null
            ? null
            : IconButton(
                tooltip: 'Leeren',
                onPressed: () => _set(field, null),
                icon: const Icon(Icons.close),
              ),
        onTap: () => _pickDay(field),
      ),
      FieldType.place => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: PlaceField(
          host: widget.host,
          value: value as PluginPlace?,
          label: label,
          fieldKey: Key('place-${field.id}'),
          onChanged: (place) => _set(field, place),
        ),
      ),
    };
  }
}
