/// Was sich in einem Profil angeben lässt. Alles ist freiwillig, und zu fast
/// allem passt auch eine eigene Angabe.
///
/// Die Kennungen stehen in Profilen auf fremden Geräten: nur ergänzen, nie
/// umdeuten oder wiederverwenden.
library;

/// Was jemand sucht. Jede Art hat eigene Treffpunkte, ein eigenes Profil und
/// eine eigene Oberfläche.
enum Mode {
  serious('Beziehung', 'Du suchst jemanden, der bleibt.'),
  tonight('One-Night', 'Unverbindlich, bald und mit klaren Absprachen.'),
  friends('Freundschaft', 'Menschen, die dasselbe gern tun wie du.');

  const Mode(this.label, this.tagline);

  final String label;
  final String tagline;

  static Mode? parse(Object? value) => Mode.values.asNameMap()[value];
}

const genders = {'w': 'Frau', 'm': 'Mann', 'd': 'Nichtbinär'};
const gendersWanted = {'w': 'Frauen', 'm': 'Männer', 'd': 'Nichtbinäre'};

/// Eine Angabe mit festen Antworten. Sie kann auch Bedingung sein.
class Fact {
  const Fact(
    this.id,
    this.label,
    this.options, {
    this.modes = Mode.values,
    this.inChat = false,
  });

  final String id;
  final String label;
  final Map<String, String> options;
  final List<Mode> modes;

  /// Geht nie an einen Treffpunkt, sondern nur in ein Gespräch, wenn man es dort
  /// selbst sendet. Gilt für alles, was die Gesundheit betrifft.
  final bool inChat;
}

const _long = [Mode.serious];
const _love = [Mode.serious, Mode.tonight];

const facts = [
  Fact('kids', 'Kinder', {
    'want': 'Wünscht sich Kinder',
    'none': 'Möchte keine Kinder',
    'have': 'Hat Kinder',
    'haveMore': 'Hat Kinder, möchte weitere',
    'open': 'Noch offen',
  }, modes: _long),
  Fact('form', 'Beziehungsform', {
    'mono': 'Zu zweit',
    'open': 'Offen',
    'poly': 'Mehrere Beziehungen',
    'unsure': 'Noch offen',
  }, modes: _long),
  Fact('living', 'Wohnen', {
    'together': 'Gern bald zusammen',
    'later': 'Zusammen, wenn es passt',
    'apart': 'Lieber getrennte Wohnungen',
  }, modes: _long),
  Fact('marriage', 'Heiraten', {
    'yes': 'Gern',
    'maybe': 'Vielleicht',
    'no': 'Eher nicht',
  }, modes: _long),
  Fact('pace', 'Tempo beim Kennenlernen', {
    'slow': 'Langsam',
    'normal': 'Wie es sich ergibt',
    'fast': 'Bald treffen',
  }, modes: _long),
  Fact('relocate', 'Umziehen', {
    'yes': 'Kann ich mir vorstellen',
    'region': 'Innerhalb der Region',
    'no': 'Bleibe, wo ich bin',
  }, modes: _long),
  Fact('education', 'Abschluss', {
    'school': 'Schule',
    'job': 'Ausbildung',
    'master': 'Meister oder Techniker',
    'uni': 'Studium',
    'phd': 'Promotion',
  }, modes: _long),
  Fact('religion', 'Glaube', {
    'none': 'Nicht gläubig',
    'christian': 'Christlich',
    'muslim': 'Muslimisch',
    'jewish': 'Jüdisch',
    'buddhist': 'Buddhistisch',
    'hindu': 'Hinduistisch',
    'spiritual': 'Spirituell',
    'other': 'Anders gläubig',
  }, modes: _long),
  Fact('status', 'Gerade', {
    'single': 'Solo',
    'openRelation': 'In offener Beziehung',
    'separated': 'Getrennt',
  }, modes: _love),
  Fact('height', 'Größe', {
    'a': 'Unter 160 cm',
    'b': '160 bis 169 cm',
    'c': '170 bis 179 cm',
    'd': '180 bis 189 cm',
    'e': 'Ab 190 cm',
  }, modes: _love),
  Fact('body', 'Figur', {
    'slim': 'Schlank',
    'fit': 'Sportlich',
    'average': 'Normal',
    'curvy': 'Kurvig',
    'big': 'Kräftig',
  }, modes: _love),
  Fact('smoke', 'Rauchen', {
    'no': 'Raucht nicht',
    'sometimes': 'Raucht gelegentlich',
    'yes': 'Raucht',
  }),
  Fact('drink', 'Alkohol', {
    'no': 'Trinkt nicht',
    'sometimes': 'Trinkt gelegentlich',
    'often': 'Trinkt gern',
  }),
  Fact(
    'food',
    'Ernährung',
    {
      'all': 'Isst alles',
      'veggie': 'Vegetarisch',
      'vegan': 'Vegan',
      'halal': 'Halal',
      'kosher': 'Koscher',
    },
    modes: [Mode.serious, Mode.friends],
  ),
  Fact(
    'pets',
    'Tiere',
    {
      'dog': 'Hat einen Hund',
      'cat': 'Hat eine Katze',
      'other': 'Hat andere Tiere',
      'like': 'Mag Tiere, hat keine',
      'allergy': 'Verträgt keine Tierhaare',
    },
    modes: [Mode.serious, Mode.friends],
  ),
  Fact(
    'protection',
    'Schutz',
    {
      'always': 'Immer mit Kondom',
      'prep': 'Nimmt PrEP, dazu Kondom nach Absprache',
      'talk': 'Vorher absprechen',
    },
    modes: [Mode.tonight],
    inChat: true,
  ),
  Fact(
    'tested',
    'Letzter Test',
    {
      'm3': 'In den letzten 3 Monaten',
      'm12': 'Im letzten Jahr',
      'older': 'Länger her',
    },
    modes: [Mode.tonight],
    inChat: true,
  ),
  Fact(
    'host',
    'Wo',
    {
      'mine': 'Bei mir geht',
      'yours': 'Lieber bei dir',
      'neutral': 'Lieber woanders, etwa im Hotel',
    },
    modes: [Mode.tonight],
  ),
  Fact(
    'group',
    'Am liebsten',
    {
      'two': 'Zu zweit',
      'small': 'In kleiner Runde',
      'big': 'Je mehr, desto besser',
    },
    modes: [Mode.friends],
  ),
  Fact(
    'energy',
    'Eher',
    {'quiet': 'Ruhig', 'both': 'Mal so, mal so', 'lively': 'Lebhaft'},
    modes: [Mode.friends],
  ),
  Fact(
    'stage',
    'Lebenslage',
    {
      'new': 'Neu in der Gegend',
      'student': 'Studium oder Ausbildung',
      'working': 'Berufstätig',
      'parent': 'Mit kleinen Kindern',
      'retired': 'Im Ruhestand',
    },
    modes: [Mode.friends],
  ),
];

