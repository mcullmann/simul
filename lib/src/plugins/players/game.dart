import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';

/// Wie geübt jemand ist. Eine Selbsteinschätzung, keine Wertung.
enum Level {
  fresh('Neu dabei'),
  casual('Gelegentlich'),
  solid('Geübt'),
  strong('Ehrgeizig');

  const Level(this.label);

  final String label;
}

/// Geräte zum Eingrenzen. In der Runde steht freier Text.
enum Device {
  pc('PC', ['pc', 'windows', 'linux', 'mac', 'steam']),
  playstation('PlayStation', ['playstation', 'ps4', 'ps5']),
  xbox('Xbox', ['xbox']),
  nintendo('Nintendo', ['nintendo', 'switch', 'wii']),
  phone('Telefon', ['telefon', 'handy', 'android', 'iphone', 'ipad', 'ios']),
  browser('Browser', ['browser', 'web', 'arena', 'tabletopia', 'lichess']);

  const Device(this.label, this._words);

  final String label;
  final List<String> _words;

  bool isIn(String platform) {
    final parts = platform.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
    return parts.any(_words.contains);
  }
}

/// Wie lange eine Rollenspielrunde zusammenbleibt.
enum Length {
  single('Ein Abend'),
  few('Einige Abende'),
  campaign('Lange Kampagne');

  const Length(this.label);

  final String label;
}

/// Was in einer Runde gespielt wird.
class Game {
  const Game({
    this.name = '',
    this.levels = const {},
    this.online = false,
    this.platform = '',
    this.voice = false,
    this.teaches = false,
    this.adults = false,
    this.language = '',
    this.cost = '',
    this.gear = '',
    this.limits = '',
    this.length,
    this.needsLead = false,
    this.private,
  });

  static const maxLine = 80;
  static const maxName = 60;

  final String name;

  /// Für wen es passt. Leer: für alle.
  final Set<Level> levels;
  final bool online;

  /// Etwa „PC“ oder „Switch“.
  final String platform;
  final bool voice;

  /// Die Regeln werden erklärt, bei Sport die Technik.
  final bool teaches;

  /// Erst ab 18. Eine Bitte, geprüft wird das nicht.
  final bool adults;
  final String language;

  /// Etwa „6 € Hallenmiete je Person“.
  final String cost;

  /// Was man braucht oder leihen kann.
  final String gear;

  /// Rollenspiel: Themen, die nicht vorkommen sollen.
  final String limits;
  final Length? length;
  final bool needsLead;

  /// Ob es bei jemandem zu Hause ist. Ohne Angabe bleibt es offen, denn
  /// „Öffentlich“ darf nur dastehen, wenn es jemand gesagt hat.
  final bool? private;

  static Game of(Round round) => Game(
    name: round.more.text('game', maxName),
    levels: round.more.picks('levels', Level.values),
    online: round.more.flag('online'),
    platform: round.more.text('platform', 40),
    voice: round.more.flag('voice'),
    teaches: round.more.flag('teaches'),
    adults: round.more.flag('adults'),
    language: round.more.text('language', 40),
    cost: round.more.text('cost', maxLine),
    gear: round.more.text('gear', maxLine),
    limits: round.more.text('limits', 200),
    length: round.more.pick('length', Length.values),
    needsLead: round.more.flag('needsLead'),
    private: switch (round.more['private']) {
      final bool private => private,
      _ => null,
    },
  );

  Map<String, dynamic> toData() => {
    'game': name,
    if (levels.isNotEmpty) 'levels': [for (final l in levels) l.name],
    if (online) 'online': true,
    if (platform.isNotEmpty) 'platform': platform,
    if (voice) 'voice': true,
    if (teaches) 'teaches': true,
    if (adults) 'adults': true,
    if (language.isNotEmpty) 'language': language,
    if (cost.isNotEmpty) 'cost': cost,
    if (gear.isNotEmpty) 'gear': gear,
    if (limits.isNotEmpty) 'limits': limits,
    'length': ?length?.name,
    if (needsLead) 'needsLead': true,
    'private': ?private,
  };

