import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../program.dart';

/// So lange haben die anderen noch, wenn jemand fertig ist.
const wordRaceLast = Duration(seconds: 10);

/// So lange darf eine Antwort nach dem Ende noch unterwegs sein.
const wordRaceGrace = Duration(seconds: 12);

/// Ohne Q, X und Y: Dazu fällt niemandem ein Fluss ein.
const wordRaceLetters = 'ABCDEFGHIJKLMNOPRSTUVWZ';

const _maxAnswer = 60;
const _maxColumns = 8;

/// Eine Runde.
class WordRound {
  WordRound(this.letter, this.start, this.players);

  final String letter;
  final DateTime start;

  /// Wer beim Beginn dabei war.
  final Set<String> players;
  final answers = <String, List<String>>{};
  DateTime? _firstDone;

  /// Wer welche Antwort anzweifelt, je (Matrix-ID, Spalte).
  final doubts = <(String, int), Set<String>>{};

  bool get allDone => answers.length == players.length;

  /// Wann das Schreiben endet.
  DateTime end(Duration time) {
    final latest = start.add(time);
    final first = _firstDone?.add(wordRaceLast);
    return first != null && first.isBefore(latest) ? first : latest;
  }

  bool isOver(Duration time, DateTime now) =>
      allDone || now.isAfter(end(time).add(wordRaceGrace));

  /// Mehr als die Hälfte der anderen zweifelt.
  bool isStruck(String user, int column) =>
      (doubts[(user, column)]?.length ?? 0) * 2 > players.length - 1;

  /// Punkte je Spalte: 20 als Einziger, 10 mit eigener, 5 mit gleicher Antwort.
  List<int> points(String user, int columns) => [
    for (var c = 0; c < columns; c++) _points(user, c),
  ];

  String? _valid(String user, int column) {
    final text = plainWord(answers[user]?.elementAtOrNull(column) ?? '');
    return text.startsWith(letter.toLowerCase()) && !isStruck(user, column)
        ? text
        : null;
  }

  int _points(String user, int column) {
    final own = _valid(user, column);
    if (own == null) return 0;
    final others = [
      for (final other in players)
        if (other != user) ?_valid(other, column),
    ];
    return others.isEmpty
        ? 20
        : others.contains(own)
        ? 5
        : 10;
  }
}

/// Zum Vergleichen: klein, ohne Umlaute und Satzzeichen.
String plainWord(String text) => text
    .toLowerCase()
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Der Stand eines Spiels.
class WordRace {
  WordRace._(this.columns, this.rounds, this.time, String starter)
    : players = {starter};

  /// `null`: Die Angaben taugen nichts.
  static WordRace? read(
    String starter,
    Json data,
    Iterable<ProgramMove> moves,
  ) {
    final columns = switch (data['columns']) {
      final List<Object?> list => [for (final c in list) ?textIn(c, 30)],
      _ => const <String>[],
    };
    final rounds = intIn(data['rounds'], 1, 20);
    final seconds = intIn(data['seconds'], 20, 600);
    if (columns.isEmpty ||
        columns.length > _maxColumns ||
        rounds == null ||
        seconds == null) {
      return null;
    }
    final game = WordRace._(
      columns,
      rounds,
      Duration(seconds: seconds),
      starter,
    );
    for (final move in moves) {
      game._apply(move);
    }
    return game;
  }

  final List<String> columns;
  final int rounds;
  final Duration time;
  final Set<String> players;
  final played = <WordRound>[];

  bool isRunning(DateTime now) =>
      played.isNotEmpty && !played.last.isOver(time, now);

  bool isOver(DateTime now) => played.length == rounds && !isRunning(now);

  /// Buchstaben, die noch nicht dran waren.
  List<String> get lettersLeft => [
    for (final letter in wordRaceLetters.split(''))
      if (played.every((r) => r.letter != letter)) letter,
  ];

