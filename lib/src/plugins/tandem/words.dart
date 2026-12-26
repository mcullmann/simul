import '../../plugin/kit/kit.dart';
import 'language.dart';

/// Wie die Wörter abgefragt werden.
enum Drill {
  read('Verstehen', 'Du siehst das Wort und nennst die Bedeutung.'),
  recall('Sagen', 'Du siehst die Bedeutung und sagst das Wort.'),
  write('Schreiben', 'Du siehst die Bedeutung und schreibst das Wort.');

  const Drill(this.label, this.hint);

  final String label;
  final String hint;
}

/// Ein Wort oder ein verbesserter Satz zum Wiederholen. Bleibt auf dem Gerät.
class Word {
  Word({
    String? id,
    required this.word,
    required this.meaning,
    this.lang = '',
    this.example = '',
    this.isFix = false,
    this.box = 0,
    required this.due,
  }) : id = id ?? newKey();

  static const maxWord = 120;
  static const maxMeaning = 200;
  static const maxExample = 300;

  /// So lang darf ein verbesserter Satz sein.
  static const maxFix = 1000;

  /// Mehr nimmt die Sammlung nicht auf.
  static const maxCount = 5000;

  static Word? fromJson(Object? json) {
    if (json is! Map) return null;
    final fix = json.flag('fix');
    final (word, meaning) = (
      json.text('word', fix ? maxFix : maxWord),
      json.text('meaning', fix ? maxFix : maxMeaning),
    );
    if (word.isEmpty || meaning.isEmpty) return null;
    final id = json.text('id', 40);
    final lang = json.text('lang', 8);
    return Word(
      id: id.isEmpty ? null : id,
      word: word,
      meaning: meaning,
      lang: languages.containsKey(lang) ? lang : '',
      example: json.text('example', maxExample),
      isFix: fix,
      box: json.whole('box', max: _pauses.length - 1) ?? 0,
      due: json.time('due') ?? DateTime(2000),
    );
  }

  final String id;

  /// Bei einem verbesserten Satz die bessere Fassung.
  final String word;

  /// Bei einem verbesserten Satz die alte Fassung.
  final String meaning;
  final String lang;

  /// Ein Satz, in dem es vorkommt, oder die Erklärung zur Verbesserung.
  final String example;
  final bool isFix;

  /// Wie sicher es sitzt.
  final int box;
  final DateTime due;

  /// Tage bis zur nächsten Wiederholung.
  static const _pauses = [0, 1, 3, 7, 21, 60];

  Map<String, dynamic> toJson() => {
    'id': id,
    'word': word,
    'meaning': meaning,
    if (lang.isNotEmpty) 'lang': lang,
    if (example.isNotEmpty) 'example': example,
    if (isFix) 'fix': true,
    'box': box,
    'due': due.millisecondsSinceEpoch,
  };

  bool isDue(DateTime now) => !due.isAfter(now);

  /// Ob es dasselbe Wort ist. Gleiches in zwei Sprachen ist verschieden, ohne
  /// Angabe der Sprache gilt es als gleich.
  bool isSame(String word, String lang) =>
      this.word.toLowerCase() == word.trim().toLowerCase() &&
      (this.lang.isEmpty || lang.isEmpty || this.lang == lang);

  bool contains(String words) => [
    word,
    meaning,
    example,
  ].any((text) => text.toLowerCase().contains(words.toLowerCase()));

  Word answered({required bool knew, required DateTime now}) {
    final next = knew ? (box + 1).clamp(0, _pauses.length - 1) : 0;
    final today = dayOf(now);
    return _with(
      box: next,
      // Nicht Gewusstes kommt am selben Tag noch einmal. Tage zählt der
      // Kalender, sonst verschöbe sie die Zeitumstellung.
      due: knew
          ? DateTime(today.year, today.month, today.day + _pauses[next])
          : now.add(const Duration(minutes: 5)),
    );
  }

  /// Andere Angaben, der Lernstand bleibt.
  Word revised(WordDraft draft) => _with(
    word: draft.word,
    meaning: draft.meaning,
    lang: draft.lang,
    example: draft.example,
  );

  Word _with({
    String? word,
    String? meaning,
    String? lang,
    String? example,
    int? box,
    DateTime? due,
  }) => Word(
    id: id,
    word: word ?? this.word,
    meaning: meaning ?? this.meaning,
    lang: lang ?? this.lang,
    example: example ?? this.example,
    isFix: isFix,
    box: box ?? this.box,
    due: due ?? this.due,
  );
}

/// Was jemand zu einem Wort eingibt.
typedef WordDraft = ({
  String word,
  String meaning,
  String lang,
  String example,
});

/// Ob [meaning] schon in [known] steht. „Haus“ steckt zwar in „Haushalt“, ist
/// aber eine andere Bedeutung.
bool includesMeaning(String known, String meaning) {
  Set<String> parts(String text) => {
    for (final part in text.toLowerCase().split(RegExp('[;,]')))
      if (part.trim().isNotEmpty) part.trim().replaceAll(RegExp(r'\s+'), ' '),
  };
  return parts(known).containsAll(parts(meaning));
}

