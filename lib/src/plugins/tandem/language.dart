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

/// Einstiege ins Gespräch. Gezeigt werden sie in beiden Sprachen des Paars, sofern
/// es dafür eine Fassung gibt.
const starters = <Map<String, String>>[
  {
    'de': 'Was hast du heute schon gemacht?',
    'en': 'What have you done today so far?',
    'fr': 'Qu’est-ce que tu as fait aujourd’hui ?',
    'es': '¿Qué has hecho hoy?',
    'it': 'Che cosa hai fatto oggi?',
  },
  {
    'de': 'Welches Gericht kochst du am liebsten, und wie geht es?',
    'en': 'What is your favourite dish to cook, and how do you make it?',
    'fr': 'Quel plat préfères-tu cuisiner, et comment le prépares-tu ?',
    'es': '¿Qué plato te gusta más cocinar y cómo se hace?',
    'it': 'Qual è il piatto che cucini più volentieri e come si prepara?',
  },
  {
    'de': 'Beschreib den Weg von deiner Haustür zum nächsten Laden.',
    'en': 'Describe the way from your front door to the nearest shop.',
    'fr': 'Décris le chemin de ta porte au magasin le plus proche.',
    'es': 'Describe el camino desde tu puerta hasta la tienda más cercana.',
    'it': 'Descrivi la strada da casa tua al negozio più vicino.',
  },
  {
    'de': 'Was ist in deiner Sprache höflich und klingt in anderen seltsam?',
    'en': 'What is polite in your language but sounds odd in others?',
    'fr': 'Qu’est-ce qui est poli dans ta langue mais étrange dans d’autres ?',
    'es': '¿Qué es cortés en tu idioma pero suena raro en otros?',
    'it': 'Che cosa è gentile nella tua lingua ma suona strano in altre?',
  },
  {
    'de': 'Erzähl von einem Ort, an den du gern zurückkehrst.',
    'en': 'Tell me about a place you like to go back to.',
    'fr': 'Parle-moi d’un endroit où tu aimes retourner.',
    'es': 'Háblame de un lugar al que te gusta volver.',
    'it': 'Parlami di un posto in cui torni volentieri.',
  },
  {
    'de': 'Welches Wort deiner Sprache lässt sich kaum übersetzen?',
    'en': 'Which word in your language is hard to translate?',
    'fr': 'Quel mot de ta langue est difficile à traduire ?',
    'es': '¿Qué palabra de tu idioma es difícil de traducir?',
    'it': 'Quale parola della tua lingua è difficile da tradurre?',
  },
  {
    'de': 'Was machst du beruflich, und was war daran überraschend?',
    'en': 'What do you do for work, and what surprised you about it?',
    'fr': 'Quel est ton travail, et qu’est-ce qui t’a surpris ?',
    'es': '¿En qué trabajas y qué te sorprendió de tu trabajo?',
    'it': 'Che lavoro fai e che cosa ti ha sorpreso?',
  },
  {
    'de': 'Wie wird bei dir ein Geburtstag gefeiert?',
    'en': 'How do you celebrate birthdays where you live?',
    'fr': 'Comment fête-t-on un anniversaire chez toi ?',
    'es': '¿Cómo se celebra un cumpleaños donde vives?',
    'it': 'Come si festeggia un compleanno da te?',
  },
  {
    'de': 'Welches Buch oder welchen Film würdest du empfehlen, und warum?',
    'en': 'Which book or film would you recommend, and why?',
    'fr': 'Quel livre ou quel film conseillerais-tu, et pourquoi ?',
    'es': '¿Qué libro o película recomendarías y por qué?',
    'it': 'Quale libro o film consiglieresti e perché?',
  },
  {
    'de': 'Was würdest du mit einem freien Tag ohne Pläne anfangen?',
    'en': 'What would you do with a free day and no plans?',
    'fr': 'Que ferais-tu d’une journée libre sans projet ?',
    'es': '¿Qué harías con un día libre y sin planes?',
    'it': 'Che cosa faresti con un giorno libero e senza programmi?',
  },
];
