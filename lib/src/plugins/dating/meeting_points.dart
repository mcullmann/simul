import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'profile_editor.dart' show Pick;

/// Treffpunkte: verschlüsselte Räume je Gegend, in denen Profile stehen.
class MeetingPoints extends StatefulWidget {
  const MeetingPoints({super.key, required this.dating});

  final DatingController dating;

  @override
  State<MeetingPoints> createState() => _MeetingPointsState();
}

class _MeetingPointsState extends State<MeetingPoints> {
  final _query = TextEditingController();
  final _server = TextEditingController();
  List<PluginBoard>? _found;
  String? _error;
  bool _busy = false;

  DatingController get _dating => widget.dating;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    final server = _server.text.trim();
    try {
      final found = await _dating.host.findBoards(
        _query.text.trim(),
        server: server.isEmpty ? null : server,
      );
      _found = [
        for (final b in found)
          if (b.access == BoardAccess.sealed && !b.joined) b,
      ]..sort((a, b) => b.members.compareTo(a.members));
      _error = null;
    } on PluginException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _join(PluginBoard board) async {
    setState(() => _busy = true);
    await attempt(context, () => _dating.host.joinBoard(board));
    if (mounted) await _search();
  }

  Future<void> _copy(String address) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: address));
    messenger?.showSnackBar(
      const SnackBar(
        content: Text(
          'Kopiert. Wer die Adresse in die Suche gibt, findet ihn.',
        ),
      ),
    );
  }

  Future<void> _create() async {
    final name = await openSheet<String>(
      context,
      _dating.mode,
      _CreateSheet(suggestion: _dating.suggestedRegion),
    );
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    await attempt(
      context,
      () => _dating.host.createBoard(
        name,
        about: 'Treffpunkt zum Kennenlernen, ab 18',
        access: BoardAccess.sealed,
      ),
    );
    if (mounted) await _search();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final joined = _dating.meetingPoints;
    final invitations = _dating.invitations;
    final found = [
      ...invitations,
      for (final b in _found ?? const <PluginBoard>[])
        if (!_dating.boards.any((own) => own.id == b.id)) b,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (joined.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 20),
            child: Text(
              'Such dir einen Treffpunkt',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        Panel(
          title: joined.isEmpty ? null : 'Deine Treffpunkte',
          hint:
              'Dein Profil steht nur dort, wo du beitrittst. Es ist '
              'verschlüsselt, aber alle Mitglieder können es lesen, und '
              'beitreten darf jeder. Dass du Mitglied bist, sieht auch der '
              'Server.',
          child: Column(
            children: [
              for (final board in joined) ...[
                _Row(
                  board: board,
                  action: PopupMenuButton<VoidCallback>(
                    key: Key('dating-board-${board.id}'),
                    tooltip: 'Mehr',
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      if (board.address case final address?)
                        PopupMenuItem(
                          value: () => _copy(address),
                          child: const MenuLine(Icons.link, 'Adresse kopieren'),
                        ),
                      PopupMenuItem(
                        value: () => attempt(
                          context,
                          () => _dating.leaveMeetingPoint(board.id),
                        ),
                        child: const MenuLine(Icons.logout, 'Verlassen'),
                      ),
                    ],
                  ),
                ),
                _ShownHere(dating: _dating, board: board),
              ],
              if (_ownModes(_dating).length > 1)
                Text(
                  'Deine Profile tragen dieselbe Matrix-ID. Wer hier zwei '
                  'davon sieht, weiß, dass beide zu dir gehören.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
            ],
          ),
        ),
        Panel(
          title: 'Treffpunkte finden',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('dating-find-board'),
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Stadt, Gegend oder Adresse',
                  suffixIcon: IconButton(
                    tooltip: 'Suchen',
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _server,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                  hintText: 'Anderer Server, zum Beispiel matrix.org',
                ),
              ),
              const SizedBox(height: 10),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?)
                Text(error, style: TextStyle(color: skin.danger)),
              for (final board in found)
                _Row(
                  board: board,
                  action: FilledButton(
                    key: Key('dating-join-${board.id}'),
                    onPressed: _busy ? null : () => _join(board),
                    child: Text(board.invited ? 'Annehmen' : 'Beitreten'),
                  ),
                ),
              if (!_busy && _error == null && found.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    joined.isEmpty
                        ? 'Hier gibt es noch keinen. Mach den Anfang und lade andere ein.'
                        : 'Keine weiteren gefunden.',
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
              TextButton.icon(
                key: const Key('dating-create-board'),
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.add),
                label: const Text('Treffpunkt gründen'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

List<Mode> _ownModes(DatingController dating) => [
  for (final mode in Mode.values)
    if (dating.hasProfile(mode)) mode,
];

/// Welche der eigenen Profile an einem Treffpunkt stehen. Erst ab zweien gibt
/// es etwas zu wählen.
class _ShownHere extends StatelessWidget {
  const _ShownHere({required this.dating, required this.board});

  final DatingController dating;
  final PluginBoard board;

  @override
  Widget build(BuildContext context) {
    final own = _ownModes(dating);
    if (own.length < 2) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Tags([
          for (final mode in own)
            if (dating.isShownAt(board.id, mode) case final shown)
              Pick(
                key: Key('dating-shown-${mode.name}-${board.id}'),
                label: mode.label,
                selected: shown,
                onTap: () => attempt(
                  context,
                  () => dating.setShownAt(board.id, mode, !shown),
                ),
              ),
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.board, required this.action});

  final PluginBoard board;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EmojiText(
                board.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                board.members == 1
                    ? '1 Mitglied'
                    : '${board.members} Mitglieder',
                style: TextStyle(color: context.skin.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        action,
      ],
    ),
  );
}

class _CreateSheet extends StatefulWidget {
  const _CreateSheet({required this.suggestion});

  final String suggestion;

  @override
  State<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends State<_CreateSheet> {
  late final _name = TextEditingController(text: widget.suggestion);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Treffpunkt gründen',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      Text(
        'Jeder kann ihn finden und beitreten. Nimm eine Gegend, die groß genug '
        'ist: Es braucht viele Menschen, damit zwei zueinanderfinden.',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('dating-board-name'),
        controller: _name,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Name der Gegend'),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('dating-board-create'),
          onPressed: () {
            final name = _name.text.trim();
            if (name.isNotEmpty) Navigator.of(context).pop(name);
          },
          child: const Text('Gründen'),
        ),
      ),
    ],
  );
}
