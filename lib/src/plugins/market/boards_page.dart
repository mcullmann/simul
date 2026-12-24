import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'parts.dart';
import 'store.dart';

/// Die eigenen Märkte und die Suche nach weiteren. Ein Markt ist eine Tafel,
/// meist für eine Stadt oder ein Thema.
class BoardsView extends StatefulWidget {
  const BoardsView({super.key, required this.host, this.isStart = false});

  final PluginHost host;

  /// Steht als erste Seite da, solange es noch keinen Markt gibt.
  final bool isStart;

  @override
  State<BoardsView> createState() => _BoardsViewState();
}

class _BoardsViewState extends State<BoardsView> {
  late final _store = MarketStore.of(widget.host);
  final _words = TextEditingController();
  final _server = TextEditingController();
  Future<List<PluginBoard>>? _found;
  bool _otherServer = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void dispose() {
    _words.dispose();
    _server.dispose();
    super.dispose();
  }

  void _find() {
    final server = _server.text.trim();
    _found = widget.host.findBoards(
      _words.text.trim(),
      server: server.isEmpty ? null : server,
    );
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await attempt(context, action, done: done);
    if (mounted) {
      setState(() {
        _busy = false;
        _find();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: _store,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) => ListView(
          padding: EdgeInsets.fromLTRB(
            sideMargin(box.maxWidth, 680),
            16,
            sideMargin(box.maxWidth, 680),
            32,
          ),
          children: _children(context),
        ),
      ),
    );
    if (widget.isStart) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('Märkte')),
      body: body,
    );
  }

  List<Widget> _children(BuildContext context) {
    final skin = context.skin;
    return [
      if (widget.isStart) ...[
        const SizedBox(height: 12),
        Text(
          'Such dir deinen Markt',
          style: TextStyle(
            color: skin.text,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Ein Markt ist ein Schwarzes Brett für deine Stadt oder ein Thema. '
          'Du kannst in mehreren sein, Simul zeigt alles zusammen.',
          style: TextStyle(color: skin.textMuted),
        ),
        const SizedBox(height: 18),
      ] else ...[
        for (final board in _store.boards)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.storefront_outlined, color: skin.accent),
            title: Text(board.name),
            subtitle: Text(_about(board)),
            trailing: TextButton(
              onPressed: _busy ? null : () => _leave(board),
              child: const Text('Verlassen'),
            ),
          ),
        const Heading('Weitere Märkte'),
      ],
      TextField(
        key: const Key('market-board-search'),
        controller: _words,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => setState(_find),
        decoration: InputDecoration(
          labelText: 'Stadt oder Thema',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            tooltip: 'Suchen',
            onPressed: () => setState(_find),
            icon: const Icon(Icons.arrow_forward),
          ),
        ),
      ),
      if (_otherServer) ...[
        const SizedBox(height: 8),
        TextField(
          key: const Key('market-board-server'),
          controller: _server,
          autocorrect: false,
          onSubmitted: (_) => setState(_find),
          decoration: const InputDecoration(
            labelText: 'Server, etwa matrix.org',
            helperText: 'Jeder Server führt ein eigenes Verzeichnis.',
          ),
        ),
      ] else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _otherServer = true),
            child: const Text('Auf einem anderen Server suchen'),
          ),
        ),
      const SizedBox(height: 8),
      FutureBuilder(
        future: _found,
        builder: (context, found) {
          if (found.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (found.error case final error?) return Text('$error');
          final joined = {for (final board in _store.boards) board.id};
          final open = [
            for (final board in found.data ?? const <PluginBoard>[])
              if (!joined.contains(board.id)) board,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final board in open)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(board.name),
                  subtitle: Text(_about(board)),
                  trailing: FilledButton(
                    key: Key('market-join-${board.id}'),
                    onPressed: _busy
                        ? null
                        : () => _run(() => widget.host.joinBoard(board)),
                    child: const Text('Beitreten'),
                  ),
                ),
              if (open.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Keinen weiteren Markt gefunden.',
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('market-board-create'),
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add_business_outlined),
          label: const Text('Eigenen Markt eröffnen'),
        ),
      ),
    ];
  }

  String _about(PluginBoard board) => [
    board.members == 1 ? '1 Mitglied' : '${board.members} Mitglieder',
    if (board.about.isNotEmpty) board.about,
  ].join(' · ');

  Future<void> _leave(PluginBoard board) async {
    final sure = await confirm(
      context,
      title: '${board.name} verlassen?',
      text:
          'Deine Anzeigen bleiben dort stehen, bis sie ablaufen. Entferne sie '
          'vorher, wenn du das nicht willst.',
      action: 'Verlassen',
    );
    if (sure) await _run(() => widget.host.leaveBoard(board.id));
  }

  Future<void> _create() async {
    final made = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _CreateDialog(name: _words.text.trim()),
    );
    if (made == null) return;
    await _run(
      () => widget.host.createBoard(
        made.$1,
        about: made.$2,
        data: const {'v': 1},
      ),
      done: '${made.$1} ist eröffnet',
    );
  }
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.name});

  final String name;

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  late final _name = TextEditingController(text: widget.name);
  final _about = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Markt eröffnen'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('market-board-name'),
              controller: _name,
              autofocus: true,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Markt Hameln',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _about,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Wofür ist er da?'),
            ),
            Text(
              'Jeder kann den Markt finden und lesen. Du bist für ihn '
              'verantwortlich und kannst fremde Anzeigen entfernen.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('market-board-ok'),
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (
                _name.text.trim(),
                _about.text.trim(),
              )),
        child: const Text('Eröffnen'),
      ),
    ],
  );
}
