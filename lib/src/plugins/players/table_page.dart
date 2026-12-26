import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'game.dart';
import 'lichess.dart';
import 'result_page.dart';
import 'shelf.dart';
import 'table.dart';

/// Wer in einer Gruppe ist und wie er heißt.
class Party {
  Party(this.members);

  final List<PluginMember> members;

  /// Alle, die mitlesen können, auch Eingeladene.
  Set<String> get readers => {for (final m in members) m.user.id};

  /// Wer wirklich dabei ist.
  late final List<PluginUser> players = [
    for (final m in members)
      if (!m.invited) m.user,
  ];
  Set<String> get ids => {for (final player in players) player.id};

  /// Fremde Karten können jede Kennung nennen. Einen Namen bekommt nur, wer
  /// wirklich in der Gruppe ist.
  String name(String id) =>
      switch (members.where((m) => m.user.id == id).firstOrNull) {
        null => 'Nicht mehr dabei',
        final member when member.isOwn => 'Du',
        final member => shortName(member.user),
      };

  /// Nach „von“.
  String by(String id) => switch (name(id)) {
    'Du' when members.any((m) => m.isOwn && m.user.id == id) => 'dir',
    final name => name,
  };

  /// Für den Text einer Karte, den andere lesen: ohne „Du“.
  String plain(String id) =>
      switch (members.where((m) => m.user.id == id).firstOrNull) {
        null => 'Nicht mehr dabei',
        final member => shortName(member.user),
      };
}

/// Karten und Mitglieder einer Gruppe zusammen.
class PartyBuilder extends StatefulWidget {
  const PartyBuilder({
    super.key,
    required this.host,
    required this.chatId,
    required this.builder,
  });

  final PluginHost host;
  final String chatId;
  final Widget Function(
    BuildContext context,
    Party party,
    List<PluginCard> cards,
  )
  builder;

  @override
  State<PartyBuilder> createState() => _PartyBuilderState();
}

class _PartyBuilderState extends State<PartyBuilder> {
  late Stream<List<PluginMember>> _members = widget.host.members(widget.chatId);

  @override
  void didUpdateWidget(PartyBuilder old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId || old.host != widget.host) {
      _members = widget.host.members(widget.chatId);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _members,
    builder: (context, members) => switch (members.data) {
      null || [] => const SizedBox.shrink(),
      final members => ChatCards(
        host: widget.host,
        chatId: widget.chatId,
        builder: (context, cards) =>
            widget.builder(context, Party(members), cards),
      ),
    },
  );
}

/// Speichert die eigene Auswahl. Solange alle die bisherige Karte lesen können,
/// wird sie bearbeitet, sonst neu gesendet und die alte entfernt.
Future<void> savePick(
  PluginHost host,
  String chatId,
  Party party,
  List<PluginCard> cards,
  Pick pick,
) async {
  final own = [
    for (final card in cards)
      if (card.isOwn && card.kind == pickKind) card,
  ];
  final draft = pick.toDraft(party.readers);
  if (own.lastOrNull case final last?
      when !last.pending && _reaches(last, party)) {
    await host.edit(chatId, last.id, draft);
    return;
  }
  await host.post(chatId, draft);
  for (final card in own) {
    if (!card.pending) await host.remove(chatId, card.id);
  }
}

bool _reaches(PluginCard card, Party party) => card.data
    .texts('readers', max: 200, length: 255)
    .toSet()
    .containsAll(party.readers);

/// Sendet die eigene Auswahl neu, wenn jemand dazugekommen ist, der sie noch
/// nicht lesen kann. Selbst zeigt es nichts.
class PickKeeper extends StatefulWidget {
  const PickKeeper({super.key, required this.host, required this.chatId});

  final PluginHost host;
  final String chatId;

  @override
  State<PickKeeper> createState() => _PickKeeperState();
}

class _PickKeeperState extends State<PickKeeper> {
  bool _busy = false;

