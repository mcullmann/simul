import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'edit_page.dart';
import 'game.dart';

class PlayArea extends RoundArea {
  const PlayArea();

  static final _slot = StoreSlot<RoundStore>(
    (host) => RoundStore(host, fits: gameFits),
  );

  @override
  StoreSlot<RoundStore> get slot => _slot;

  @override
  BoardWords get boards => const BoardWords(
    one: 'Tafel',
    many: 'Tafeln',
    newOne: 'Tafel eröffnen',
    icon: Icons.extension_outlined,
    headline: 'Mitspieler finden',
    intro:
        'Für den Spieleabend, den Sport nach der Arbeit oder online. Tritt '
        'einer Tafel für deine Stadt oder dein Spiel bei oder eröffne eine.',
    searchLabel: 'Stadt oder Spiel',
    nameHint: 'Brettspiele in Hameln',
    options: [sealedBoard, closedBoard],
  );

  @override
  String get one => 'Runde';
  @override
  String get offerLabel => 'Runde anbieten';
  @override
  String get askLabel => 'Mitspielen';
  @override
  String get askHint => 'Wie lange du schon spielst und wann du kannst';
  @override
  String get wishes => 'Andere suchen';
  @override
  String get wishLabel => 'Gesuch aufgeben';
  @override
  String get empty => 'Hier stehen die nächsten Runden';
  @override
  String get emptyWishes =>
      'Hier steht, wer was spielen möchte. Mit einem Gesuch kann man dich '
      'einladen.';
  @override
  IconData get icon => Icons.extension_outlined;

  @override
  Map<String, (String, IconData)> get topics => const {
    'board': ('Brett und Karten', Icons.casino_outlined),
    'role': ('Rollenspiel', Icons.auto_stories_outlined),
    'sport': ('Sport', Icons.sports_tennis_outlined),
    'computer': ('Computerspiel', Icons.sports_esports_outlined),
    'music': ('Musik machen', Icons.music_note_outlined),
  };

  @override
  List<(String, Map<String, String>)> get filters => [
    ('Können', {for (final level in Level.values) level.name: level.label}),
  ];

  @override
  bool passes(Round round, String filter) {
    final levels = Game.of(round).levels;
    return levels.isEmpty || levels.any((l) => l.name == filter);
  }

  @override
  List<String?> facts(Round round) {
    final game = Game.of(round);
    return [
      if (game.name.isNotEmpty && game.name != round.title) game.name,
      if (game.online) 'online',
      if (game.levels.isNotEmpty) game.levelText,
      if (game.platform.isNotEmpty) game.platform,
    ];
  }

  @override
  List<(String, String?)> details(Round round) {
    final game = Game.of(round);
    return [
      ('Spiel', game.name),
      ('Können', game.levelText),
      if (game.online) ('Ort', 'Online'),
      ('Gerät', game.platform),
      if (game.online) ('Sprechen', game.voice ? 'Mit Anruf' : 'Nur Text'),
    ];
  }

  @override
  String wishTitle(Wish wish) {
    final games = gamesOf(wish);
    return games.isEmpty ? super.wishTitle(wish) : games.join(', ');
  }

  @override
  List<String?> wishFacts(Wish wish) => [
    if (gamesOf(wish).isNotEmpty) super.wishTitle(wish),
    levelOf(wish)?.label,
  ];

  @override
  Widget editRound(RoundStore store, {Entry<Round>? entry, Round? template}) =>
      EditGameRound(area: this, store: store, entry: entry, template: template);

  @override
  Widget editWish(RoundStore store, {Entry<Wish>? entry}) => EditWishPage(
    area: this,
    store: store,
    entry: entry,
    textHint: 'Spiele seit Jahren Doppelkopf und lerne gern Neues',
    extra: (more, topics, changed) => [
      const Heading('Was spielst du?', hint: 'Ohne Angabe passt alles.'),
      GamesField(
        games: more.texts('games', max: 10),
        suggestions: [for (final topic in topics) ...?knownGames[topic]],
        onChanged: (games) {
          more['games'] = games;
          changed();
        },
      ),
      const Heading('Wie geübt bist du?'),
      Choices(
        values: Level.values,
        selected: (level) => more['level'] == level.name,
        label: (level) => level.label,
        keyOf: (level) => Key('level-${level.name}'),
        onTap: (level) {
          more['level'] = more['level'] == level.name ? null : level.name;
          changed();
        },
      ),
    ],
  );
}
