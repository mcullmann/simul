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
  late bool _teaches = _old.teaches;
  late bool _adults = _old.adults;
  late bool? _private = _old.private;
  late bool _needsLead = _old.needsLead;
  late Length? _length = _old.length;
  late final _language = TextEditingController(text: _old.language);
  late final _cost = TextEditingController(text: _old.cost);
  late final _gear = TextEditingController(text: _old.gear);
  late final _limits = TextEditingController(text: _old.limits);

  @override
  void initState() {
    super.initState();
    if (widget.entry == null) _form.taken = 0;
    if (_form.topic.isEmpty) _form.topic = widget.area.topics.keys.first;
  }

  @override
  void dispose() {
    _form.dispose();
    for (final field in [_game, _platform, _language, _cost, _gear, _limits]) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {});

  bool get _isRole => _form.topic == 'role';
  bool get _hasGear => !_online && _form.topic != 'computer';

  /// Ein Beginn in Kürze, auf fünf Minuten gerundet.
  void _soon(Duration wait) {
    final start = widget.store.now.add(wait);
    final minutes = start.hour * 60 + (start.minute / 5).ceil() * 5;
    final passes = minutes >= 24 * 60;
    setState(() {
      _form
        ..regular = false
        ..day = passes ? addDays(dayOf(start), 1) : dayOf(start)
        ..minutes = passes ? minutes - 24 * 60 : minutes;
    });
  }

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
        teaches: _teaches,
        adults: _adults,
        private: _online ? null : _private,
        language: _language.text.trim(),
        cost: _cost.text.trim(),
        gear: _hasGear ? _gear.text.trim() : '',
        limits: _isRole ? _limits.text.trim() : '',
        length: _isRole ? _length : null,
        needsLead: _isRole && _needsLead,
      ).toData(),
    );
    final open = [
      round.title,
      round.text,
      for (final field in [_game, _language, _cost, _gear, _limits, _platform])
        field.text,
    ].join('\n');
    if (!await checkPersonal(context, open) || !context.mounted) {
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
                ) ??
                (_online || _private != null
                    ? null
                    : 'Sag, ob es ein öffentlicher Ort ist.'),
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
        RoundTime(
          form: _form,
          now: widget.store.now,
          canMonthly: true,
          canEnd: false,
          onChanged: _changed,
        ),
        if (!_form.regular && widget.entry == null) ...[
          const SizedBox(height: 10),
          Choices(
            values: const [15, 30, 60, 120],
            selected: (_) => false,
            label: (minutes) => switch (minutes) {
              60 => 'In einer Stunde',
              120 => 'In zwei Stunden',
              _ => 'In $minutes Minuten',
            },
            keyOf: (minutes) => Key('soon-$minutes'),
            onTap: (minutes) => _soon(Duration(minutes: minutes)),
          ),
        ],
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
            key: const Key('play-platform'),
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
        if (!_online) ...[
          const Heading(
            'Was für ein Ort ist das?',
            hint: 'Steht dabei, damit alle es vorher wissen.',
          ),
          Choices(
            values: const [false, true],
            selected: (private) => private == _private,
            label: (private) =>
                private ? 'Bei jemandem zu Hause' : 'Öffentlicher Ort',
            keyOf: (private) => Key(private ? 'play-private' : 'play-public'),
            onTap: (private) => setState(() => _private = private),
          ),
        ],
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
        SwitchListTile(
          key: const Key('play-adults'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Nur Erwachsene'),
          subtitle: const Text('Eine Bitte, das Alter prüft Simul nicht.'),
          value: _adults,
          onChanged: (value) => setState(() => _adults = value),
        ),
        NumberField(
          label: 'Freie Plätze',
          value: _form.seats,
          onChanged: (seats) => setState(() => _form.seats = seats),
        ),
        MoreFields(
          open: _from != null,
          summary:
              'Überschrift, Ende, Mindestzahl, Kosten, Sprache und '
              'Beschreibung.',
          children: [
            FormText(
              key: const Key('round-title'),
              controller: _form.title,
              label: 'Überschrift (freiwillig)',
              hint: 'Gemütlicher Abend, Regeln erkläre ich',
              maxLength: Round.maxTitle,
            ),
            EndField(form: _form, onChanged: _changed),
            LeastField(form: _form, onChanged: _changed),
            SwitchListTile(
              key: const Key('play-teaches'),
              contentPadding: EdgeInsets.zero,
              title: Text(teachText(_form.topic)),
              value: _teaches,
              onChanged: (value) => setState(() => _teaches = value),
            ),

            if (_isRole) ...[
              SwitchListTile(
                key: const Key('play-lead'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Spielleitung gesucht'),
                value: _needsLead,
                onChanged: (value) => setState(() => _needsLead = value),
              ),
              const Heading('Wie lange bleibt ihr zusammen?'),
              Choices(
                values: Length.values,
                selected: (length) => length == _length,
                label: (length) => length.label,
                keyOf: (length) => Key('length-${length.name}'),
                onTap: (length) =>
                    setState(() => _length = length == _length ? null : length),
              ),
              FormText(
                key: const Key('play-limits'),
                controller: _limits,
                label: 'Was nicht vorkommt (freiwillig)',
                hint: 'Spinnen, Horror',
                helper: 'Lesen alle auf der Tafel. Persönliche Gründe gehören nicht hierher.',
                lines: 2,
                maxLength: 200,
              ),
            ],
            FormText(
              key: const Key('play-cost'),
              controller: _cost,
              label: 'Kosten (freiwillig)',
              hint: '6 € Hallenmiete je Person',
              maxLength: Game.maxLine,
            ),
            if (_hasGear)
              FormText(
                key: const Key('play-gear'),
                controller: _gear,
                label: 'Ausrüstung (freiwillig)',
                hint: 'Einen Schläger kann ich leihen',
                maxLength: Game.maxLine,
              ),
            FormText(
              key: const Key('play-language'),
              controller: _language,
              label: 'Sprache (freiwillig)',
              hint: 'Deutsch, Englisch geht auch',
              maxLength: 40,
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
        ),
      ],
    );
  }
}