List<Fact> factsOf(Mode mode) => [
  for (final f in facts)
    if (f.modes.contains(mode)) f,
];

Fact? factById(String id) => facts.where((f) => f.id == id).firstOrNull;

/// Vorschläge für „Was genau suchst du?“. Eigene Angaben gehen immer.
const intents = {
  Mode.serious: [
    'Feste Beziehung',
    'Familie gründen',
    'Zusammen alt werden',
    'Neuanfang nach einer Trennung',
    'Patchwork',
    'Erst Freundschaft, dann mehr',
  ],
  Mode.tonight: [
    'Eine Nacht',
    'Gern auch öfter',
    'Erst etwas trinken',
    'Kuscheln',
    'Küssen und schauen',
    'Zärtlich',
    'Leidenschaftlich',
    'Neues ausprobieren',
    'Zu dritt',
    'Ohne Übernachten',
    'Mit Frühstück',
  ],
  Mode.friends: [
    'Feste Freundschaften',
    'Jemanden für ein Hobby',
    'Eine Gruppe',
    'Leute in der neuen Stadt',
    'Sport zusammen',
    'Reden bei Kaffee',
    'Online spielen',
    'Sprache üben',
    'Eltern mit Kindern',
  ],
};

/// Was nicht geht. Steht im Profil gleich oben, damit niemand fragen muss.
const limits = [
  'Kein Alkohol vorher',
  'Keine Drogen',
  'Kein Rauchen',
  'Erst an einem öffentlichen Ort treffen',
  'Keine Fotos und Videos',
  'Keine Vergebenen',
  'Nichts ohne Kondom',
  'Keine Übernachtung',
];

/// Leitfragen. Die Antworten sind das, worauf andere reagieren.
const prompts = {
  Mode.serious: [
    'Ein guter Sonntag',
    'Das solltest du über mich wissen',
    'Zum ersten Treffen',
    'Mein Umfeld sagt über mich',
    'Dabei vergesse ich die Zeit',
    'Das habe ich aus früheren Beziehungen gelernt',
    'So zeige ich, dass ich jemanden mag',
    'In fünf Jahren',
    'Darüber lache ich',
    'Darüber kann ich lange reden',
  ],
  Mode.tonight: [
    'Darauf habe ich Lust',
    'So stelle ich mir den Abend vor',
    'Das macht mich neugierig',
    'Mein bester Spruch',
  ],
  Mode.friends: [
    'Das würde ich gern wieder öfter machen',
    'Dafür stehe ich früh auf',
    'Das kann ich dir beibringen',
    'Das möchte ich lernen',
    'Ein perfekter Samstag',
    'Darüber kann ich lange reden',
  ],
};

