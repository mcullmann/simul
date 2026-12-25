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

/// Was in einer Runde gespielt wird.
class Game {
  const Game({
    this.name = '',
    this.levels = const {},
    this.online = false,
    this.platform = '',
    this.voice = false,
  });

  static const maxName = 60;

  final String name;

  /// Für wen es passt. Leer: für alle.
  final Set<Level> levels;
  final bool online;

  /// Etwa „PC“ oder „Switch“.
  final String platform;
  final bool voice;

  static Game of(Round round) => Game(
    name: round.more.text('game', maxName),
    levels: round.more.picks('levels', Level.values),
    online: round.more.flag('online'),
    platform: round.more.text('platform', 40),
    voice: round.more.flag('voice'),
  );

  Map<String, dynamic> toData() => {
    'game': name,
    if (levels.isNotEmpty) 'levels': [for (final l in levels) l.name],
    if (online) 'online': true,
    if (platform.isNotEmpty) 'platform': platform,
    if (voice) 'voice': true,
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

String _plain(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]'), '');

/// Ob eine Runde zu einem Gesuch passt: Art, Spiel und Können. Wer keine Spiele
/// nennt, ist für jedes der Art offen.
bool gameFits(Round round, Wish wish) {
  if (!wish.topics.contains(round.topic)) return false;
  final game = Game.of(round);
  final games = gamesOf(wish).map(_plain).toSet();
  if (games.isNotEmpty && !games.contains(_plain(game.name))) return false;
  final level = levelOf(wish);
  return level == null || game.levels.isEmpty || game.levels.contains(level);
}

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
