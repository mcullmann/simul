import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'collection.dart';
import 'game.dart';

/// Ein Spiel im eigenen Regal, mit dem, was man beim Aussuchen wissen will.
class OwnGame {
  const OwnGame(this.name, {this.min, this.max, this.minutes});

  static const maxPlayers = 30;

  final String name;
  final int? min;
  final int? max;

  /// Ungefähre Dauer.
  final int? minutes;

  /// Ob es zu [players] Personen passt. Ohne Angabe passt es.
  bool suits(int players) =>
      players >= (min ?? 1) && players <= (max ?? maxPlayers);

  /// „2 bis 5 Personen“.
  String? get sizeText => switch ((min, max)) {
    (null, null) => null,
    (final a?, final b?) when a == b => '$a Personen',
    (final a?, final b?) => '$a bis $b Personen',
    (final a?, null) => 'ab $a Personen',
    (null, final b?) => 'bis $b Personen',
  };

  List<String?> get facts => [
    sizeText,
    if (minutes != null) 'etwa $minutes Min.',
  ];

  static OwnGame? of(Map<dynamic, dynamic> data) {
    final name = data.text('name', Game.maxName);
    if (name.isEmpty) return null;
    final min = data.whole('min', min: 1, max: maxPlayers);
    final max = data.whole('max', min: 1, max: maxPlayers);
    final swapped = min != null && max != null && min > max;
    return OwnGame(
      name,
      min: swapped ? max : min,
      max: swapped ? min : max,
      minutes: data.whole('minutes', min: 1, max: 1440),
    );
  }

  Map<String, dynamic> toData() => {
    'name': name,
    'min': ?min,
    'max': ?max,
    'minutes': ?minutes,
  };
}

/// Bekannte Personenzahlen, damit man sie nicht eintippen muss.
const _known = {
  'catan': OwnGame('Catan', min: 3, max: 4, minutes: 75),
  'carcassonne': OwnGame('Carcassonne', min: 2, max: 5, minutes: 45),
  'doppelkopf': OwnGame('Doppelkopf', min: 4, max: 4),
  'fluegelschlag': OwnGame('Flügelschlag', min: 1, max: 5, minutes: 70),
  'go': OwnGame('Go', min: 2, max: 2),
  'schach': OwnGame('Schach', min: 2, max: 2),
  'skat': OwnGame('Skat', min: 3, max: 3),
  'terraformingmars': OwnGame(
    'Terraforming Mars',
    min: 1,
    max: 5,
    minutes: 120,
  ),
};

/// Das eigene Regal. Es liegt nur auf diesem Gerät, bis man in einer Gruppe
/// sagt, was man mitbringt.
class Shelf {
  const Shelf._();

  static const _key = 'players.shelf';
  static const maxGames = 1000;

  /// Zählt mit jeder Änderung hoch, damit offene Seiten neu laden.
  static final changes = ValueNotifier(0);

  static Future<List<OwnGame>> load(PluginHost host) async =>
      switch (await host.read(_key)) {
        final List<dynamic> all => sorted(
          all.whereType<Map<dynamic, dynamic>>().map(OwnGame.of).nonNulls,
        ),
        _ => [],
      };

  static Future<void> save(PluginHost host, List<OwnGame> games) async {
    await host.write(
      _key,
      games.isEmpty ? null : [for (final game in games) game.toData()],
    );
    changes.value++;
  }

  /// Jedes Spiel einmal, nach dem Alphabet.
  static List<OwnGame> sorted(Iterable<OwnGame> games) => [
    ...{for (final game in games.take(maxGames)) plainName(game.name): game}
        .values,
  ]..sort((a, b) => plainName(a.name).compareTo(plainName(b.name)));
}

/// Das Regal mitnehmen oder leeren, für die Einstellungen des Bereichs.
class ShelfData extends StatefulWidget {
  const ShelfData({super.key, required this.host});

  final PluginHost host;

  @override
  State<ShelfData> createState() => _ShelfDataState();
}

class _ShelfDataState extends State<ShelfData> with _LoadsShelf {
  @override
  PluginHost get _host => widget.host;

  Future<void> _copy(List<OwnGame> games) async {
    final lines = [
      for (final game in games) [game.name, ...game.facts.nonNulls].join(', '),
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) showNote(context, 'Kopiert');
  }

  Future<void> _clear() async {
    final sure = await confirm(
      context,
      title: 'Regal leeren?',
      text:
          'Alle Spiele verschwinden von diesem Gerät. Was du in Gruppen schon '
          'mitbringst, bleibt dort. Das lässt sich nicht zurücknehmen.',
      action: 'Leeren',
    );
    if (!sure || !mounted) return;
    await attempt(context, () => Shelf.save(_host, const []), done: 'Geleert');
  }

