/// Suche in Fragen und Antworten. Läuft nur auf diesem Gerät.
library;

const _filler = {
  'aber', 'alle', 'als', 'also', 'am', 'an', 'auch', 'auf', 'aus', 'bei', //
  'beim', 'bekomme', 'bin', 'bitte', 'da', 'damit', 'dann', 'das', 'dass',
  'dem', 'den', 'der', 'des', 'die', 'dies', 'diese', 'doch', 'du', 'ein',
  'eine', 'einem', 'einen', 'einer', 'er', 'es', 'etwas', 'fuer', 'geht',
  'gibt', 'habe', 'haben', 'hat', 'ich', 'ihr', 'im', 'in', 'ist', 'ja',
  'jemand', 'kann', 'kein', 'keine', 'kennt', 'koennen', 'man', 'mein',
  'meine', 'meinem', 'meinen', 'meiner', 'mich', 'mir', 'mit', 'muss', 'nach',
  'nicht', 'noch', 'nur', 'oder', 'ohne', 'schon', 'sein', 'sich', 'sie',
  'sind', 'so', 'soll', 'ueber', 'um', 'und', 'uns', 'vom', 'von', 'vor',
  'wann', 'war', 'warum', 'was', 'weil', 'weiss', 'welche', 'welcher',
  'welches', 'wenn', 'wer', 'werden', 'wie', 'will', 'wird', 'wo', 'zu', 'zum',
  'zur',
};

/// Klein geschrieben, Umlaute aufgelöst, Satzzeichen weg.
String _plain(String text) => text
    .toLowerCase()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Ohne Beugung: „Drucker“ und „Druckern“ sollen dasselbe sein.
String _stem(String word) {
  if (word.length < 5) return word;
  final short = word.replaceFirst(RegExp(r'(ern|en|er|es|em|e|n|s)$'), '');
  return short.length < 4 ? word : short;
}

/// Die Wörter, auf die es ankommt. Sind es lauter Füllwörter, zählen alle.
Set<String> wordsIn(String text) {
  final all = [
    for (final word in _plain(text).split(' '))
      if (word.isNotEmpty) word,
  ];
  final useful = all.where((w) => w.length > 1 && !_filler.contains(w));
  return {for (final word in useful.isEmpty ? all : useful) _stem(word)};
}

/// Texte zum Durchsuchen, jeder mit seinem Gewicht.
class Searchable {
  Searchable(Iterable<(String text, int weight)> parts)
    : _parts = [for (final (text, weight) in parts) (_plain(text), weight)];

  final List<(String, int)> _parts;

  /// Wie gut [words] passen und welcher Anteil davon vorkommt. Lange Wörter
  /// zählen auch mitten in anderen, „Drucker“ also in „Laserdrucker“.
  ({int score, double share}) match(Set<String> words) {
    var (score, found) = (0, 0);
    for (final word in words) {
      var best = 0;
      for (final (text, weight) in _parts) {
        if (weight > best && _contains(text, word)) best = weight;
      }
      score += best;
      if (best > 0) found++;
    }
    return (score: score, share: words.isEmpty ? 0 : found / words.length);
  }

  static bool _contains(String text, String word) =>
      word.length > 3 ? text.contains(word) : ' $text'.contains(' $word');
}