  int total(String user) =>
      [for (final round in played) ...round.points(user, columns.length)]
          .fold(0, (a, b) => a + b);

  void _apply(ProgramMove move) {
    final (by, data) = (move.by, move.data);
    if (data['join'] == true) players.add(by);
    if (data['letter'] case final String letter) {
      if (data['round'] == played.length &&
          played.length < rounds &&
          players.length > 1 &&
          players.contains(by) &&
          !isRunning(move.at) &&
          lettersLeft.contains(letter)) {
        played.add(WordRound(letter, move.at, {...players}));
      }
    }
    if (data['answers'] case final List<Object?> answers) {
      final round = played.lastOrNull;
      if (round == null ||
          data['round'] != played.length - 1 ||
          !round.players.contains(by) ||
          round.answers.containsKey(by) ||
          round.isOver(time, move.at)) {
        return;
      }
      round._firstDone ??= move.at;
      round.answers[by] = [
        for (var c = 0; c < columns.length; c++)
          textIn(answers.elementAtOrNull(c), _maxAnswer) ?? '',
      ];
    }
    if (data['doubt'] case final String user) {
      final round = played.elementAtOrNull(
        intIn(data['round'], 0, played.length - 1) ?? played.length,
      );
      final column = intIn(data['column'], 0, columns.length - 1);
      if (round == null ||
          column == null ||
          user == by ||
          !round.players.contains(by) ||
          !round.isOver(time, move.at)) {
        return;
      }
      final doubts = round.doubts.putIfAbsent((user, column), () => {});
      data['on'] == true ? doubts.add(by) : doubts.remove(by);
    }
  }
}

class WordRaceProgram extends ChatProgram {
  const WordRaceProgram();

  @override
  String get id => 'stadt-land-fluss';
  @override
  String get name => 'Stadt, Land, Fluss';
  @override
  String get tagline => 'Ein Buchstabe, eigene Spalten, alle gleichzeitig.';
  @override
  IconData get icon => Icons.edit_note_outlined;

  @override
  Future<NewCard?> setUp(BuildContext context) =>
      openSheet<NewCard>(context, const _SetUp());

  @override
  Widget buildCard(BuildContext context, ProgramTable table) => _Ticking(
    builder: (context) {
      final game = WordRace.read(table.starter, table.data, table.moves);
      final muted = TextStyle(color: context.skin.textMuted);
      if (game == null) return Text('Die Karte ist unlesbar', style: muted);
      final now = table.now();
      final running = game.isRunning(now);
      final over = game.isOver(now);
      final in_ = game.players.contains(table.me);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            running
                ? 'Runde ${game.played.length} von ${game.rounds} läuft, '
                      'Buchstabe ${game.played.last.letter}'
                : over
                ? _result(game, table)
                : game.played.isEmpty
                ? '${game.rounds} Runden mit je ${_time(game.time)}'
                : '${game.played.length} von ${game.rounds} Runden gespielt',
            style: TextStyle(color: context.skin.text),
          ),
          const SizedBox(height: 4),
          Text(game.columns.join(' · '), style: muted),
          const SizedBox(height: 4),
          EmojiText(
            'Dabei: ${game.players.map(table.nameOf).join(', ')}',
            style: muted,
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('race-open'),
            onPressed: () async {
              if (!in_ && !over && !await table.play(context, {'join': true})) {
                return;
              }
              if (context.mounted) table.open(context);
            },
            child: Text(
              over
                  ? 'Ergebnis ansehen'
                  : in_
                  ? 'Zum Spiel'
                  : 'Mitspielen',
            ),
          ),
        ],
      );
    },
  );

  static String _result(WordRace game, ProgramTable table) {
    final best = game.players.map(game.total).reduce(max);
    final winners = [
      for (final user in game.players)
        if (game.total(user) == best) table.nameOf(user),
    ];
    return winners.length == 1
        ? '${winners.single} hat mit $best Punkten gewonnen'
        : 'Gleichstand mit $best Punkten: ${winners.join(', ')}';
  }

  @override
  Widget buildPage(BuildContext context, ProgramTable table) =>
      _Ticking(builder: (context) => _Page(table: table));
}