  @override
  Widget build(BuildContext context) {
    final games = _games ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Dein Regal'),
        Text(switch (games.length) {
          0 => 'Im Regal steht nichts.',
          1 => '1 Spiel, nur auf diesem Gerät.',
          final n => '$n Spiele, nur auf diesem Gerät.',
        }, style: TextStyle(color: context.skin.textMuted)),
        if (games.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('shelf-copy'),
                onPressed: () => _copy(games),
                child: const Text('Als Text kopieren'),
              ),
              TextButton(
                key: const Key('shelf-clear'),
                onPressed: _clear,
                child: const Text('Regal leeren'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Hält das Regal aktuell, auch wenn eine andere Seite es ändert.
mixin _LoadsShelf<T extends StatefulWidget> on State<T> {
  List<OwnGame>? _games;

  PluginHost get _host;

  @override
  void initState() {
    super.initState();
    Shelf.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Shelf.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final games = await Shelf.load(_host);
    if (mounted) setState(() => _games = games);
  }
}

/// Seite „Spiele“: das eigene Regal.
class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> with _LoadsShelf {
  int _players = 0;

  @override
  PluginHost get _host => widget.host;

  Future<void> _edit([OwnGame? old]) async {
    final result = await openSheet<(OwnGame?,)>(context, _GameSheet(old: old));
    if (result == null || !mounted) return;
    final games = Shelf.sorted([
      for (final game in _games!)
        if (game != old) game,
      ?result.$1,
    ]);
    if (await attempt(context, () => Shelf.save(widget.host, games)) &&
        mounted) {
      setState(() => _games = games);
    }
  }

  /// Nimmt eine Sammlung aus einer Datei dazu. Was schon da ist, bleibt, wie es
  /// ist.
  Future<void> _import() => attempt(context, () async {
    final file = await widget.host.pickFile(const ['csv']);
    if (file == null) return;
    final found = readCollection(file.bytes);
    final known = {for (final game in _games!) plainName(game.name)};
    final fresh = [
      for (final game in found)
        if (!known.contains(plainName(game.name))) game,
    ];
    final games = Shelf.sorted([..._games!, ...fresh]);
    await Shelf.save(widget.host, games);
    if (!mounted) return;
    setState(() => _games = games);
    showNote(
      context,
      fresh.isEmpty
          ? 'Nichts Neues in der Datei'
          : fresh.length == 1
          ? '1 Spiel übernommen'
          : '${fresh.length} Spiele übernommen',
    );
  });

  @override
  Widget build(BuildContext context) {
    final games = _games;
    if (games == null) return const SizedBox.shrink();
    final shown = [
      for (final game in games)
        if (_players == 0 || game.suits(_players)) game,
    ];
    return WithAction(
      actionKey: const Key('shelf-new'),
      label: 'Spiel eintragen',
      icon: Icons.add,
      onPressed: _edit,
      child: PageList(
        children: [
          Text(
            'Dein Regal sieht niemand, es liegt nur auf diesem Gerät. In der '
            'Gruppe einer Runde wählst du daraus, was du mitbringst.',
            style: TextStyle(color: context.skin.textMuted),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message:
                  'Die CSV-Datei gibt BoardGameGeek unter „Collection“ aus',
              child: TextButton.icon(
                key: const Key('shelf-import'),
                onPressed: _import,
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('Sammlung aus BoardGameGeek einlesen'),
              ),
            ),
          ),
          if (games.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: EmptyHint(
                icon: Icons.shelves,
                text: 'Hier stehen deine Spiele',
              ),
            )
          else ...[
            const Heading('Wie viele seid ihr?'),
            Choices(
              values: const [2, 3, 4, 5, 6, 7, 8],
              selected: (n) => n == _players,
              label: (n) => '$n',
              keyOf: (n) => Key('shelf-players-$n'),
              onTap: (n) => setState(() => _players = n == _players ? 0 : n),
            ),
            const SizedBox(height: 16),
            for (final game in shown)
              Panel(
                key: Key('shelf-${game.name}'),
                onTap: () => _edit(game),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            game.name,
                            style: TextStyle(
                              color: context.skin.text,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Facts(game.facts),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: context.skin.textMuted,
                    ),
                  ],
                ),
              ),
            ListEnd(
              text: shown.isEmpty
                  ? 'Für $_players Personen steht nichts im Regal.'
                  : 'Das ist alles.',
            ),
          ],
        ],
      ),
    );
  }
}

class _GameSheet extends StatefulWidget {
  const _GameSheet({this.old});

  final OwnGame? old;

  @override
  State<_GameSheet> createState() => _GameSheetState();
}

class _GameSheetState extends State<_GameSheet> {
  late final _name = TextEditingController(text: widget.old?.name);
  late final _min = TextEditingController(text: _show(widget.old?.min));
  late final _max = TextEditingController(text: _show(widget.old?.max));
  late final _minutes = TextEditingController(text: _show(widget.old?.minutes));

  static String _show(int? value) => value == null ? '' : '$value';

  @override
  void dispose() {
    for (final field in [_name, _min, _max, _minutes]) {
      field.dispose();
    }
    super.dispose();
  }

  void _named(String name) {
    final known = _known[plainName(name)];
    setState(() {
      if (known == null ||
          _min.text.isNotEmpty ||
          _max.text.isNotEmpty ||
          _minutes.text.isNotEmpty) {
        return;
      }
      _min.text = _show(known.min);
      _max.text = _show(known.max);
      _minutes.text = _show(known.minutes);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(widget.old == null ? 'Spiel eintragen' : 'Spiel ändern'),
      FormText(
        key: const Key('shelf-name'),
        controller: _name,
        label: 'Spiel',
        maxLength: Game.maxName,
        onChanged: _named,
      ),
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: FormText(
              key: const Key('shelf-min'),
              controller: _min,
              label: 'Personen ab',
              number: true,
              maxLength: 2,
            ),
          ),
          Expanded(
            child: FormText(
              key: const Key('shelf-max'),
              controller: _max,
              label: 'bis',
              number: true,
              maxLength: 2,
            ),
          ),
          Expanded(
            child: FormText(
              controller: _minutes,
              label: 'Dauer',
              suffix: 'Min.',
              number: true,
              maxLength: 4,
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('shelf-save'),
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (
                OwnGame.of({
                  'name': _name.text,
                  'min': int.tryParse(_min.text),
                  'max': int.tryParse(_max.text),
                  'minutes': int.tryParse(_minutes.text),
                }),
              )),
        child: const Text('Speichern'),
      ),
      if (widget.old != null)
        TextButton(
          key: const Key('shelf-remove'),
          onPressed: () => Navigator.pop(context, (null,)),
          child: const Text('Aus dem Regal nehmen'),
        ),
    ],
  );
}
