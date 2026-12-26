import '../../plugin/kit/kit.dart';

/// Die Teile eines Plans für schwere Zeiten, in der Reihenfolge, in der man sie
/// durchgeht. Aufbau nach dem Safety Plan von Stanley und Brown (2012).
enum PlanPart {
  signs(
    'Woran ich es merke',
    'Gedanken, Gefühle oder Situationen, mit denen es anfängt.',
    'Ich schlafe kaum und sage alles ab',
  ),
  self(
    'Was mir allein hilft',
    'Dinge, die du sofort tun kannst, ohne jemanden zu brauchen.',
    'Kalt duschen, Musik, mit dem Hund raus',
  ),
  places(
    'Wo ich auf andere Gedanken komme',
    'Orte und Menschen, bei denen du nicht darüber reden musst.',
    'Bücherei, Sportplatz, bei Mira in der Küche',
  ),
  people(
    'Wem ich sagen kann, wie es mir geht',
    'Menschen, die Bescheid wissen dürfen, mit Nummer.',
    'Mira',
    hasNumber: true,
  ),
  experts(
    'Fachleute und Notdienst',
    'Praxis, Klinik, Krisendienst, mit Nummer.',
    'Praxis Dr. Yilmaz',
    hasNumber: true,
  ),
  safe(
    'Wie ich meine Umgebung sicher mache',
    'Was du weggibst oder wegschließt, und wer dir dabei hilft.',
    'Mira nimmt die Tabletten mit',
  ),
  reasons(
    'Was mich hält',
    'Menschen, Tiere, Pläne, Sätze, die dir wichtig sind.',
    'Im Sommer ans Meer',
  );

  const PlanPart(this.title, this.hint, this.example, {this.hasNumber = false});

  final String title;
  final String hint;
  final String example;
  final bool hasNumber;
}

/// Der Plan ist der eigene, beim Lesen fällt nichts weg.
const _whole = 1 << 30;

class PlanLine {
  const PlanLine(this.text, [this.number = '']);

  static PlanLine? of(Map<dynamic, dynamic> data) {
    final text = data.text('text', _whole);
    return text.isEmpty ? null : PlanLine(text, data.text('number', _whole));
  }

  final String text;
  final String number;

  Map<String, dynamic> toData() => {
    'text': text,
    if (number.isNotEmpty) 'number': number,
  };
}

class Plan {
  const Plan([this.parts = const {}]);

  static Plan of(Map<dynamic, dynamic> data) => Plan({
    for (final part in PlanPart.values)
      if ([
            for (final line in data.maps(part.name, max: _whole))
              ?PlanLine.of(line),
          ]
          case final lines when lines.isNotEmpty)
        part: lines,
  });

  final Map<PlanPart, List<PlanLine>> parts;

  bool get isEmpty => parts.isEmpty;

  List<PlanLine> operator [](PlanPart part) => parts[part] ?? const [];

  Plan change(PlanPart part, List<PlanLine> lines) =>
      Plan({...parts, part: lines}..removeWhere((_, lines) => lines.isEmpty));

  Map<String, dynamic> toData() => {
    'v': 1,
    for (final MapEntry(:key, :value) in parts.entries)
      key.name: [for (final line in value) line.toData()],
  };

  /// Zum Weitergeben an jemanden, dem man vertraut.
  String get asText => [
    'Mein Plan für schwere Zeiten',
    for (final part in PlanPart.values)
      if (this[part] case final lines when lines.isNotEmpty) ...[
        '',
        part.title,
        for (final line in lines)
          '- ${line.text}${line.number.isEmpty ? '' : ', ${line.number}'}',
      ],
  ].join('\n');
}
