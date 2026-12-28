import 'question.dart';

/// Wortteile, an denen sich ein Thema erkennen lässt.
const _hints = {
  Topic.tech:
      'computer|laptop|handy|smartphone|iphone|android|windows|drucker|wlan|router|internet'
      '|e-?mail|passwort|\\bapp\\b|browser|update|usb|bildschirm|tastatur|software|tablet|fernseher',
  Topic.papers:
      '\\bamt\\b|finanzamt|jobcenter|bürgeramt|formular|bescheid|antrag|behörde|ausweis|steuer'
      '|kindergeld|elterngeld|rentenversicherung|widerspruch',
  Topic.home:
      'waschmaschine|spülmaschine|kühlschrank|heizung|abfluss|verstopft|wasserhahn|schimmel'
      '|dübel|bohren|streichen|tapete|fleck|reparieren|lampe|kaffeemaschine|möbel|undicht',
  Topic.garden:
      'garten|pflanze|blume|rasen|hecke|tomaten|beet|balkonkasten|blattläuse|unkraut|umtopfen'
      '|\\bbaum\\b|rosen|kompost|dünger',
  Topic.wheels:
      '\\bauto\\b|fahrrad|reifen|motor\\b|bremse|kette\\b|werkstatt|tüv|e-?bike|\\brad\\b|zündkerze'
      '|autobatterie|gangschaltung',
  Topic.learning:
      'schule|hausaufgabe|mathe|prüfung|referat|vokabel|studium|lernen|abitur|bruchrechnen'
      '|nachhilfe|klassenarbeit',
  Topic.language:
      'übersetz|englisch|französisch|spanisch|türkisch|arabisch|ukrainisch|polnisch|russisch'
      '|italienisch|auf deutsch',
  Topic.money:
      'vertrag|kündig|versicherung|\\bbank\\b|konto\\b|rechnung|\\bgeld\\b|kredit|mahnung'
      '|stromanbieter|\\brente\\b|nebenkosten',
  Topic.cooking:
      'koch|back(en|ofen|e\\b)|teig|rezept|kuchen|suppe|sauce|soße|\\bbrot\\b|einfrieren|\\bhefe'
      '|plätzchen',
  Topic.craft: 'näh(en|maschine|e\\b)|strick|häkel|bastel|\\bstoff\\b|knopf annähen|reißverschluss',
  Topic.hobby:
      'gitarre|klavier|schach|spielregel|brettspiel|videospiel|fotografier|wandern|angeln'
      '|\\bspiel\\b',
};

final _patterns = {
  for (final MapEntry(:key, :value) in _hints.entries) key: RegExp(value),
};

/// Themen, die zu [text] passen könnten, das wahrscheinlichste zuerst.
List<Topic> guessTopics(String text) {
  final lower = text.toLowerCase();
  final hits =
      [
        for (final topic in Topic.values)
          if (_patterns[topic]?.allMatches(lower).length case final count?
              when count > 0)
            (topic, count),
      ]..sort((a, b) {
        final more = b.$2.compareTo(a.$2);
        return more != 0 ? more : a.$1.index.compareTo(b.$1.index);
      });
  return [for (final (topic, _) in hits.take(3)) topic];
}