  Future<void> _renew(Party party, List<PluginCard> cards) async {
    if (_busy || !mounted) return;
    final own = cards.where((c) => c.isOwn && c.kind == pickKind).lastOrNull;
    if (own == null || own.pending || _reaches(own, party)) return;
    _busy = true;
    try {
      await savePick(widget.host, widget.chatId, party, cards, Pick.of(own));
      _busy = false;
    } on PluginException {
      // Beim nächsten Öffnen des Gesprächs noch einmal.
    }
  }

  @override
  Widget build(BuildContext context) => PartyBuilder(
    host: widget.host,
    chatId: widget.chatId,
    builder: (context, party, cards) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_renew(party, cards)),
      );
      return const SizedBox.shrink();
    },
  );
}

/// Was eine Gruppe zum Spielen braucht: was auf den Tisch kommt, wer mit wem
/// spielt und wie es ausging.
class TablePage extends StatefulWidget {
  const TablePage({
    super.key,
    required this.host,
    required this.chatId,
    required this.topic,
    this.game = '',
  });

  final PluginHost host;
  final String chatId;

  /// Thema der Runde, leer, wenn sie nicht mehr an der Tafel steht.
  final String topic;

  /// Worum es in der Runde geht, soweit bekannt.
  final String game;

  static String titleFor(String topic) => switch (topic) {
    'sport' => 'Teams und Ergebnisse',
    'music' => 'Stücke',
    _ => 'Spiele und Ergebnisse',
  };

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  bool _busy = false;

  /// Bis dahin fehlt vielleicht die eigene Auswahl. Wer dann tippt, ersetzte
  /// sie durch eine leere.
  bool _loading = true;

  PluginHost get _host => widget.host;
  bool get _isMusic => widget.topic == 'music';
  bool get _hasTable => widget.topic != 'sport';

  @override
  void initState() {
    super.initState();
    unawaited(_older());
  }