String _time(Duration time) => time.inSeconds % 60 == 0
    ? time.inMinutes == 1
          ? '1 Minute'
          : '${time.inMinutes} Minuten'
    : '${time.inSeconds} Sekunden';

/// Baut einmal je Sekunde neu.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  late final _timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

const _suggested = [
  'Stadt',
  'Land',
  'Fluss',
  'Name',
  'Tier',
  'Pflanze',
  'Beruf',
  'Essen und Trinken',
  'Film oder Serie',
  'Band oder Sänger',
  'Sport',
  'Im Haushalt',
];

class _SetUp extends StatefulWidget {
  const _SetUp();

  @override
  State<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends State<_SetUp> {
  final _own = TextEditingController();
  final _choices = [..._suggested];
  final _columns = {'Stadt', 'Land', 'Fluss', 'Name', 'Tier', 'Beruf'};
  int _rounds = 5;
  int _seconds = 90;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _addOwn() {
    final text = textIn(_own.text, 30);
    if (text == null || _columns.length >= _maxColumns) return;
    _own.clear();
    setState(() {
      if (!_choices.contains(text)) _choices.add(text);
      _columns.add(text);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Heading('Spalten', hint: 'Zwei bis acht'),
      Choices<String>(
        values: _choices,
        selected: _columns.contains,
        label: (c) => c,
        keyOf: (c) => Key('race-column-$c'),
        onTap: (c) => setState(() {
          if (!_columns.remove(c) && _columns.length < _maxColumns) {
            _columns.add(c);
          }
        }),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('race-own'),
        controller: _own,
        maxLength: 30,
        onSubmitted: (_) => _addOwn(),
        decoration: InputDecoration(
          labelText: 'Eigene Spalte',
          counterText: '',
          suffixIcon: IconButton(
            tooltip: 'Hinzufügen',
            icon: const Icon(Icons.add),
            onPressed: _addOwn,
          ),
        ),
      ),
      const Heading('Runden'),
      Choices<int>(
        values: const [3, 5, 8, 12],
        selected: (n) => n == _rounds,
        label: (n) => '$n',
        keyOf: (n) => Key('race-rounds-$n'),
        onTap: (n) => setState(() => _rounds = n),
      ),
      const Heading('Zeit je Runde'),
      Choices<int>(
        values: const [60, 90, 120, 180],
        selected: (n) => n == _seconds,
        label: (n) => _time(Duration(seconds: n)),
        onTap: (n) => setState(() => _seconds = n),
      ),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          key: const Key('race-create'),
          onPressed: _columns.length < 2
              ? null
              : () => Navigator.pop(
                  context,
                  NewCard(
                    title: 'Stadt, Land, Fluss',
                    data: {
                      // In der Reihenfolge der Auswahl, nicht der Klicks.
                      'columns': _choices.where(_columns.contains).toList(),
                      'rounds': _rounds,
                      'seconds': _seconds,
                    },
                  ),
                ),
          child: const Text('In den Chat stellen'),
        ),
      ),
    ],
  );
}

class _Page extends StatefulWidget {
  const _Page({required this.table});

  final ProgramTable table;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final _fields = <TextEditingController>[];

  /// Die Runde, zu der die Felder gehören.
  int? _round;
  int? _sent;

  ProgramTable get table => widget.table;

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  /// Legt die Felder der Runde an, mit dem, was schon getippt war.
  void _prepare(int round, int columns) {
    if (_round == round) return;
    _round = round;
    final typed = table.notes['typed-$round'];
    for (final field in _fields) {
      field.dispose();
    }
    _fields
      ..clear()
      ..addAll([
        for (var c = 0; c < columns; c++)
          TextEditingController(
            text: typed is List<String> ? typed.elementAtOrNull(c) : null,
          ),
      ]);
  }

