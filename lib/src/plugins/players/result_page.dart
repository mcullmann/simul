import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'game.dart';
import 'table.dart';
import 'table_page.dart';

/// Festhalten, wie ein Spiel ausging.
class EditResultPage extends StatefulWidget {
  const EditResultPage({
    super.key,
    required this.host,
    required this.chatId,
    required this.party,
    required this.games,
    this.isSport = false,
  });

  final PluginHost host;
  final String chatId;
  final Party party;
  final List<String> games;
  final bool isSport;

  @override
  State<EditResultPage> createState() => _EditResultPageState();
}

class _EditResultPageState extends State<EditResultPage> {
  final _game = TextEditingController();
  final _note = TextEditingController();
  late final _players = widget.party.ids;
  final _winners = <String>{};
  final _points = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final field in [_game, _note, ..._points.values]) {
      field.dispose();
    }
    super.dispose();
  }

  /// Leer: keine Angabe. `null`: keine Zahl.
  bool _isNumber(String text) => switch (int.tryParse(text)) {
    final n? => n.abs() <= Result.maxPoints,
    null => text.isEmpty,
  };

  String _pointsOf(String id) => _points[id]?.text.trim() ?? '';

  Future<bool> _save(BuildContext context) => attempt(
    context,
    () => widget.host.post(
      widget.chatId,
      Result(
        game: _game.text.trim(),
        players: [..._players],
        winners: _winners.intersection(_players),
        points: {for (final id in _players) id: ?int.tryParse(_pointsOf(id))},
        note: _note.text.trim(),
      ).toDraft(widget.party.plain),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final playing = [
      for (final player in widget.party.players)
        if (_players.contains(player.id)) player,
    ];
    return FormPage(
      title: 'Ergebnis eintragen',
      action: 'Speichern',
      missing: _game.text.trim().isEmpty
          ? widget.isSport
                ? 'Nenne die Sportart.'
                : 'Nenne das Spiel.'
          : _players.isEmpty
          ? 'Wähle, wer dabei war.'
          : _players.every((id) => _isNumber(_pointsOf(id)))
          ? null
          : 'Punkte sind ganze Zahlen.',
      onSave: _save,
      children: [
        FormText(
          key: const Key('result-game'),
          controller: _game,
          label: widget.isSport ? 'Sportart' : 'Spiel',
          maxLength: Game.maxName,
          onChanged: (_) => setState(() {}),
        ),
        if (widget.games.isNotEmpty) ...[
          const SizedBox(height: 10),
          Choices(
            values: widget.games,
            selected: (game) => game == _game.text.trim(),
            label: (game) => game,
            keyOf: (game) => Key('result-game-$game'),
            onTap: (game) => setState(() => _game.text = game),
          ),
        ],
        const Heading('Wer war dabei?'),
        Choices(
          values: widget.party.players,
          selected: (player) => _players.contains(player.id),
          label: (player) => widget.party.name(player.id),
          keyOf: (player) => Key('result-player-${player.id}'),
          onTap: (player) => setState(() {
            if (!_players.remove(player.id)) _players.add(player.id);
          }),
        ),
        const Heading(
          'Wer hat gewonnen?',
          hint: 'Ohne Auswahl: ohne Sieger. Alle: gemeinsam geschafft.',
        ),
        Choices(
          values: playing,
          selected: (player) => _winners.contains(player.id),
          label: (player) => widget.party.name(player.id),
          keyOf: (player) => Key('result-winner-${player.id}'),
          onTap: (player) => setState(() {
            if (!_winners.remove(player.id)) _winners.add(player.id);
          }),
        ),
        const Heading('Punkte (freiwillig)'),
        for (final player in playing)
          FormText(
            key: Key('result-points-${player.id}'),
            controller: _points[player.id] ??= TextEditingController(),
            label: widget.party.name(player.id),
            number: true,
            maxLength: 8,
            onChanged: (_) => setState(() {}),
          ),
        FormText(
          key: const Key('result-note'),
          controller: _note,
          label: 'Notiz (freiwillig)',
          hint: 'Mit Erweiterung, zwei Sätze',
          lines: 3,
          maxLength: 200,
        ),
      ],
    );
  }
}
