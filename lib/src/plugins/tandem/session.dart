import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';

/// Eine Übungszeit, die gerecht geteilt ist: erst die eine Sprache, dann die
/// andere.
class Session {
  const Session({
    required this.first,
    required this.second,
    required this.minutes,
    required this.start,
  });

  static Session? of(PluginCard card) {
    if (card.kind != kind) return null;
    final data = card.data;
    final (first, second) = (data.text('first', 8), data.text('second', 8));
    final minutes = data.whole('minutes', min: 1, max: 60);
    final start = data.time('start');
    if (!languages.containsKey(first) ||
        !languages.containsKey(second) ||
        minutes == null ||
        start == null ||
        // Beginnt mit dem Absenden, nicht irgendwann.
        start.difference(card.at).abs() > const Duration(minutes: 10)) {
      return null;
    }
    return Session(
      first: first,
      second: second,
      minutes: minutes,
      start: start,
    );
  }

  /// Art der Karte.
  static const kind = 'session';

  final String first;
  final String second;

  /// Je Sprache.
  final int minutes;
  final DateTime start;

  DateTime get middle => start.add(Duration(minutes: minutes));
  DateTime get end => middle.add(Duration(minutes: minutes));

  bool isRunning(DateTime now) => now.isBefore(end);

  /// Welche Sprache gerade dran ist und wie lange noch. `null`: vorbei.
  (String, Duration)? at(DateTime now) => now.isBefore(middle)
      ? (first, middle.difference(now.isBefore(start) ? start : now))
      : now.isBefore(end)
      ? (second, end.difference(now))
      : null;
}

/// Ein Wort aus einem Gespräch, zum Wiederholen. Bleibt auf dem Gerät.
class Word {
  const Word({
    required this.word,
    required this.meaning,
    this.lang = '',
    this.box = 0,
    required this.due,
  });

  static Word? fromJson(Object? json) {
    if (json is! Map) return null;
    final (word, meaning) = (json.text('word', 120), json.text('meaning', 200));
    if (word.isEmpty || meaning.isEmpty) return null;
    return Word(
      word: word,
      meaning: meaning,
      lang: json.text('lang', 8),
      box: json.whole('box', max: _pauses.length - 1) ?? 0,
      due: json.time('due') ?? DateTime(2000),
    );
  }

  final String word;
  final String meaning;
  final String lang;

  /// Wie sicher es sitzt.
  final int box;
  final DateTime due;

  /// Tage bis zur nächsten Wiederholung.
  static const _pauses = [0, 1, 3, 7, 21, 60];

  Map<String, dynamic> toJson() => {
    'word': word,
    'meaning': meaning,
    'lang': lang,
    'box': box,
    'due': due.millisecondsSinceEpoch,
  };

  bool isDue(DateTime now) => !due.isAfter(now);

  Word answered({required bool knew, required DateTime now}) {
    final next = knew ? (box + 1).clamp(0, _pauses.length - 1) : 0;
    return Word(
      word: word,
      meaning: meaning,
      lang: lang,
      box: next,
      // Nicht Gewusstes kommt am selben Tag noch einmal.
      due: knew
          ? dayOf(now).add(Duration(days: _pauses[next]))
          : now.add(const Duration(minutes: 5)),
    );
  }
}

/// Ein Teil eines verbesserten Satzes.
enum Change { same, gone, added }

/// Vergleicht zwei Sätze Wort für Wort, über die längste gemeinsame Folge.
List<(Change, String)> diffWords(String before, String after) {
  List<String> split(String text) => [
    for (final word in text.trim().split(RegExp(r'\s+')))
      if (word.isNotEmpty) word,
  ];
  final (a, b) = (split(before), split(after));
  // Bei sehr langen Texten lohnt der Vergleich nicht.
  if (a.length * b.length > 40000) {
    return [(Change.gone, before), (Change.added, after)];
  }
  final common = [
    for (var i = 0; i <= a.length; i++) List.filled(b.length + 1, 0),
  ];
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      common[i][j] = a[i] == b[j]
          ? common[i + 1][j + 1] + 1
          : common[i + 1][j] >= common[i][j + 1]
          ? common[i + 1][j]
          : common[i][j + 1];
    }
  }
  final out = <(Change, String)>[];
  var (i, j) = (0, 0);
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] == b[j]) {
      out.add((Change.same, a[i]));
      i++;
      j++;
    } else if (i < a.length &&
        (j == b.length || common[i + 1][j] >= common[i][j + 1])) {
      out.add((Change.gone, a[i++]));
    } else {
      out.add((Change.added, b[j++]));
    }
  }
  return out;
}