/// Eine Frage zu Werten und Alltag. Man gibt die eigene Antwort, welche man
/// beim anderen gut findet, und wie wichtig das ist.
class Question {
  const Question(this.id, this.topic, this.text, this.options);

  final String id;
  final String topic;
  final String text;
  final List<String> options;
}

const questions = [
  Question('money', 'Alltag', 'Wie gehst du mit Geld um?', [
    'Ich spare zuerst',
    'Ausgewogen',
    'Ich lebe jetzt',
  ]),
  Question('account', 'Alltag', 'Wie teilt ein Paar das Geld?', [
    'Alles gemeinsam',
    'Gemeinsames Konto und jeder ein eigenes',
    'Alles getrennt',
  ]),
  Question('tidy', 'Alltag', 'Wie ordentlich ist es bei dir?', [
    'Alles hat seinen Platz',
    'Ordentlich genug',
    'Kreatives Durcheinander',
  ]),
  Question('chores', 'Alltag', 'Wer macht den Haushalt?', [
    'Beide gleich viel',
    'Wer mehr Zeit hat',
    'Jeder, was ihm liegt',
  ]),
  Question('rhythm', 'Alltag', 'Wann bist du wach?', [
    'Früh auf',
    'Dazwischen',
    'Nachts am besten',
  ]),
  Question('evening', 'Alltag', 'Ein freier Abend?', [
    'Zu Hause',
    'Mal so, mal so',
    'Unterwegs',
  ]),
  Question('closeness', 'Nähe', 'Wie viel Zeit zu zweit?', [
    'So viel wie möglich',
    'Mehrere Abende in der Woche',
    'Jeder braucht viel eigene Zeit',
  ]),
  Question('conflict', 'Nähe', 'Es gibt Streit. Was hilft dir?', [
    'Sofort klären',
    'Eine Nacht darüber schlafen',
    'Erst einmal Abstand',
  ]),
  Question('touch', 'Nähe', 'Wie wichtig ist dir körperliche Nähe im Alltag?', [
    'Sehr wichtig',
    'Schön, aber nicht ständig',
    'Weniger wichtig',
  ]),
  Question('sex', 'Nähe', 'Wie wichtig ist dir Sex in einer Beziehung?', [
    'Sehr wichtig',
    'Wichtig, aber nicht das Wichtigste',
    'Weniger wichtig',
    'Brauche ich nicht',
  ]),
  Question('phone', 'Nähe', 'Dürfte dein Gegenüber dein Handy lesen?', [
    'Ja, jederzeit',
    'Wenn es einen Grund gibt',
    'Nein, das ist privat',
  ]),
  Question('exes', 'Nähe', 'Freundschaft mit Verflossenen?', [
    'Völlig in Ordnung',
    'Kommt darauf an',
    'Lieber nicht',
  ]),
  Question('career', 'Leben', 'Welche Rolle spielt die Arbeit?', [
    'Sie steht weit oben',
    'Wichtig, aber nicht alles',
    'Ich arbeite, um zu leben',
  ]),
  Question('place', 'Leben', 'Wo möchtest du leben?', [
    'In der Stadt',
    'Am Stadtrand',
    'Auf dem Land',
    'Ist mir gleich',
  ]),
  Question('family', 'Leben', 'Wie oft siehst du deine Familie?', [
    'Mehrmals in der Woche',
    'Ab und zu',
    'Selten oder nie',
  ]),
  Question('upbringing', 'Leben', 'Wie erzieht man Kinder?', [
    'Mit klaren Regeln',
    'Mit wenigen, aber festen Regeln',
    'Mit viel Freiheit',
    'Betrifft mich nicht',
  ]),
  Question('travel', 'Leben', 'Der beste Urlaub?', [
    'Aktiv und viel sehen',
    'Am Strand liegen',
    'Zu Hause bleiben',
    'Einfach losfahren',
  ]),
  Question('politics', 'Haltung', 'Müssen sich Paare politisch einig sein?', [
    'In den Grundfragen ja',
    'Nein, aber es braucht Respekt',
    'Politik ist mir nicht wichtig',
  ]),
  Question('climate', 'Haltung', 'Wie sehr achtest du auf die Umwelt?', [
    'Ich richte vieles danach aus',
    'Wo es leicht geht',
    'Kaum',
  ]),
  Question('faith', 'Haltung', 'Welche Rolle spielt Glaube im Alltag?', [
    'Eine große',
    'Eine kleine',
    'Keine',
  ]),
  Question('honesty', 'Haltung', 'Ist eine kleine Notlüge in Ordnung?', [
    'Nein',
    'Wenn sie jemanden schont',
    'Klar',
  ]),
  Question('help', 'Haltung', 'Wenn es dir schlecht geht, möchtest du', [
    'Reden',
    'In den Arm genommen werden',
    'Eine Lösung finden',
    'In Ruhe gelassen werden',
  ]),
];