/// Ob eine getippte Antwort stimmt. Groß- und Kleinschreibung, Satzzeichen am
/// Rand und doppelte Leerzeichen zählen nicht, Akzente schon. [whole]: Es ist
/// ein Satz, Teile davon reichen nicht.
bool isRight(String answer, String word, {bool whole = false}) {
  final edge = RegExp(r'^[\s.,;:!?¡¿…"„“”«»()]+|[\s.,;:!?¡¿…"„“”«»()]+$');
  String plain(String text) => text
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(edge, '')
      .replaceAll(RegExp(r'\s+'), ' ');
  final said = plain(answer);
  // „colour / color“ und „ev, hane“ nennen mehrere richtige Antworten.
  return said.isNotEmpty &&
      (said == plain(word) ||
          !whole &&
              word.split(RegExp('[/;,]')).any((part) => plain(part) == said));
}

/// Wörter als Text, wie Anki ihn einliest: Spalten mit Tabulator getrennt.
String wordsAsText(Iterable<Word> words) {
  String cell(String text) {
    // Je Wort eine Zeile, sonst zerreißt es beim Einfügen in eine Tabelle.
    final line = text.replaceAll(RegExp(r'\s+'), ' ');
    return line.contains('"') || line.startsWith('#')
        ? '"${line.replaceAll('"', '""')}"'
        : line;
  }

  return [
    '#separator:tab',
    '#html:false',
    for (final word in words)
      [
        cell(word.word),
        cell(word.meaning),
        cell(word.example),
        word.lang,
      ].join('\t'),
  ].join('\n');
}

/// Liest eingefügten Text: die Ausgabe von [wordsAsText], den Textexport von
/// Anki oder eine Tabelle mit Tabulator, Semikolon, Komma oder „ = “ je Zeile.
/// Zeilen ohne Bedeutung entfallen.
List<WordDraft> wordsFromText(String text, {String lang = ''}) {
  // Eine Sammlung ist klein. Mehr wäre ein Versehen.
  if (text.length > 2000000) text = text.substring(0, 2000000);
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final head = <String, String>{};
  while (text.startsWith('#')) {
    final end = text.indexOf('\n');
    final line = end < 0 ? text : text.substring(0, end);
    final colon = line.indexOf(':');
    if (colon < 0) break;
    head[line.substring(1, colon).trim().toLowerCase()] = line
        .substring(colon + 1)
        .trim();
    text = end < 0 ? '' : text.substring(end + 1);
  }
  final separator = switch (head['separator']?.toLowerCase()) {
    'tab' || r'\t' => '\t',
    'semicolon' || ';' => ';',
    'comma' || ',' => ',',
    'pipe' || '|' => '|',
    'colon' || ':' => ':',
    _ => _guess(text),
  };
  // Kennung, Notiztyp, Stapel und Schlagwörter gehören nicht zum Wort.
  final extra = {
    for (final name in ['guid', 'notetype', 'deck', 'tags'])
      ?int.tryParse(head['$name column'] ?? ''),
  };
  final html = head['html']?.toLowerCase() == 'true';
  final out = <WordDraft>[];
  for (final row in _rows(text, separator)) {
    final cells = [
      for (final (i, cell) in row.indexed)
        if (!extra.contains(i + 1)) (html ? _plain(cell) : cell).trim(),
    ];
    if (cells.length < 2) continue;
    String at(int i, int max) => i < cells.length
        ? String.fromCharCodes(cells[i].runes.take(max)).trim()
        : '';
    final (word, meaning) = (at(0, Word.maxWord), at(1, Word.maxMeaning));
    if (word.isEmpty || meaning.isEmpty) continue;
    final said = cells.length > 3 ? cells[3] : '';
    out.add((
      word: word,
      meaning: meaning,
      example: at(2, Word.maxExample),
      lang: languages.containsKey(said) ? said : lang,
    ));
    if (out.length == Word.maxCount) break;
  }
  return out;
}

/// Das Trennzeichen, das in den meisten der ersten Zeilen vorkommt.
String _guess(String text) {
  final lines = text.split('\n').where((l) => l.trim().isNotEmpty).take(20);
  for (final separator in ['\t', ' = ', ';', ',']) {
    final hits = lines.where((line) => line.contains(separator)).length;
    if (hits > 0 && hits * 2 >= lines.length) return separator;
  }
  return '\t';
}

/// Zerlegt in Zeilen und Zellen. Steht eine Zelle ganz in Anführungszeichen,
/// darf darin alles vorkommen, auch ein Zeilenumbruch.
Iterable<List<String>> _rows(String text, String separator) sync* {
  final edge = RegExp.escape(separator);
  final quoted = RegExp('"([^"]*(?:""[^"]*)*)"(?=$edge|\n|\$)');
  final bare = RegExp('(?:(?!$edge)[^\n])*');
  var row = <String>[];
  for (var i = 0; i <= text.length;) {
    if (quoted.matchAsPrefix(text, i) case final match?) {
      row.add(match[1]!.replaceAll('""', '"'));
      i = match.end;
    } else {
      final match = bare.matchAsPrefix(text, i)!;
      row.add(match[0]!);
      i = match.end;
    }
    if (i < text.length && text[i] != '\n') {
      i += separator.length;
    } else {
      yield row;
      row = [];
      i++;
    }
  }
}

/// Kein Muster darf über den nächsten Anfang hinaus suchen: Bei Tausenden offenen
/// Klammern stünde die App sonst minutenlang.
String _plain(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>|</div>|</p>', caseSensitive: false), ' ')
    .replaceAll(RegExp('<[^<>]*>'), '')
    .replaceAll(RegExp(r'\[sound:[^\[\]]*\]'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ');
