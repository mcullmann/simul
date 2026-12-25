import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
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
      for (final board in _store.invitations) _invitation(board),
      if (widget.isStart) ...[
        const SizedBox(height: 12),
        Text(
          'Wähle einen Markt',
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Ein Markt sammelt Anzeigen für eine Stadt oder ein Thema. '
          'Du kannst in mehreren sein, Simul zeigt alles zusammen.',
          style: TextStyle(color: skin.textMuted),
        ),
        const SizedBox(height: 18),
      ] else ...[
        for (final board in _store.boards)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              board.access == BoardAccess.closed
                  ? Icons.lock_outline
                  : Icons.storefront_outlined,
              color: skin.accent,
            ),
            title: Text(board.name),
            subtitle: Text(_about(board)),
            trailing: PopupMenuButton<VoidCallback>(
              key: Key('market-board-menu-${board.id}'),
              tooltip: 'Mehr',
              enabled: !_busy,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _invite(board),
                  child: const MenuLine(
                    Icons.person_add_outlined,
                    'Jemanden einladen',
                  ),
                ),
                if (board.address case final address?)
                  PopupMenuItem(
                    value: () async {
                      await Clipboard.setData(ClipboardData(text: address));
                      if (mounted) showNote(this.context, 'Kopiert: $address');
                    },
                    child: const MenuLine(Icons.link, 'Adresse kopieren'),
                  ),
                PopupMenuItem(
                  value: () => _leave(board),
                  child: const MenuLine(Icons.logout, 'Verlassen'),
                ),
              ],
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
          labelText: 'Stadt, Thema oder Adresse',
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

  Widget _invitation(PluginBoard board) {
    final skin = context.skin;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Einladung zu ${board.name}',
              style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
            ),
            if (board.about.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(board.about, style: TextStyle(color: skin.textMuted)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: Key('market-accept-${board.id}'),
                  onPressed: _busy
                      ? null
                      : () => _run(() => widget.host.joinBoard(board)),
                  child: const Text('Beitreten'),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => widget.host.leaveBoard(board.id)),
                  child: const Text('Ablehnen'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _invite(PluginBoard board) async {
    final user = await showDialog<String>(
      context: context,
      builder: (_) => _InviteDialog(board: board),
    );
    if (user == null) return;
    await _run(
      () => widget.host.inviteToBoard(board.id, user),
      done: 'Eingeladen: $user',
    );
  }

  String _about(PluginBoard board) => [
    if (board.access == BoardAccess.closed) 'Nur auf Einladung',
    board.members == 1 ? '1 Mitglied' : '${board.members} Mitglieder',
    if (board.about.isNotEmpty) board.about,
  ].join(' · ');

  Future<void> _leave(PluginBoard board) async {
    final own = [
      for (final ad in _store.mine)
        if (ad.card.roomId == board.id) ad,
    ];
    final sure = await confirm(
      context,
      title: '${board.name} verlassen?',
      text: own.isEmpty
          ? 'Du siehst die Anzeigen dort dann nicht mehr.'
          : 'Vorher löscht Simul deine ${own.length == 1 ? 'Anzeige' : '${own.length} Anzeigen'} '
                'dort. Danach könntest du das nicht mehr. Deine Gespräche '
                'bleiben.',
      action: own.isEmpty ? 'Verlassen' : 'Löschen und verlassen',
    );
    if (!sure) return;
    await _run(() async {
      for (final ad in own) {
        await _store.remove(ad);
      }
      await widget.host.leaveBoard(board.id);
    });
  }

  Future<void> _create() async {
    final made = await showDialog<(String, String, BoardAccess)>(
      context: context,
      builder: (_) => _CreateDialog(name: _words.text.trim()),
    );
    if (made == null) return;
    await _run(
      () => widget.host.createBoard(
        made.$1,
        about: made.$2,
        data: const {'v': 1},
        access: made.$3,
      ),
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
  bool _closed = false;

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
            SwitchListTile(
              key: const Key('market-board-closed'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Nur auf Einladung'),
              subtitle: const Text('Für Haus, Verein oder Freunde'),
              value: _closed,
              onChanged: (value) => setState(() => _closed = value),
            ),
            const SizedBox(height: 6),
            Text(
              _closed
                  ? 'Nur Eingeladene finden und lesen den Markt, der Server '
                        'nicht. Wer später dazukommt, sieht ältere Anzeigen '
                        'erst, wenn sie neu eingestellt werden.'
                  : 'Jeder kann den Markt finden und lesen. Du bist für ihn '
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
                _closed ? BoardAccess.closed : BoardAccess.open,
              )),
        child: const Text('Eröffnen'),
      ),
    ],
  );
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.board});

  final PluginBoard board;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  static final _id = RegExp(r'^@[^\s:]+:[^\s:]+(:\d+)?$');
  final _user = TextEditingController();

  @override
  void dispose() {
    _user.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Zu ${widget.board.name} einladen'),
    content: SizedBox(
      width: 400,
      child: TextField(
        key: const Key('market-invite-user'),
        controller: _user,
        autofocus: true,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Matrix-ID',
          hintText: '@name:server.de',
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('market-invite-ok'),
        onPressed: _id.hasMatch(_user.text.trim())
            ? () => Navigator.pop(context, _user.text.trim())
            : null,
        child: const Text('Einladen'),
      ),
    ],
  );
}
