import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'game.dart';

/// Mehrere Spiele: eigene Eingaben und Vorschläge zum Antippen.
class GamesField extends StatefulWidget {
  const GamesField({
    super.key,
    required this.games,
    required this.suggestions,
    required this.onChanged,
  });

  final List<String> games;
  final List<String> suggestions;
  final ValueChanged<List<String>> onChanged;

  @override
  State<GamesField> createState() => _GamesFieldState();
}

class _GamesFieldState extends State<GamesField> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final name = _text.text.trim();
    if (name.isEmpty || widget.games.length >= 10) return;
    widget.onChanged({...widget.games, name}.toList());
    _text.clear();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const Key('games-text'),
        controller: _text,
        maxLength: Game.maxName,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          labelText: 'Spiel oder Sportart',
          counterText: '',
          suffixIcon: IconButton(
            key: const Key('games-add'),
            tooltip: 'Hinzufügen',
            onPressed: _add,
            icon: const Icon(Icons.add),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Choices(
        values: {...widget.games, ...widget.suggestions},
        selected: widget.games.contains,
        label: (game) => game,
        keyOf: (game) => Key('game-$game'),
        onTap: (game) => widget.onChanged(
          widget.games.contains(game)
              ? [
                  for (final other in widget.games)
                    if (other != game) other,
                ]
              : [...widget.games, game].take(10).toList(),
        ),
      ),
    ],
  );
}

class EditGameRound extends StatefulWidget {
  const EditGameRound({
    super.key,
    required this.area,
    required this.store,
    this.entry,
    this.template,
  });

  final PlayArea area;
  final RoundStore store;
  final Entry<Round>? entry;
  final Round? template;

  @override
  State<EditGameRound> createState() => _EditGameRoundState();
}

class _EditGameRoundState extends State<EditGameRound> {
  late final Round? _from = widget.entry?.value ?? widget.template;
  late final _form = RoundForm(
    from: _from,
    now: widget.store.now,
    seats: 3,
    spot: widget.entry == null ? '' : widget.store.spotOf(widget.entry!.key),
    board: widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id,
  );
  late final Game _old = _from == null ? const Game() : Game.of(_from);
  late final _game = TextEditingController(text: _old.name);
  late final _platform = TextEditingController(text: _old.platform);
  late final _levels = {..._old.levels};
  late bool _online = _old.online;
  late bool _voice = _old.voice;

  @override
  void initState() {
    super.initState();
    if (widget.entry == null) _form.taken = 0;
    if (_form.topic.isEmpty) _form.topic = widget.area.topics.keys.first;
  }

  @override
  void dispose() {
    _form.dispose();
    _game.dispose();
    _platform.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<bool> _save(BuildContext context) async {
    final now = widget.store.now;
    if (_online) _form.place = null;
    final title = _form.title.text.trim();
    final round = _form.build(
      now,
      title: title.isEmpty ? _game.text.trim() : title,
      more: Game(
        name: _game.text.trim(),
        levels: _levels,
        online: _online,
        platform: _platform.text.trim(),
        voice: _online && _voice,
      ).toData(),
    );
    if (!await checkPersonal(context, '${round.title}\n${round.text}') ||
        !context.mounted) {
      return false;
    }
    final text = widget.area.asText(round, now);
    final spot = _form.spot.text.trim();
    return attempt(
      context,
      () => widget.entry == null
          ? widget.store.offer(_form.board!, round, text: text, spot: spot)
          : widget.store.change(widget.entry!, round, text: text, spot: spot),
    );
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    final games = knownGames[_form.topic] ?? const <String>[];
    return FormPage(
      title: widget.entry == null ? 'Runde anbieten' : 'Runde bearbeiten',
      action: widget.entry == null ? 'Anbieten' : 'Speichern',
      missing: _game.text.trim().isEmpty
          ? 'Nenne das Spiel.'
          : _form.missing(
              widget.store.now,
              needsPlace: !_online,
              needsTitle: false,
            ),
      onSave: _save,
      children: [
        if (widget.entry == null)
          BoardPicker(
            boards: widget.store.boards,
            value: _form.board,
            label: 'Tafel',
            onChanged: (id) => setState(() => _form.board = id),
          ),
        const Heading('Art'),
        Choices(
          values: area.topics.keys,
          selected: (topic) => topic == _form.topic,
          label: area.topicName,
          keyOf: (topic) => Key('round-$topic'),
          onTap: (topic) => setState(() => _form.topic = topic),
        ),
        FormText(
          key: const Key('round-game'),
          controller: _game,
          label: _form.topic == 'sport' ? 'Sportart' : 'Spiel',
          maxLength: Game.maxName,
          onChanged: (_) => _changed(),
        ),
        if (games.isNotEmpty) ...[
          const SizedBox(height: 10),
          Choices(
            values: games,
            selected: (game) => game == _game.text.trim(),
            label: (game) => game,
            keyOf: (game) => Key('game-$game'),
            onTap: (game) => setState(() => _game.text = game),
          ),
        ],
        FormText(
          key: const Key('round-title'),
          controller: _form.title,
          label: 'Überschrift (freiwillig)',
          hint: 'Gemütlicher Abend, Regeln erkläre ich',
          maxLength: Round.maxTitle,
        ),
        RoundTime(form: _form, now: widget.store.now, onChanged: _changed),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const Key('play-online'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Online'),
          value: _online,
          onChanged: (value) => setState(() => _online = value),
        ),
        if (_online) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Wir sprechen dabei'),
            subtitle: const Text('Anrufen könnt ihr im Gespräch der Runde'),
            value: _voice,
            onChanged: (value) => setState(() => _voice = value),
          ),
          FormText(
            controller: _platform,
            label: 'Gerät oder Seite (freiwillig)',
            hint: 'PC, Switch, Board Game Arena',
            maxLength: 40,
          ),
          FormText(
            controller: _form.spot,
            label: 'Zugang (freiwillig)',
            hint: 'Name des Raums oder Servers',
            helper: 'Sehen erst die Zugesagten.',
            maxLength: Meet.maxSpot,
          ),
        ] else
          RoundPlace(
            host: widget.store.host,
            form: _form,
            onChanged: _changed,
            spotHint: 'Halle 2, Eingang Süd',
          ),
        const Heading('Für wen', hint: 'Ohne Auswahl sind alle willkommen.'),
        Choices(
          values: Level.values,
          selected: _levels.contains,
          label: (level) => level.label,
          keyOf: (level) => Key('level-${level.name}'),
          onTap: (level) => setState(() {
            if (!_levels.remove(level)) _levels.add(level);
          }),
        ),
        NumberField(
          label: 'Freie Plätze',
          value: _form.seats,
          onChanged: (seats) => setState(() => _form.seats = seats),
        ),
        FormText(
          key: const Key('round-text'),
          controller: _form.text,
          label: 'Beschreibung (freiwillig)',
          hint: 'Ablauf, was mitzubringen ist',
          lines: 6,
          maxLength: Round.maxText,
        ),
      ],
    );
  }
}