  String get levelText => levels.isEmpty || levels.length == Level.values.length
      ? 'Alle willkommen'
      : [
          for (final level in Level.values)
            if (levels.contains(level)) level.label,
        ].join(', ');
}

/// Was jemand spielt, aus einem Gesuch.
List<String> gamesOf(Wish wish) => wish.more.texts('games', max: 10);
Level? levelOf(Wish wish) => wish.more.pick('level', Level.values);

/// Können je Spiel, wo es vom allgemeinen abweicht.
Map<String, Level> levelsOf(Wish wish) {
  final levels = wish.more.child('levels');
  return {
    for (final game in gamesOf(wish)) game: ?levels.pick(game, Level.values),
  };
}

/// Wie geübt jemand in [game] ist.
Level? levelIn(Wish wish, String game) =>
    levelsOf(wish).entries
        .where((e) => plainName(e.key) == plainName(game))
        .firstOrNull
        ?.value ??
    levelOf(wish);

/// Zum Vergleichen: ohne Groß und Klein, Leerzeichen und Satzzeichen, Umlaute
/// ausgeschrieben, gängige Zweitnamen zusammengeführt.
String plainName(String name) {
  var plain = name.toLowerCase();
  for (final (from, to) in const [
    // Umlaute kommen auch zerlegt vor, als Buchstabe mit Punkten.
    ('a\u0308', 'ae'),
    ('o\u0308', 'oe'),
    ('u\u0308', 'ue'),
    ('ä', 'ae'),
    ('ö', 'oe'),
    ('ü', 'ue'),
    ('ß', 'ss'),
  ]) {
    plain = plain.replaceAll(from, to);
  }
  plain = plain.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');
  if (plain.isEmpty) return name.trim();
  return _sameAs[plain] ?? plain;
}

const _sameAs = {
  'dd': 'dungeonsdragons',
  'dnd': 'dungeonsdragons',
  'dungeonsanddragons': 'dungeonsdragons',
  'dungeonsunddragons': 'dungeonsdragons',
  'dsa': 'dasschwarzeauge',
  'callofcthulhu': 'cthulhu',
  'siedler': 'catan',
  'siedlervoncatan': 'catan',
  'diesiedlervoncatan': 'catan',
  'settlersofcatan': 'catan',
  'wingspan': 'fluegelschlag',
  'chess': 'schach',
  'doko': 'doppelkopf',
  'tm': 'terraformingmars',
  'baduk': 'go',
  'weiqi': 'go',
  'pingpong': 'tischtennis',
  'boulder': 'bouldern',
  'joggen': 'laufen',
  'jogging': 'laufen',
  'fahrradfahren': 'radfahren',
};

/// Ob eine Runde zu einem Gesuch passt: Art, Spiel und Können. Wer keine Spiele
/// nennt, ist für jedes der Art offen.
bool gameFits(Round round, Wish wish) {
  if (!wish.topics.contains(round.topic)) return false;
  final game = Game.of(round);
  final games = gamesOf(wish).map(plainName).toSet();
  if (games.isNotEmpty && !games.contains(plainName(game.name))) return false;
  final level = levelIn(wish, game.name);
  return level == null || game.levels.isEmpty || game.levels.contains(level);
}

String teachText(String topic) => switch (topic) {
  'sport' => 'Technik wird gezeigt',
  'music' => 'Anfänger bekommen Hilfe',
  _ => 'Regeln werden erklärt',
};

/// Vorschläge beim Ausfüllen. Eintragen lässt sich alles.
const knownGames = {
  'board': [
    'Catan',
    'Carcassonne',
    'Doppelkopf',
    'Flügelschlag',
    'Schach',
    'Skat',
    'Terraforming Mars',
    'Go',
  ],
  'role': ['Das Schwarze Auge', 'Dungeons & Dragons', 'Cthulhu'],
  'sport': [
    'Badminton',
    'Beachvolleyball',
    'Bouldern',
    'Fußball',
    'Laufen',
    'Radfahren',
    'Tennis',
    'Tischtennis',
  ],
  'computer': ['Factorio', 'Minecraft', 'Rocket League', 'Stardew Valley'],
};