  /// Auswahl und Ergebnisse können weiter zurückliegen als das Gespräch, das
  /// gerade geladen ist.
  Future<void> _older() async {
    try {
      for (var i = 0; i < 8 && mounted; i++) {
        if (await _host.loadOlder(widget.chatId)) return;
      }
    } on PluginException {
      // Dann eben nur das Jüngste.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(Party party, List<PluginCard> cards, Pick pick) async {
    if (_busy) return;
    setState(() => _busy = true);
    await attempt(
      context,
      () => savePick(_host, widget.chatId, party, cards, pick),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _bring(Party party, List<PluginCard> cards, Pick own) async {
    final shelf = await Shelf.load(_host);
    if (!mounted) return;
    final brings = await openSheet<List<OwnGame>>(
      context,
      BringSheet(shelf: shelf, chosen: own.brings, isMusic: _isMusic),
    );
    if (brings == null || !mounted) return;
    await _save(party, cards, Pick(brings: brings, likes: own.likes));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(TablePage.titleFor(widget.topic))),
    body: PartyBuilder(
      host: _host,
      chatId: widget.chatId,
      builder: (context, party, cards) {
        final picks = picksIn(cards, party.ids);
        final own = picks[_host.me.id]?.$2 ?? const Pick();
        final waits = _busy || _loading && !picks.containsKey(_host.me.id);
        final table = tableOf(picks, party.players.length);
        final results = [
          for (final card in cards.reversed)
            if (card.kind == resultKind)
              if (Result.of(card) case final result?) (card, result),
        ];
        return PageList(
          children: [
            if (_hasTable) ...[
              Heading(
                'Was spielen wir?',
                hint: _isMusic
                    ? null
                    : 'Ihr seid zu ${party.players.length}. Passendes steht '
                          'oben.',
              ),
              if (table.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _isMusic
                        ? 'Hier stehen die Stücke, die ihr vorschlagt.'
                        : 'Hier steht, was jede und jeder mitbringt.',
                    style: TextStyle(color: context.skin.textMuted),
                  ),
                ),
              for (final game in table)
                _GamePanel(
                  game: game,
                  party: party,
                  fits: _isMusic || game.game.suits(party.players.length),
                  liked: own.likesGame(game.game.name),
                  onLike: waits
                      ? null
                      : () => _save(party, cards, own.toggle(game.game.name)),
                ),
              OutlinedButton.icon(
                key: const Key('table-bring'),
                onPressed: waits ? null : () => _bring(party, cards, own),
                icon: const Icon(Icons.add, size: 18),
                label: Text(
                  _isMusic ? 'Stücke vorschlagen' : 'Das bringe ich mit',
                ),
              ),
            ],
            if ([
              widget.game,
              for (final game in table) game.game.name,
            ].any((name) => plainName(name) == 'schach')) ...[
              const Heading('Schach online'),
              OutlinedButton.icon(
                key: const Key('table-chess'),
                onPressed: () => openSheet<void>(
                  context,
                  ChessSheet(host: _host, chatId: widget.chatId),
                ),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Partie auf Lichess'),
              ),
            ],
            if (!_isMusic) ...[
              const Heading(
                'Auslosen',
                hint: 'Das Ergebnis steht im Gespräch, jede Auslosung zählt.',
              ),
              OutlinedButton.icon(
                key: const Key('table-draw'),
                onPressed: party.players.length < 2
                    ? null
                    : () => openSheet<void>(
                        context,
                        _DrawSheet(
                          host: _host,
                          chatId: widget.chatId,
                          party: party,
                        ),
                      ),
                icon: const Icon(Icons.shuffle, size: 18),
                label: const Text('Teams oder Reihenfolge'),
              ),
              const Heading(
                'Ergebnisse',
                hint: 'Lesen nur die Mitglieder dieser Gruppe.',
              ),
              for (final (card, result) in results)
                _ResultPanel(
                  host: _host,
                  card: card,
                  result: result,
                  party: party,
                ),
              OutlinedButton.icon(
                key: const Key('table-result'),
                onPressed: () => openPage<bool>(
                  context,
                  EditResultPage(
                    host: _host,
                    chatId: widget.chatId,
                    party: party,
                    isSport: widget.topic == 'sport',
                    games: {
                      for (final (_, result) in results) result.game,
                      for (final game in table) game.game.name,
                    }.take(12).toList(),
                  ),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Ergebnis eintragen'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _GamePanel extends StatelessWidget {
  const _GamePanel({
    required this.game,
    required this.party,
    required this.fits,
    required this.liked,
    required this.onLike,
  });

  final TableGame game;
  final Party party;
  final bool fits;
  final bool liked;
  final VoidCallback? onLike;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Panel(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  game.game.name,
                  style: TextStyle(
                    color: fits ? skin.text : skin.textMuted,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Facts([
                  ...game.game.facts,
                  'von ${game.bringers.map(party.by).join(', ')}',
                ]),
                if (!fits)
                  Text(
                    'Passt nicht zu ${party.players.length} Personen',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                if (game.fans.isNotEmpty)
                  Text(
                    'Dafür: ${game.fans.map(party.name).join(', ')}',
                    style: TextStyle(color: skin.text, fontSize: 13),
                  ),
              ],
            ),
          ),
          IconButton(
            key: Key('like-${game.game.name}'),
            tooltip: liked ? 'Doch nicht' : 'Möchte ich spielen',
            isSelected: liked,
            onPressed: onLike,
            icon: const Icon(Icons.thumb_up_outlined),
            selectedIcon: Icon(Icons.thumb_up, color: skin.accent),
          ),
        ],
      ),
    );
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.host,
    required this.card,
    required this.result,
    required this.party,
  });

  final PluginHost host;
  final PluginCard card;
  final Result result;
  final Party party;

  @override
  Widget build(BuildContext context) => Panel(
    key: Key('result-${card.id}'),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EmojiText(
                result.game,
                style: TextStyle(
                  color: context.skin.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Facts([
                showDay(card.at),
                'von ${party.by(card.sender.id)} eingetragen',
              ]),
              const SizedBox(height: 6),
              ResultLines(result: result, name: party.name),
            ],
          ),
        ),
        if (card.isOwn && !card.pending)
          IconButton(
            tooltip: 'Entfernen',
            onPressed: () async {
              final sure = await confirm(
                context,
                title: 'Ergebnis entfernen?',
                text: 'Es verschwindet für alle in der Gruppe.',
                action: 'Entfernen',
              );
              if (sure && context.mounted) {
                await attempt(context, () => host.remove(card.roomId, card.id));
              }
            },
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
      ],
    ),
  );
}

/// Ausgang und Punkte, auf der Seite und im Gespräch gleich.
class ResultLines extends StatelessWidget {
  const ResultLines({super.key, required this.result, required this.name});

  final Result result;
  final String Function(String id) name;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          result.outcome(name),
          style: TextStyle(color: skin.text, fontWeight: FontWeight.w600),
        ),
        for (final id in result.ranked)
          if (result.points[id] case final points?)
            Row(
              children: [
                Expanded(
                  child: Text(name(id), style: TextStyle(color: skin.text)),
                ),
                Text('$points', style: TextStyle(color: skin.text)),
              ],
            ),
        if (result.points.isEmpty && result.players.length > 1)
          Text(
            'Dabei: ${result.players.map(name).join(', ')}',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        if (result.note.isNotEmpty)
          EmojiText(result.note, style: TextStyle(color: skin.text)),
      ],
    );
  }
}

