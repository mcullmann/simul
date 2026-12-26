import 'package:material_ui/material_ui.dart';

import '../program.dart';

/// Der Stand einer Partie. Wer den ersten Stein setzt, spielt gegen den, der die
/// Karte gestellt hat.
class FourGame {
  FourGame._(this.starter);

  factory FourGame.read(String starter, Iterable<ProgramMove> moves) {
    final game = FourGame._(starter);
    for (final move in moves) {
      game._apply(move);
    }
    return game;
  }

  static const columns = 7;
  static const rows = 6;

  final String starter;

  /// Wer den ersten Stein gesetzt hat.
  String? opponent;

  /// Gesetzte Steine je Spalte von unten nach oben. `true`: vom Gegner.
  final board = List.generate(columns, (_) => <bool>[]);
  int stones = 0;
  (int, int)? last;
  String? winner;

  /// Die Reihe, die gewonnen hat, als (Spalte, Zeile).
  List<(int, int)> line = const [];
  bool givenUp = false;

  bool get full => stones == columns * rows;
  bool get over => winner != null || full;

  /// Wer dran ist. `null`: vorbei, oder wer mag, fängt an.
  String? get turn => over || opponent == null
      ? null
      : stones.isEven
      ? opponent
      : starter;

  bool plays(String user) => user == starter || user == opponent;

  bool mayPlay(String user) =>
      !over && (opponent == null ? user != starter : turn == user);

  void _apply(ProgramMove move) {
    if (over) return;
    if (move.data['giveUp'] == true) {
      if (opponent == null || !plays(move.by)) return;
      winner = move.by == starter ? opponent : starter;
      givenUp = true;
      return;
    }
    final column = intIn(move.data['column'], 0, columns - 1);
    // Die Nummer verhindert, dass zwei gleichzeitige Züge beide gelten.
    if (column == null ||
        move.data['stone'] != stones ||
        !mayPlay(move.by) ||
        board[column].length == rows) {
      return;
    }
    opponent ??= move.by;
    board[column].add(move.by == opponent);
    stones++;
    final place = last = (column, board[column].length - 1);
    line = _lineThrough(place);
    if (line.isNotEmpty) winner = move.by;
  }

  bool? at(int column, int row) =>
      column < 0 || column >= columns || row < 0 || row >= board[column].length
      ? null
      : board[column][row];

  List<(int, int)> _lineThrough((int, int) place) {
    final (column, row) = place;
    final own = at(column, row);
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      final found = [place];
      for (final sign in const [1, -1]) {
        for (
          var n = 1;
          at(column + sign * n * dx, row + sign * n * dy) == own;
          n++
        ) {
          found.add((column + sign * n * dx, row + sign * n * dy));
        }
      }
      if (found.length >= 4) return found;
    }
    return const [];
  }
}

class ConnectFour extends ChatProgram {
  const ConnectFour();

  @override
  String get id => 'vier-gewinnt';
  @override
  String get name => 'Vier gewinnt';
  @override
  String get tagline => 'Zu zweit, Zug um Zug, auch über Tage.';
  @override
  IconData get icon => Icons.grid_on_outlined;

  static const _card = NewCard(title: 'Vier gewinnt');

  @override
  Future<NewCard?> setUp(BuildContext context) async => _card;

