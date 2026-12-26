import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'edit_page.dart';
import 'game.dart';

class PlayArea extends RoundArea {
  const PlayArea();

  static final _slot = StoreSlot<RoundStore>(
    (host) => RoundStore(host, fits: gameFits, groupName: (_) => 'Spielrunde'),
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
    ('Wo', const {'here': 'Vor Ort', 'online': 'Online'}),
    ('Können', {for (final level in Level.values) level.name: level.label}),
    ('Gerät', {for (final device in Device.values) device.name: device.label}),
  ];

  @override
  bool passes(Round round, String filter) {
    final game = Game.of(round);
    if (filter == 'here' || filter == 'online') {
      return game.online == (filter == 'online');
    }
    if (Device.values.asNameMap()[filter] case final device?) {
      return device.isIn(game.platform);
    }
    final levels = game.levels;
    return levels.isEmpty || levels.any((l) => l.name == filter);
  }

  /// Findet ein Spiel auch unter seinen anderen Schreibweisen.
  @override
  bool matchesText(Round round, String text) {
    final wanted = plainName(text);
    return super.matchesText(round, text) ||
        wanted.isNotEmpty && plainName(Game.of(round).name).contains(wanted);
  }

  @override
  List<String> openTexts(Map<dynamic, dynamic> more) =>
      more.texts('games', max: 10);

  @override
  String spotLabelFor(Round round) =>
      Game.of(round).online ? 'Zugang' : spotLabel;

  @override
  List<String?> facts(Round round) {
    final game = Game.of(round);
    // In der Liste ist wenig Platz: zuerst, was vor einer Anfrage zählt.
    return [
      if (game.adults) 'nur Erwachsene',
      if (game.online) 'online' else if (game.private ?? false) 'zu Hause',
      if (game.name.isNotEmpty && game.name != round.title) game.name,
      if (game.needsLead) 'Spielleitung gesucht',
      if (game.levels.isNotEmpty) game.levelText,
      if (game.platform.isNotEmpty) game.platform,
    ];
  }

  @override
  String asText(Round round, DateTime now) {
    final game = Game.of(round);
    return [
      super.asText(round, now),
      if (game.teaches) teachText(round.topic),
      if (game.cost.isNotEmpty) 'Kosten: ${game.cost}',
    ].join('\n');
  }

  @override
  List<(String, String?)> details(Round round) {
    final game = Game.of(round);
    return [
      ('Spiel', game.name),
      ('Können', game.levelText),
      if (game.online) ('Ort', 'Online'),
      if (!game.online)
        (
          'Art des Ortes',
          switch (game.private) {
            true => 'Bei jemandem zu Hause',
            false => 'Öffentlich',
            null => 'Nicht angegeben',
          },
        ),
      ('Gerät', game.platform),
      if (game.online) ('Sprechen', game.voice ? 'Mit Anruf' : 'Nur Text'),
      ('Dauer der Runde', game.length?.label),
      if (game.needsLead) ('Spielleitung', 'Wird gesucht'),
      if (game.teaches) ('Für Neue', teachText(round.topic)),
      ('Sprache', game.language),
      if (game.adults) ('Alter', 'Nur Erwachsene'),
      ('Kosten', game.cost),
      ('Ausrüstung', game.gear),
      ('Kommt nicht vor', game.limits),
    ];
  }

  @override
  List<Widget> advice(BuildContext context, RoundStore store, Round round) {
    final game = Game.of(round);
    return [
      if (game.private == null && !game.online)
        const Notice(
          key: Key('advice-unknown'),
          icon: Icons.shield_outlined,
          strong: true,
          text:
              'Hier steht nicht, ob ihr euch öffentlich oder in einer Wohnung '
              'trefft. Frag vorher nach.',
        ),
      if ((game.private ?? false) && !game.online)
        const Notice(
          key: Key('advice-private'),
          icon: Icons.shield_outlined,
          strong: true,
          text:
              'Diese Runde ist in einer Wohnung. Kennst du dort niemanden, '
              'schlag ein erstes Treffen an einem öffentlichen Ort vor und sag '
              'jemandem, wo du bist.',
        ),
      if (game.adults)
        const Notice(
          key: Key('advice-adults'),
          text:
              'Diese Runde ist nur für Erwachsene. Bist du jünger, frag bitte '
              'nicht an.',
        )
      else
        const Notice(
          key: Key('advice-minors'),
          text:
              'Das Alter prüft hier niemand. Bist du unter 18, sprich vorher '
              'mit deinen Eltern und nenne dein Alter nicht in der Anfrage.',
        ),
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
    for (final MapEntry(:key, :value) in levelsOf(wish).entries)
      '$key: ${value.label}',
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
          // Was nicht mehr dasteht, soll auch nicht mitgesendet werden.
          more['levels'] = {
            for (final MapEntry(:key, :value) in more.child('levels').entries)
              if (games.contains(key)) key: value,
          };
          changed();
        },
      ),
      const Heading(
        'Wie geübt bist du?',
        hint: 'Gilt für alles, was du unten nicht anders angibst.',
      ),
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
      for (final game in more.texts('games', max: 10))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Picker<Level>(
            key: Key('skill-$game'),
            label: game,
            values: Level.values,
            value: more.child('levels').pick(game, Level.values),
            show: (level) => level.label,
            none: 'Wie oben',
            onChanged: (level) {
              more['levels'] = {
                for (final MapEntry(:key, :value)
                    in more.child('levels').entries)
                  if (key is String && key != game) key: value,
                game: ?level?.name,
              };
              changed();
            },
          ),
        ),
    ],
  );
}
