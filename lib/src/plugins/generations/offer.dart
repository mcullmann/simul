import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'prompts.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const offerKind = 'offer';
const storyKind = 'story';
const wishKind = 'wish';
const helloKind = 'hello';
const guideKind = 'guide';
const rhythmKind = 'rhythm';
const rhythmAnswerKind = 'rhythm-answer';

/// Zeichen an die Aufsicht eines Kreises.
const reportSignal = 'report';

/// Die Art der Tafel, die ein Lebensbuch ist.
const bookKind = 'book';

/// Was jemand sucht oder anbietet. Je zwei gehören zusammen.
enum Role {
  tell(
    'Erzählen',
    'Ich erzähle gern von früher',
    Icons.record_voice_over_outlined,
  ),
  listen('Zuhören', 'Ich höre gern zu und frage nach', Icons.hearing_outlined),
  needTech(
    'Hilfe mit Technik',
    'Ich brauche Hilfe mit Handy oder Computer',
    Icons.help_outline,
  ),
  helpTech(
    'Technik erklären',
    'Ich erkläre Handy und Computer in Ruhe',
    Icons.devices_outlined,
  ),
  teach(
    'Etwas beibringen',
    'Ich gebe weiter, was ich kann',
    Icons.construction_outlined,
  ),
  learn(
    'Etwas lernen',
    'Ich möchte ein Handwerk oder Können lernen',
    Icons.school_outlined,
  ),
  company(
    'Gesellschaft',
    'Ich möchte regelmäßig reden oder spazieren gehen',
    Icons.groups_2_outlined,
  );

  const Role(this.label, this.sentence, this.icon);

  final String label;
  final String sentence;
  final IconData icon;

  /// Zum Eingrenzen, damit sieben Rollen nicht sieben Knöpfe werden.
  Topic get topic => switch (this) {
    tell || listen || company => Topic.talk,
    needTech || helpTech => Topic.tech,
    teach || learn => Topic.skill,
  };

  /// Warum [name] mit dieser Rolle zu mir passt.
  String fit(String name) => switch (this) {
    tell => '$name erzählt gern, du hörst gern zu.',
    listen => '$name hört gern zu, du erzählst gern.',
    needTech => '$name braucht Hilfe mit Technik, du erklärst sie.',
    helpTech => '$name erklärt Technik, du suchst Hilfe damit.',
    teach => '$name gibt Können weiter, du möchtest lernen.',
    learn => '$name möchte lernen, du gibst Können weiter.',
    company => 'Ihr sucht beide Gesellschaft.',
  };

  Role get counterpart => switch (this) {
    tell => listen,
    listen => tell,
    needTech => helpTech,
    helpTech => needTech,
    teach => learn,
    learn => teach,
    company => company,
  };
}

enum Topic {
  talk('Reden'),
  tech('Technik'),
  skill('Können');

  const Topic(this.label);

  final String label;
}

/// Grob genug, um niemanden festzunageln.
enum AgeBand {
  young('18 bis 29'),
  adult('30 bis 49'),
  middle('50 bis 64'),
  older('65 bis 79'),
  oldest('80 und älter');

  const AgeBand(this.label);

  final String label;
}

enum Way {
  text('Schreiben', Icons.chat_bubble_outline),
  call('Telefonieren', Icons.call_outlined),
  video('Video', Icons.videocam_outlined),
  meet('Treffen', Icons.local_cafe_outlined);

  const Way(this.label, this.icon);

  final String label;
  final IconData icon;
}

class Offer {
  const Offer({
    this.roles = const {},
    this.age,
    this.ways = const {},
    this.topics = '',
    this.about = '',
    this.place,
    required this.until,
  });

  static const maxTopics = 160;
  static const maxAbout = 800;
  static const days = 60;

