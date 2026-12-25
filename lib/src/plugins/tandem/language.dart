/// Sprachen mit ihrem Kürzel nach ISO 639. Die Kürzel stehen auf dem Server.
const languages = <String, String>{
  'de': 'Deutsch',
  'en': 'Englisch',
  'tr': 'Türkisch',
  'ar': 'Arabisch',
  'ru': 'Russisch',
  'uk': 'Ukrainisch',
  'pl': 'Polnisch',
  'ro': 'Rumänisch',
  'it': 'Italienisch',
  'es': 'Spanisch',
  'fr': 'Französisch',
  'pt': 'Portugiesisch',
  'nl': 'Niederländisch',
  'el': 'Griechisch',
  'fa': 'Persisch',
  'ku': 'Kurdisch',
  'sq': 'Albanisch',
  'bg': 'Bulgarisch',
  'sr': 'Serbisch',
  'hr': 'Kroatisch',
  'bs': 'Bosnisch',
  'mk': 'Mazedonisch',
  'sl': 'Slowenisch',
  'hu': 'Ungarisch',
  'cs': 'Tschechisch',
  'sk': 'Slowakisch',
  'sv': 'Schwedisch',
  'da': 'Dänisch',
  'no': 'Norwegisch',
  'fi': 'Finnisch',
  'is': 'Isländisch',
  'et': 'Estnisch',
  'lv': 'Lettisch',
  'lt': 'Litauisch',
  'ga': 'Irisch',
  'he': 'Hebräisch',
  'hi': 'Hindi',
  'ur': 'Urdu',
  'bn': 'Bengalisch',
  'pa': 'Panjabi',
  'ta': 'Tamil',
  'zh': 'Chinesisch',
  'ja': 'Japanisch',
  'ko': 'Koreanisch',
  'vi': 'Vietnamesisch',
  'th': 'Thailändisch',
  'id': 'Indonesisch',
  'tl': 'Filipino',
  'am': 'Amharisch',
  'ti': 'Tigrinya',
  'so': 'Somali',
  'sw': 'Suaheli',
  'ka': 'Georgisch',
  'hy': 'Armenisch',
  'ps': 'Paschtu',
  'gsw': 'Schweizerdeutsch',
  'nds': 'Plattdeutsch',
  'hsb': 'Obersorbisch',
  'gsg': 'Deutsche Gebärdensprache',
  'eo': 'Esperanto',
  'la': 'Latein',
};

/// Niveau nach dem Gemeinsamen Europäischen Referenzrahmen.
enum Level {
  a1('A1', 'Erste Sätze'),
  a2('A2', 'Einfache Gespräche'),
  b1('B1', 'Alltag klappt'),
  b2('B2', 'Fließend'),
  c1('C1', 'Sehr sicher'),
  c2('C2', 'Wie eine Muttersprache'),
  native('Muttersprache', 'Damit aufgewachsen');

  const Level(this.label, this.hint);

  final String label;
  final String hint;

  /// Gut genug, um jemandem zu helfen, der [learner] ist.
  bool canTeach(Level learner) =>
      index >= Level.c1.index || index >= Level.b2.index && learner.index <= 1;
}