/// Aus dem Regal wählen, was man mitbringt, oder etwas anderes nennen.
class BringSheet extends StatefulWidget {
  const BringSheet({
    super.key,
    required this.shelf,
    required this.chosen,
    this.isMusic = false,
  });

  final List<OwnGame> shelf;
  final List<OwnGame> chosen;
  final bool isMusic;

  @override
  State<BringSheet> createState() => _BringSheetState();
}

class _BringSheetState extends State<BringSheet> {
  final _text = TextEditingController();
  late final _chosen = {
    for (final game in widget.chosen) plainName(game.name): game,
  };
  late final _offered = {
    if (!widget.isMusic)
      for (final game in widget.shelf) plainName(game.name): game,
    ..._chosen,
  };

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final game = OwnGame.of({'name': _text.text});
    if (game == null || _chosen.length >= Pick.maxGames) return;
    final key = plainName(game.name);
    setState(() {
      final known = _offered.putIfAbsent(key, () => game);
      _chosen[key] = known;
    });
    _text.clear();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(
        widget.isMusic ? 'Stücke vorschlagen' : 'Das bringe ich mit',
        hint: 'Nur was du wählst, sieht die Gruppe.',
      ),
      if (_offered.isNotEmpty)
        Choices(
          values: _offered.keys,
          selected: _chosen.containsKey,
          label: (key) => _offered[key]!.name,
          keyOf: (key) => Key('bring-$key'),
          onTap: (key) => setState(() {
            if (_chosen.remove(key) == null && _chosen.length < Pick.maxGames) {
              _chosen[key] = _offered[key]!;
            }
          }),
        ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('bring-text'),
        controller: _text,
        maxLength: Game.maxName,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          labelText: widget.isMusic ? 'Stück' : 'Anderes Spiel',
          counterText: '',
          suffixIcon: IconButton(
            key: const Key('bring-add'),
            tooltip: 'Hinzufügen',
            onPressed: _add,
            icon: const Icon(Icons.add),
          ),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('bring-save'),
        onPressed: () {
          _add();
          Navigator.pop(context, _chosen.values.toList());
        },
        child: const Text('Der Gruppe zeigen'),
      ),
    ],
  );
}