  static Offer? of(PluginCard card) {
    final data = card.data;
    final until = data.time('until');
    final roles = data.picks('roles', Role.values);
    // Ohne die Bestätigung, volljährig zu sein, zeigt Simul nichts an.
    if (until == null || roles.isEmpty || !data.flag('adult')) return null;
    final latest = card.at.add(const Duration(days: days + 1));
    return Offer(
      roles: roles,
      age: data.pick('age', AgeBand.values),
      ways: data.picks('ways', Way.values),
      topics: data.text('topics', maxTopics),
      about: data.text('about', maxAbout),
      place: placeFrom(data['place']),
      until: until.isAfter(latest) ? latest : until,
    );
  }

  final Set<Role> roles;
  final AgeBand? age;
  final Set<Way> ways;
  final String topics;
  final String about;
  final PluginPlace? place;
  final DateTime until;

  bool isOpen(DateTime now) => now.isBefore(until);

  String? get missing => roles.isEmpty
      ? 'Wähle, was du möchtest.'
      : ways.isEmpty
      ? 'Wähle, wie ihr reden könnt.'
      : ways.contains(Way.meet) && place == null
      ? 'Zum Treffen braucht es einen Ort.'
      : null;

  /// Worin [other] zu mir passt, aus dessen Sicht.
  Set<Role> fits(Offer other) => {
    for (final role in roles)
      if (other.roles.contains(role.counterpart)) role.counterpart,
  };

  /// Für einen Kreis, in den jeder ohne Weiteres hineinkommt, mit [forAnyone]:
  /// Dann fehlen Alter und Ort. Zusammen mit „Ich brauche Hilfe mit Technik“
  /// wäre das eine Liste, nach der Betrüger suchen.
  Map<String, dynamic> toData({bool forAnyone = false}) => {
    'roles': [for (final role in roles) role.name],
    if (age != null && !forAnyone) 'age': age!.name,
    'ways': [for (final way in ways) way.name],
    if (topics.isNotEmpty) 'topics': topics,
    if (about.isNotEmpty) 'about': about,
    if (place != null && ways.contains(Way.meet) && !forAnyone)
      'place': placeToData(place!),
    'until': until.millisecondsSinceEpoch,
    'adult': true,
  };

  String get asText => roles.map((role) => role.sentence).join('. ');

  Offer copyWith({
    Set<Role>? roles,
    AgeBand? Function()? age,
    Set<Way>? ways,
    String? topics,
    String? about,
    PluginPlace? Function()? place,
    DateTime? until,
  }) => Offer(
    roles: roles ?? this.roles,
    age: age == null ? this.age : age(),
    ways: ways ?? this.ways,
    topics: topics ?? this.topics,
    about: about ?? this.about,
    place: place == null ? this.place : place(),
    until: until ?? this.until,
  );
}

/// Eine Erinnerung, im Kreis oder im Lebensbuch.
class Story {
  const Story({
    this.prompt = '',
    required this.text,
    this.chapter,
    this.year,
    this.images = const [],
    this.sound,
  });

  static const maxText = 4000;
  static const maxPrompt = 200;
  static const maxImages = 4;
  static const firstYear = 1900;

  static Story? of(PluginCard card) {
    final data = card.data;
    final text = data.text('text', maxText);
    final sound = PluginSound.of(data['sound']);
    return text.isEmpty && sound == null
        ? null
        : Story(
            prompt: data.text('prompt', maxPrompt),
            text: text,
            chapter: data.pick('chapter', Chapter.values),
            year: data.whole('year', min: firstYear, max: card.at.year),
            images: card.images.take(maxImages).toList(),
            sound: sound,
          );
  }

  /// Die Frage dazu, oder eine eigene Überschrift.
  final String prompt;
  final String text;
  final Chapter? chapter;

  /// Wann es war, nicht wann es erzählt wurde.
  final int? year;
  final List<CardImage> images;

  /// Gesprochen statt oder neben [text].
  final CardSound? sound;

  Map<String, dynamic> toData() => {
    if (prompt.isNotEmpty) 'prompt': prompt,
    'text': text,
    if (chapter != null) 'chapter': chapter!.name,
    if (year != null) 'year': year,
    if (sound case final PluginSound sound) 'sound': sound.toData(),
  };

  Story withSound(CardSound? sound) => Story(
    prompt: prompt,
    text: text,
    chapter: chapter,
    year: year,
    images: images,
    sound: sound,
  );

