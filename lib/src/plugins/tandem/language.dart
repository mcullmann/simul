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

/// Wie die Sprachen sich selbst nennen, damit sie auch findet, wer wenig Deutsch
/// kann.
const _ownNames = <String, String>{
  'en': 'English',
  'tr': 'Türkçe',
  'ar': 'العربية',
  'ru': 'Русский',
  'uk': 'Українська',
  'pl': 'Polski',
  'ro': 'Română',
  'it': 'Italiano',
  'es': 'Español',
  'fr': 'Français',
  'pt': 'Português',
  'nl': 'Nederlands',
  'el': 'Ελληνικά',
  'fa': 'فارسی',
  'ku': 'Kurdî',
  'sq': 'Shqip',
  'bg': 'Български',
  'sr': 'Српски',
  'hr': 'Hrvatski',
  'bs': 'Bosanski',
  'mk': 'Македонски',
  'sl': 'Slovenščina',
  'hu': 'Magyar',
  'cs': 'Čeština',
  'sk': 'Slovenčina',
  'sv': 'Svenska',
  'da': 'Dansk',
  'no': 'Norsk',
  'fi': 'Suomi',
  'is': 'Íslenska',
  'et': 'Eesti',
  'lv': 'Latviešu',
  'lt': 'Lietuvių',
  'ga': 'Gaeilge',
  'he': 'עברית',
  'hi': 'हिन्दी',
  'ur': 'اردو',
  'bn': 'বাংলা',
  'pa': 'ਪੰਜਾਬੀ',
  'ta': 'தமிழ்',
  'zh': '中文',
  'ja': '日本語',
  'ko': '한국어',
  'vi': 'Tiếng Việt',
  'th': 'ไทย',
  'id': 'Bahasa Indonesia',
  'am': 'አማርኛ',
  'ti': 'ትግርኛ',
  'so': 'Soomaali',
  'sw': 'Kiswahili',
  'ka': 'ქართული',
  'hy': 'Հայերեն',
  'ps': 'پښتو',
};

/// „Türkisch · Türkçe“.
String fullName(String code) => [languages[code], ?_ownNames[code]].join(' · ');

/// Ob [words] die Sprache meint, auf Deutsch oder in ihr selbst.
bool isNamed(String code, String words) =>
    fullName(code).toLowerCase().contains(words.trim().toLowerCase());

/// „Wollen wir zusammen üben?“
const greetings = <String, String>{
  'de': 'Wollen wir zusammen üben?',
  'en': 'Shall we practise together?',
  'fr': 'On s’entraîne ensemble ?',
  'es': '¿Practicamos juntos?',
  'it': 'Ci esercitiamo insieme?',
  'pt': 'Vamos praticar juntos?',
  'pl': 'Poćwiczymy razem?',
  'tr': 'Birlikte pratik yapalım mı?',
  'uk': 'Попрактикуємося разом?',
  'ru': 'Попрактикуемся вместе?',
  'ar': 'هل نتدرّب معًا؟',
  'fa': 'با هم تمرین کنیم؟',
  'ro': 'Exersăm împreună?',
};

final _rightToLeft = RegExp('[\u0591-\u07FF\uFB1D-\uFDFD\uFE70-\uFEFC]');
final _letter = RegExp(r'\p{L}', unicode: true);

/// Ob [text] von rechts nach links läuft, nach seinem ersten Buchstaben.
bool runsLeft(String text) {
  final first = _letter.firstMatch(text)?[0];
  return first != null && _rightToLeft.hasMatch(first);
}