  List<String> get _typed => [for (final field in _fields) field.text.trim()];

  Future<void> _answer(int round) async {
    if (_sent == round) return;
    setState(() => _sent = round);
    final done = await table.play(context, {'round': round, 'answers': _typed});
    if (!done && mounted) setState(() => _sent = null);
  }

  Future<void> _start(WordRace game) {
    final letters = game.lettersLeft;
    final letter = letters[Random().nextInt(letters.length)];
    final round = game.played.length;
    return table.play(
      context,
      {'round': round, 'letter': letter},
      notify: game.players,
      note: 'Stadt, Land, Fluss: Runde ${round + 1} beginnt',
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = WordRace.read(table.starter, table.data, table.moves);
    if (game == null) return const SizedBox.shrink();
    final now = table.now();
    final index = game.played.length - 1;
    final round = game.played.lastOrNull;
    if (round != null && game.isRunning(now)) {
      final writes =
          round.players.contains(table.me) &&
          !round.answers.containsKey(table.me) &&
          _sent != index;
      if (writes) {
        _prepare(index, game.columns.length);
        if (!now.isBefore(round.end(game.time))) {
          // Die Zeit ist um: Es gilt, was da steht.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _answer(index);
          });
        }
        return _writing(game, round, index, now);
      }
      return _waiting(game, round, now);
    }
    return _between(game, now);
  }

  Widget _head(WordRound round, String text) => Row(
    children: [
      Text(
        round.letter,
        key: const Key('race-letter'),
        style: TextStyle(
          color: context.skin.accent,
          fontSize: 44,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Text(text, style: TextStyle(color: context.skin.textMuted)),
      ),
    ],
  );

  Widget _writing(WordRace game, WordRound round, int index, DateTime now) {
    final left = round.end(game.time).difference(now).inSeconds + 1;
    final first = round.answers.keys.firstOrNull;
    return Column(
      children: [
        Expanded(
          child: PageList(
            children: [
              _head(
                round,
                'Runde ${index + 1} von ${game.rounds}, noch '
                '${left.clamp(0, 999)} Sekunden'
                '${first == null ? '' : '\n${table.nameOf(first)} ist fertig'}',
              ),
              const SizedBox(height: 12),
              for (final (c, column) in game.columns.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    key: Key('race-field-$c'),
                    controller: _fields[c],
                    autofocus: c == 0,
                    maxLength: _maxAnswer,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: c == game.columns.length - 1
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onChanged: (_) => table.notes['typed-$index'] = _typed,
                    decoration: InputDecoration(
                      labelText: column,
                      counterText: '',
                    ),
                  ),
                ),
            ],
          ),
        ),
        BottomActions(
          note:
              'Danach haben die anderen noch ${wordRaceLast.inSeconds} '
              'Sekunden.',
          primary: FilledButton(
            key: const Key('race-done'),
            onPressed: () => _answer(index),
            child: const Text('Fertig'),
          ),
        ),
      ],
    );
  }

  Widget _waiting(WordRace game, WordRound round, DateTime now) => PageList(
    children: [
      _head(
        round,
        round.players.contains(table.me)
            ? 'Deine Antworten sind abgegeben'
            : 'Diese Runde läuft schon. Bei der nächsten bist du dabei.',
      ),
      const SizedBox(height: 16),
      for (final user in round.players)
        Panel(
          child: Row(
            children: [
              Expanded(child: EmojiText(table.nameOf(user))),
              Text(
                round.answers.containsKey(user) ? 'Fertig' : 'Schreibt noch',
                style: TextStyle(color: context.skin.textMuted),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _between(WordRace game, DateTime now) {
    final skin = context.skin;
    final over = game.isOver(now);
    final joined = game.players.contains(table.me);
    final ranking = game.players.toList()
      ..sort((a, b) => game.total(b).compareTo(game.total(a)));
    return Column(
      children: [
        Expanded(
          child: PageList(
            children: [
              Panel(
                title: game.played.isEmpty
                    ? 'Dabei'
                    : over
                    ? 'Endstand'
                    : 'Stand nach ${game.played.length} von ${game.rounds}',
                hint: game.players.length > 1
                    ? null
                    : 'Es fehlt noch jemand zum Mitspielen.',
                child: Column(
                  children: [
                    for (final user in ranking)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(child: EmojiText(table.nameOf(user))),
                            if (game.played.isNotEmpty)
                              Text(
                                '${game.total(user)}',
                                key: Key('race-total-$user'),
                                style: TextStyle(
                                  color: skin.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (game.played.isEmpty)
                Panel(
                  title: 'So geht es',
                  child: Text(
                    'Zu einem Buchstaben sucht ihr je Spalte ein Wort: '
                    '${game.columns.join(', ')}. '
                    'Ihr habt ${_time(game.time)}. Eine eigene Antwort zählt '
                    '10 Punkte, eine doppelte 5, die einzige in ihrer Spalte '
                    '20.',
                    style: TextStyle(color: skin.text, height: 1.4),
                  ),
                ),
              for (final (i, round) in game.played.indexed.toList().reversed)
                _roundPanel(game, i, round),
            ],
          ),
        ),
        if (!over)
          BottomActions(
            note: joined ? null : 'Du bist noch nicht dabei.',
            primary: joined
                ? FilledButton(
                    key: const Key('race-start'),
                    onPressed: game.players.length > 1 && table.complete
                        ? () => _start(game)
                        : null,
                    child: Text(
                      game.played.isEmpty
                          ? 'Erste Runde beginnen'
                          : 'Nächste Runde beginnen',
                    ),
                  )
                : FilledButton(
                    onPressed: () => table.play(context, {'join': true}),
                    child: const Text('Mitspielen'),
                  ),
          ),
      ],
    );
  }

  Widget _roundPanel(WordRace game, int index, WordRound round) {
    final skin = context.skin;
    final judges = round.players.contains(table.me);
    return Panel(
      title: 'Runde ${index + 1}, Buchstabe ${round.letter}',
      hint: judges && index == game.played.length - 1
          ? 'Tippe auf eine Antwort, die du nicht gelten lässt. Zweifeln mehr '
                'als die Hälfte der anderen, zählt sie nicht.'
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (c, column) in game.columns.indexed) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Text(
                column,
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ),
            for (final user in round.players)
              _answerLine(game, index, round, user, c),
          ],
        ],
      ),
    );
  }

  Widget _answerLine(
    WordRace game,
    int index,
    WordRound round,
    String user,
    int column,
  ) {
    final skin = context.skin;
    final text = round.answers[user]?[column] ?? '';
    final points = round.points(user, game.columns.length)[column];
    final doubts = round.doubts[(user, column)] ?? const <String>{};
    final mine = doubts.contains(table.me);
    final may =
        text.isNotEmpty && user != table.me && round.players.contains(table.me);
    return InkWell(
      key: Key('race-answer-$index-$user-$column'),
      onTap: !may
          ? null
          : () => table.play(context, {
              'round': index,
              'doubt': user,
              'column': column,
              'on': !mine,
            }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 96,
              child: EmojiText(
                table.nameOf(user),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ),
            Expanded(
              child: EmojiText(
                text.isEmpty ? 'Keine Antwort' : text,
                style: TextStyle(
                  color: points == 0 ? skin.textMuted : skin.text,
                  decoration: round.isStruck(user, column)
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ),
            if (doubts.isNotEmpty)
              Tooltip(
                message:
                    'Angezweifelt von ${doubts.map(table.nameOf).join(', ')}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    mine ? Icons.help : Icons.help_outline,
                    size: 18,
                    color: skin.danger,
                  ),
                ),
              ),
            SizedBox(
              width: 28,
              child: Text(
                '$points',
                textAlign: TextAlign.end,
                style: TextStyle(color: skin.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