  /// Für Clients, die den Bereich nicht kennen.
  String get asBody => text.isEmpty ? 'Eine gesprochene Geschichte' : text;

  bool matches(String query) {
    final all = '$prompt\n$text\n${year ?? ''}'.toLowerCase();
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => all.contains(word));
  }

  /// Zum Mitnehmen als Text.
  String get asText => [
    if (prompt.isNotEmpty || year != null)
      [if (prompt.isNotEmpty) prompt, if (year != null) '($year)'].join(' '),
    if (text.isNotEmpty) text,
    if (sound != null) '(gesprochen)',
  ].join('\n');
}

/// Eine Anleitung in einzelnen Schritten, zum Nachlesen auch ohne Hilfe.
class Guide {
  const Guide({required this.title, required this.steps, this.from = ''});

  static const maxSteps = 15;
  static const maxStep = 300;

  static Guide? fromData(Object? data) {
    if (data is! Map) return null;
    // Nicht mit `texts`, das Doppelte weglässt: „Tippe auf Weiter“ kommt oft
    // zweimal vor.
    final steps = [
      if (data['steps'] case final List<dynamic> all)
        for (final step in all.take(maxSteps))
          if ({'step': step}.text('step', maxStep) case final text
              when text.isNotEmpty)
            text,
    ];
    final title = data.text('title', 80);
    return title.isEmpty || steps.isEmpty
        ? null
        : Guide(title: title, steps: steps, from: data.text('from', 80));
  }

  final String title;
  final List<String> steps;

  /// Von wem, nur in der eigenen Ablage.
  final String from;

  /// Überschrift über einer fremden Anleitung, damit sie nicht wie eine von
  /// Simul aussieht.
  String get origin =>
      from.isEmpty ? 'Anleitung aus einem Gespräch' : 'Anleitung von $from';

  String get asText => [title, ...steps].join('\n');

  Map<String, dynamic> toData() => {
    'title': title,
    'steps': steps,
    if (from.isNotEmpty) 'from': from,
  };

  bool isSame(Guide other) =>
      title == other.title && steps.join('\n') == other.steps.join('\n');
}

/// Rat gegen Betrug am Telefon und im Netz, nach Hinweisen der Polizei.
const safetyRules = [
  (
    'Auflegen ist erlaubt',
    'Wer dich am Telefon drängt, ist fast nie der, für den er sich ausgibt. '
        'Leg auf und ruf selbst an, unter der Nummer, die du schon kennst.',
  ),
  (
    'Kein Geld an Fremde',
    'Polizei, Gericht und Bank schicken niemanden, der Bargeld, Schmuck oder '
        'Karten abholt, auch nicht zur Sicherheit.',
  ),
  (
    'Codes bleiben bei dir',
    'PIN, TAN und Bestätigungscodes gibst du nie weiter. Wer danach fragt, '
        'will an dein Konto.',
  ),
  (
    'Niemand muss auf dein Gerät',
    'Installiere kein Programm für die Fernwartung, weil jemand es dir am '
        'Telefon sagt. Hilfe geht auch, indem man dir den Weg erklärt.',
  ),
  (
    'Neue Nummer, alter Trick',
    '„Hallo Mama, das ist meine neue Nummer“: Ruf die alte an, bevor du '
        'antwortest.',
  ),
  (
    'Beim ersten Mal draußen',
    'Trefft euch zuerst an einem öffentlichen Ort, und sag jemandem, wo du '
        'bist. Lass niemanden in die Wohnung, den du nicht kennst.',
  ),
];

/// Geprüft am 24.12.2026 auf familienportal.de.
const safetyNumbers = [
  ('Polizei', '110', 'Im Notfall und bei Betrugsversuchen, rund um die Uhr'),
  ('Opfer-Telefon des Weißen Rings', '116 006', 'Kostenlos, 7 bis 22 Uhr'),
  (
    'Silbernetz',
    '0800 470 80 90',
    'Zum Reden, ab 60 Jahren, kostenlos, 8 bis 22 Uhr',
  ),
];