  @override
  Widget buildCard(BuildContext context, ProgramTable table) {
    final game = FourGame.read(table.starter, table.moves);
    final me = table.me;
    final mayPlay = table.complete && game.mayPlay(me);
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EmojiText(
          _status(game, table),
          key: const Key('four-status'),
          style: TextStyle(color: skin.text),
        ),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: _Board(
              game: game,
              onColumn: !mayPlay
                  ? null
                  : (column) => _play(context, table, game, column),
            ),
          ),
        ),
        if (game.opponent case final opponent?) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Player(name: table.nameOf(opponent), opponent: true),
              _Player(name: table.nameOf(game.starter), opponent: false),
            ],
          ),
        ],
        if (game.plays(me) && game.opponent != null)
          Align(
            alignment: Alignment.centerRight,
            child: game.over
                ? TextButton(
                    key: const Key('four-again'),
                    onPressed: () => table.startAnother(context, _card),
                    child: const Text('Neue Partie'),
                  )
                : TextButton(
                    key: const Key('four-give-up'),
                    onPressed: () => _giveUp(context, table),
                    child: const Text('Aufgeben'),
                  ),
          ),
      ],
    );
  }

  String _status(FourGame game, ProgramTable table) {
    final me = table.me;
    final winner = game.winner;
    if (winner != null) {
      final how = game.givenUp ? ' durch Aufgabe' : '';
      return winner == me
          ? 'Du hast$how gewonnen'
          : '${table.nameOf(winner)} hat$how gewonnen';
    }
    if (game.full) return 'Unentschieden';
    final turn = game.turn;
    if (turn != null) {
      return turn == me ? 'Du bist dran' : '${table.nameOf(turn)} ist dran';
    }
    return me == game.starter
        ? 'Dein Gegenüber setzt den ersten Stein'
        : 'Setz den ersten Stein gegen ${table.nameOf(game.starter)}';
  }

  Future<void> _play(
    BuildContext context,
    ProgramTable table,
    FourGame game,
    int column,
  ) {
    final other = table.me == game.starter ? game.opponent! : game.starter;
    return table.play(
      context,
      {'column': column, 'stone': game.stones},
      notify: [other],
      note: 'Vier gewinnt: Du bist dran',
    );
  }

  Future<void> _giveUp(BuildContext context, ProgramTable table) async {
    final sure = await confirm(
      context,
      title: 'Partie aufgeben?',
      text: 'Die Partie endet damit.',
      action: 'Aufgeben',
    );
    if (sure && context.mounted) await table.play(context, {'giveUp': true});
  }
}

const _opponentColor = Color(0xFFB8433A);
const _starterColor = Color(0xFFD9A93A);

/// Ein Stein. Die Steine des einen haben einen Ring, damit sie sich nicht nur in
/// der Farbe unterscheiden.
class _Stone extends StatelessWidget {
  const _Stone({required this.opponent, this.marked = false});

  final bool opponent;
  final bool marked;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest.shortestSide;
      return DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: opponent ? _opponentColor : _starterColor,
          border: marked
              ? Border.all(color: context.skin.text, width: size * .09)
              : null,
        ),
        child: opponent
            ? null
            : Center(
                child: Container(
                  width: size * .5,
                  height: size * .5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.black.withValues(alpha: .35),
                      width: size * .06,
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

class _Player extends StatelessWidget {
  const _Player({required this.name, required this.opponent});

  final String name;
  final bool opponent;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(dimension: 16, child: _Stone(opponent: opponent)),
      const SizedBox(width: 6),
      Flexible(
        child: EmojiText(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.skin.textMuted, fontSize: 13),
        ),
      ),
    ],
  );
}

class _Board extends StatelessWidget {
  const _Board({required this.game, required this.onColumn});

  final FourGame game;
  final ValueChanged<int>? onColumn;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        borderRadius: BorderRadius.circular(skin.controlRadius),
      ),
      child: Row(
        children: [
          for (var column = 0; column < FourGame.columns; column++)
            Expanded(child: _column(context, column)),
        ],
      ),
    );
  }

  Widget _column(BuildContext context, int column) {
    final skin = context.skin;
    final onColumn = this.onColumn;
    final open = onColumn != null && game.board[column].length < FourGame.rows;
    return Semantics(
      button: open,
      label: 'Spalte ${column + 1}, ${game.board[column].length} Steine',
      child: InkWell(
        key: Key('four-column-$column'),
        borderRadius: BorderRadius.circular(skin.controlRadius),
        onTap: open ? () => onColumn(column) : null,
        child: Column(
          children: [
            for (var row = FourGame.rows - 1; row >= 0; row--)
              AspectRatio(
                aspectRatio: 1,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: switch (game.at(column, row)) {
                    final opponent? => _Stone(
                      opponent: opponent,
                      marked: game.line.isEmpty
                          ? game.last == (column, row)
                          : game.line.contains((column, row)),
                    ),
                    null => DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: skin.background,
                      ),
                    ),
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
