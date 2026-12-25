import '../../plugin/kit/kit.dart';

/// Wie es jemandem geht, in fünf Worten. Keine Punktzahl.
enum Mood {
  worst('Sehr schlecht'),
  bad('Schlecht'),
  mixed('Geht so'),
  good('Gut'),
  best('Sehr gut');

  const Mood(this.label);

  final String label;
}

enum MarkKind {
  scale('0 bis 10'),
  number('Zahl'),
  check('Ja oder nein');

  const MarkKind(this.label);

  final String label;
}

/// Ein Merkmal, das jemand im Tagebuch mitschreibt, etwa Schlaf.
class Mark {
  const Mark({
    required this.id,
    required this.name,
    required this.kind,
    this.unit = '',
  });

  static const maxName = 30;

  static Mark? of(Map<dynamic, dynamic> data) {
    final (id, name) = (data.text('id', 40), data.text('name', maxName));
    final kind = data.pick('kind', MarkKind.values);
    return id.isEmpty || name.isEmpty || kind == null
        ? null
        : Mark(id: id, name: name, kind: kind, unit: data.text('unit', 12));
  }

  final String id;
  final String name;
  final MarkKind kind;
  final String unit;

  Map<String, dynamic> toData() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    if (unit.isNotEmpty) 'unit': unit,
  };

  /// „6 von 10“, „7,5 Std.“, „ja“.
  String show(num value) => switch (kind) {
    MarkKind.scale => '${showNumber(value)} von 10',
    MarkKind.number => '${showNumber(value)}${unit.isEmpty ? '' : ' $unit'}',
    MarkKind.check => value > 0 ? 'ja' : 'nein',
  };
}

/// Zum Auswählen. Jedes lässt sich auch selbst benennen.
const suggestedMarks = [
  Mark(id: 'sleep', name: 'Schlaf', kind: MarkKind.number, unit: 'Std.'),
  Mark(id: 'pain', name: 'Schmerz', kind: MarkKind.scale),
  Mark(id: 'energy', name: 'Energie', kind: MarkKind.scale),
  Mark(id: 'tension', name: 'Anspannung', kind: MarkKind.scale),
  Mark(id: 'medicine', name: 'Medikament genommen', kind: MarkKind.check),
  Mark(id: 'outside', name: 'Draußen gewesen', kind: MarkKind.check),
];

/// „7,5“, ohne Nachkommastelle bei ganzen Zahlen.
String showNumber(num value) {
  final text = value.toStringAsFixed(1);
  return (text.endsWith('.0') ? text.substring(0, text.length - 2) : text)
      .replaceFirst('.', ',');
}

/// Liest „7“, „7,5“ und „7.5“ zwischen 0 und 99999.
double? parseNumber(String text) {
  final match = RegExp(r'^\s*(\d{1,5})(?:[.,](\d))?\s*$').firstMatch(text);
  return match == null ? null : double.parse('${match[1]}.${match[2] ?? '0'}');
}

class DiaryEntry {
  const DiaryEntry({
    required this.id,
    required this.at,
    this.mood,
    this.text = '',
    this.values = const {},
  });

  static const maxText = 8000;

  static DiaryEntry? of(Map<dynamic, dynamic> data) {
    final (id, at) = (data.text('id', 40), data.time('at'));
    if (id.isEmpty || at == null) return null;
    return DiaryEntry(
      id: id,
      at: at,
      mood: data.pick('mood', Mood.values),
      text: data.text('text', maxText),
      values: {
        for (final MapEntry(:key, :value) in data.child('values').entries)
          if (key is String && value is num && value >= 0 && value <= 99999)
            key: value.toDouble(),
      },
    );
  }

  final String id;
  final DateTime at;
  final Mood? mood;
  final String text;

  /// Je [Mark.id] ein Wert. Was fehlt, wurde nicht angegeben.
  final Map<String, double> values;

  bool get isEmpty => mood == null && text.isEmpty && values.isEmpty;

  /// In diesem Monat liegt der Eintrag in der Ablage.
  String get month => '${at.year}-${'${at.month}'.padLeft(2, '0')}';

  Map<String, dynamic> toData() => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    if (mood != null) 'mood': mood!.name,
    if (text.isNotEmpty) 'text': text,
    if (values.isNotEmpty) 'values': values,
  };

  /// „Gut · Schlaf 7,5 Std.“
  List<String> facts(List<Mark> marks) => [
    ?mood?.label,
    for (final mark in marks)
      if (values[mark.id] case final value?)
        '${mark.name}: ${mark.show(value)}',
  ];
}