/// Interessen nach Gebiet. Der Name ist zugleich die Kennung, eigene Einträge
/// zählen deshalb genauso.
const interestAreas = {
  'Draußen': [
    'Wandern',
    'Klettern',
    'Radfahren',
    'Mountainbike',
    'Camping',
    'Angeln',
    'Gärtnern',
    'Kanu',
    'Segeln',
    'Vögel beobachten',
    'Hunderunden',
    'Sterne beobachten',
  ],
  'Sport': [
    'Bouldern',
    'Laufen',
    'Fußball',
    'Volleyball',
    'Badminton',
    'Tennis',
    'Tischtennis',
    'Schwimmen',
    'Krafttraining',
    'Yoga',
    'Kampfsport',
    'Skifahren',
    'Skaten',
    'Reiten',
  ],
  'Spiele': [
    'Brettspiele',
    'Rollenspiele',
    'Schach',
    'Skat',
    'Poker',
    'PC-Spiele',
    'Konsole',
    'Retro-Spiele',
    'Kneipenquiz',
    'Escape Rooms',
  ],
  'Machen': [
    'Kochen',
    'Backen',
    'Heimwerken',
    'Nähen',
    'Stricken',
    'Töpfern',
    'Malen',
    'Modellbau',
    '3D-Druck',
    'Programmieren',
    'Elektronik',
    'Autos schrauben',
    'Fotografieren',
    'Schreiben',
  ],
  'Musik': [
    'Konzerte',
    'Festivals',
    'Gitarre',
    'Klavier',
    'Schlagzeug',
    'Singen',
    'Chor',
    'Band',
    'Techno',
    'Metal',
    'Klassik',
    'Platten sammeln',
  ],
  'Kultur': [
    'Kino',
    'Serien',
    'Theater',
    'Museen',
    'Lesen',
    'Buchclub',
    'Anime',
    'Geschichte',
    'Philosophie',
    'Sprachen',
  ],
  'Ausgehen': [
    'Tanzen',
    'Kneipen',
    'Cafés',
    'Restaurants testen',
    'Karaoke',
    'Flohmärkte',
    'Stadtfeste',
    'Sauna',
  ],
  'Miteinander': [
    'Ehrenamt',
    'Politik',
    'Spazieren und reden',
    'Kinder und Spielplatz',
    'Reisen',
    'Meditieren',
    'Neue Leute kennenlernen',
  ],
};

/// Das Gebiet, zu dem [interest] gehört, sonst `null`.
String? areaOf(String interest) {
  final wanted = interest.toLowerCase();
  for (final MapEntry(:key, :value) in interestAreas.entries) {
    if (value.any((i) => i.toLowerCase() == wanted)) return key;
  }
  return null;
}

const interestLevels = ['Neugierig', 'Ab und zu', 'Regelmäßig', 'Mit Herzblut'];

/// Wann jemand Zeit hat: Wochentag mal drei plus Tageszeit.
const dayNames = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const dayParts = ['vormittags', 'nachmittags', 'abends'];
const slotCount = 21;

String slotName(int slot) => '${dayNames[slot ~/ 3]} ${dayParts[slot % 3]}';

/// Fragen, die im Gespräch beide beantworten, bevor sie die Antwort des anderen
/// sehen.
const chatQuestions = {
  Mode.serious: [
    'Wann hast du dich zuletzt so richtig gefreut?',
    'Was würdest du an deinem Alltag sofort ändern?',
    'Welche Eigenschaft magst du an dir selbst?',
    'Was hat dich in den letzten Jahren verändert?',
    'Wofür bist du deinen Eltern dankbar?',
    'Was sollte man über dich wissen, bevor man mit dir verreist?',
    'Welche Kleinigkeit macht dich sofort glücklich?',
    'Wovon träumst du schon lange?',
  ],
  Mode.tonight: [
    'Was wäre heute ein perfekter Anfang?',
    'Bar, Spaziergang oder Sofa?',
    'Was ist dir wichtig, damit du dich wohlfühlst?',
    'Was geht für dich gar nicht?',
    'Woran merkst du, dass es knistert?',
  ],
  Mode.friends: [
    'Was wolltest du immer schon mal ausprobieren?',
    'Welches Spiel, welcher Film oder welches Buch geht immer?',
    'Lieber spontan oder fest verabredet?',
    'Was hast du zuletzt Neues gelernt?',
    'Mit wem hattest du zuletzt richtig Spaß, und wobei?',
  ],
};