class _DrawSheet extends StatefulWidget {
  const _DrawSheet({
    required this.host,
    required this.chatId,
    required this.party,
  });

  final PluginHost host;
  final String chatId;
  final Party party;

  @override
  State<_DrawSheet> createState() => _DrawSheetState();
}

class _DrawSheetState extends State<_DrawSheet> {
  late final _in = widget.party.ids;
  int _teams = 2;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final most = _in.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading('Wer spielt mit?'),
        Choices(
          values: widget.party.players,
          selected: (user) => _in.contains(user.id),
          label: (user) => widget.party.name(user.id),
          keyOf: (user) => Key('draw-${user.id}'),
          onTap: (user) => setState(() {
            if (!_in.remove(user.id)) _in.add(user.id);
          }),
        ),
        const Heading('Was wird gelost?'),
        Choices(
          values: [1, for (var n = 2; n <= 6 && n <= most; n++) n],
          selected: (n) => n == _teams,
          label: (n) => n == 1 ? 'Reihenfolge' : '$n Teams',
          keyOf: (n) => Key('draw-teams-$n'),
          onTap: (n) => setState(() => _teams = n),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('draw-go'),
          onPressed: _busy || _in.length < 2 || _in.length < _teams
              ? null
              : () async {
                  setState(() => _busy = true);
                  final done = await attempt(
                    context,
                    () => widget.host.post(
                      widget.chatId,
                      Draw.make([..._in], _teams).toDraft(widget.party.plain),
                    ),
                    done: 'Das Ergebnis steht im Gespräch',
                  );
                  if (!context.mounted) return;
                  if (done) {
                    Navigator.pop(context);
                  } else {
                    setState(() => _busy = false);
                  }
                },
          child: const Text('Auslosen'),
        ),
      ],
    );
  }
}

/// Die Karten einer Spielgruppe im Gespräch. `null`: Die Karte gehört nicht
/// hierher.
Widget? tableCard(PluginHost host, PluginCard card) {
  if (!const {pickKind, drawKind, resultKind}.contains(card.kind)) return null;
  return PartyBuilder(
    host: host,
    chatId: card.roomId,
    builder: (context, party, cards) {
      final skin = context.skin;
      switch (card.kind) {
        case pickKind:
          final pick = Pick.of(card);
          return ChatPanel(
            icon: Icons.extension_outlined,
            title: '${party.name(card.sender.id)}: Spielauswahl',
            children: [
              if (pick.brings.isNotEmpty)
                Text('Dabei: ${pick.brings.map((g) => g.name).join(', ')}'),
              if (pick.likes.isNotEmpty)
                Text('Gern gespielt: ${pick.likes.join(', ')}'),
              if (pick.brings.isEmpty && pick.likes.isEmpty)
                const Text('Noch nichts gewählt'),
            ],
          );
        case drawKind:
          final draw = Draw.of(card);
          if (draw == null) return const SizedBox.shrink();
          final number = drawNumber(cards, card);
          return ChatPanel(
            icon: Icons.shuffle,
            title: draw.isOrder ? 'Reihenfolge' : 'Teams',
            children: [
              if (draw.isOrder)
                for (final (i, id) in draw.teams.single.indexed)
                  Text('${i + 1}. ${party.name(id)}')
              else
                for (final (i, team) in draw.teams.indexed)
                  Text('Team ${i + 1}: ${team.map(party.name).join(', ')}'),
              Text(
                [
                  'Gelost von ${party.by(card.sender.id)}',
                  if (number > 1) '$number. Auslosung',
                ].join(' · '),
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ],
          );
        default:
          final result = Result.of(card);
          if (result == null) return const SizedBox.shrink();
          return ChatPanel(
            icon: Icons.scoreboard_outlined,
            title: result.game,
            children: [ResultLines(result: result, name: party.name)],
          );
      }
    },
  );
}
