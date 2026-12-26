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
    this.key = '',
    this.owner = '',
    this.stopped,
  });

  static Session? of(PluginCard card) {
    // Bearbeiten ließe die Zeit nachträglich verschieben.
    if (card.kind != kind || card.edited) return null;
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
      key: data.text('key', 40),
      owner: card.sender.id,
    );
  }

  /// Die jüngste Übungszeit eines Gesprächs. Beenden können sie beide.
  static Session? latest(List<PluginCard> cards) {
    final session = cards.reversed.map(of).nonNulls.firstOrNull;
    if (session == null || session.key.isEmpty) return session;
    for (final card in cards) {
      if (card.kind != stopKind ||
          card.edited ||
          card.data.text('for', 40) != session.key ||
          card.data.text('owner', 255) != session.owner) {
        continue;
      }
      final at = card.at.isBefore(session.start) ? session.start : card.at;
      return at.isBefore(session.end) ? session._stoppedAt(at) : session;
    }
    return session;
  }

  /// Arten der Karten.
  static const kind = 'session';
  static const stopKind = 'session-stop';

  final String first;
  final String second;

  /// Je Sprache.
  final int minutes;
  final DateTime start;

  /// Kennung, gültig nur zusammen mit [owner]. Ältere Karten haben keine.
  final String key;
  final String owner;

  /// Vorzeitig beendet.
  final DateTime? stopped;

  DateTime get middle => start.add(Duration(minutes: minutes));
  DateTime get end => stopped ?? middle.add(Duration(minutes: minutes));

  Session _stoppedAt(DateTime at) => Session(
    first: first,
    second: second,
    minutes: minutes,
    start: start,
    key: key,
    owner: owner,
    stopped: at,
  );

  /// Wie lange welche Sprache dran war, in ganzen Minuten.
  Map<String, int> get spent {
    final turn = end.isBefore(middle) ? end : middle;
    return {
      first: turn.difference(start).inMinutes,
      if (end.isAfter(middle)) second: end.difference(middle).inMinutes,
    };
  }

  /// Welche Sprache gerade dran ist und wie lange noch. `null`: vorbei.
  (String, Duration)? at(DateTime now) => !now.isBefore(end)
      ? null
      : now.isBefore(middle)
      ? (first, middle.difference(now.isBefore(start) ? start : now))
      : (second, end.difference(now));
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