/// Ein Wert je Tag, bei mehreren Einträgen das Mittel. Der älteste zuerst.
List<(DateTime, double)> perDay(
  Iterable<DiaryEntry> entries,
  double? Function(DiaryEntry entry) read,
) {
  final days = <DateTime, List<double>>{};
  for (final entry in entries) {
    if (read(entry) case final value?) {
      (days[dayOf(entry.at)] ??= []).add(value);
    }
  }
  return [
    for (final MapEntry(:key, :value) in days.entries)
      (key, value.reduce((a, b) => a + b) / value.length),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

/// Was in eine Ausgabe soll. Texte nur, wenn es jemand ausdrücklich will.
class ReportChoice {
  const ReportChoice({
    required this.from,
    this.mood = true,
    this.marks = const [],
    this.texts = false,
  });

  /// `null`: alles.
  final DateTime? from;
  final bool mood;
  final List<Mark> marks;
  final bool texts;
}

List<DiaryEntry> _chosen(Iterable<DiaryEntry> all, ReportChoice choice) => [
  for (final entry in all)
    if (choice.from == null || !entry.at.isBefore(choice.from!))
      if (choice.mood && entry.mood != null ||
          choice.texts && entry.text.isNotEmpty ||
          choice.marks.any((m) => entry.values.containsKey(m.id)))
        entry,
]..sort((a, b) => a.at.compareTo(b.at));

String _date(DateTime day) =>
    '${'${day.day}'.padLeft(2, '0')}.${'${day.month}'.padLeft(2, '0')}.${day.year}';

/// Zum Vorlesen oder Mitgeben, etwa im Arztgespräch. Nur was jemand selbst
/// eingetragen hat, ohne Deutung.
String reportText(Iterable<DiaryEntry> all, ReportChoice choice) {
  final entries = _chosen(all, choice);
  if (entries.isEmpty) return '';
  String span(Mark mark) {
    final values = [for (final entry in entries) ?entry.values[mark.id]];
    if (values.isEmpty) return '';
    if (mark.kind == MarkKind.check) {
      final yes = values.where((v) => v > 0).length;
      return '${mark.name}: $yes von ${values.length} Angaben ja';
    }
    values.sort();
    final mean = values.reduce((a, b) => a + b) / values.length;
    return '${mark.name}: ${values.length} Angaben, von '
        '${showNumber(values.first)} bis ${mark.show(values.last)}, im Mittel '
        '${showNumber(mean)}';
  }

  final moods = [
    if (choice.mood)
      for (final mood in Mood.values)
        if (entries.where((e) => e.mood == mood).length case final n when n > 0)
          '${mood.label} $n-mal',
  ];
  return [
    'Eigene Aufzeichnungen, ${_date(entries.first.at)} bis '
        '${_date(entries.last.at)}',
    '',
    if (moods.isNotEmpty) 'Befinden: ${moods.join(', ')}',
    for (final mark in choice.marks)
      if (span(mark) case final line when line.isNotEmpty) line,
    for (final entry in entries) ...[
      '',
      '${_date(entry.at)}, ${showTime(entry.at)}',
      if (DiaryEntry(
            id: '',
            at: entry.at,
            mood: choice.mood ? entry.mood : null,
            values: entry.values,
          ).facts(choice.marks).join(', ')
          case final line when line.isNotEmpty)
        line,
      if (choice.texts && entry.text.isNotEmpty) entry.text,
    ],
  ].join('\n');
}

/// Eine Zelle nach RFC 4180. Beginnt sie wie eine Formel, steht ein Hochkomma
/// davor, sonst führte eine Tabellenkalkulation sie aus.
String csvCell(String text) {
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
  return RegExp('[;"\r\n]').hasMatch(safe)
      ? '"${safe.replaceAll('"', '""')}"'
      : safe;
}

/// Mit Strichpunkt und Komma als Dezimalzeichen, wie es deutsche
/// Tabellenprogramme erwarten.
String reportCsv(Iterable<DiaryEntry> all, ReportChoice choice) => [
  [
    'Datum',
    'Uhrzeit',
    if (choice.mood) 'Befinden',
    for (final mark in choice.marks)
      mark.unit.isEmpty ? mark.name : '${mark.name} (${mark.unit})',
    if (choice.texts) 'Text',
  ],
  for (final entry in _chosen(all, choice))
    [
      _date(entry.at),
      showTime(entry.at),
      if (choice.mood) entry.mood?.label ?? '',
      for (final mark in choice.marks)
        switch (entry.values[mark.id]) {
          null => '',
          final value when mark.kind == MarkKind.check => mark.show(value),
          final value => showNumber(value),
        },
      if (choice.texts) entry.text,
    ],
].map((row) => '${row.map(csvCell).join(';')}\r\n').join();
