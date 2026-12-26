import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'store.dart';
import 'ui.dart';

/// Eine Form, in der man eine Tafel eröffnen kann.
class BoardOption {
  const BoardOption({
    required this.access,
    required this.label,
    required this.hint,
    required this.explains,
  });

  final BoardAccess access;
  final String label;
  final String hint;

  /// Wer sie findet und liest, in einfachen Worten.
  final String explains;
}

const closedBoard = BoardOption(
  access: BoardAccess.closed,
  label: 'Nur auf Einladung',
  hint: 'Für Haus, Verein, Familie oder Freunde',
  explains:
      'Nur Eingeladene finden und lesen sie, der Server liest nicht mit. '
      'Wer später dazukommt, sieht Älteres erst, wenn Simul es bei den '
      'anderen erneuert.',
);
const requestBoard = BoardOption(
  access: BoardAccess.onRequest,
  label: 'Auf Anfrage',
  hint: 'Jeder findet sie, du lässt die Leute hinein',
  explains:
      'Jeder findet sie und kann anfragen, du entscheidest. Lesen können nur '
      'Mitglieder, der Server liest nicht mit.',
);
const sealedBoard = BoardOption(
  access: BoardAccess.sealed,
  label: 'Offen für alle, verschlüsselt',
  hint: 'Jeder darf sofort beitreten, der Server liest nicht mit',
  explains:
      'Jeder findet sie und kann beitreten. Lesen können nur Mitglieder. Du '
      'bist verantwortlich und kannst Einträge entfernen und Leute '
      'ausschließen.',
);
const openBoard = BoardOption(
  access: BoardAccess.open,
  label: 'Öffentlich',
  hint: 'Jeder kann mitlesen, auch ohne beizutreten',
  explains:
      'Jeder findet und liest sie, auch der Server. Du bist verantwortlich '
      'und kannst Einträge entfernen und Leute ausschließen.',
);

/// Wie die Tafeln in einem Bereich heißen. [one] und [many] sind Wörter wie
/// „Nachbarschaft“ und „Nachbarschaften“, [newOne] etwa „Neue Nachbarschaft“.
class BoardWords {
  const BoardWords({
    required this.one,
    required this.many,
    required this.newOne,
    required this.icon,
    required this.headline,
    required this.intro,
    required this.searchLabel,
    required this.nameHint,
    required this.options,
  });

  final String one;
  final String many;
  final String newOne;
  final IconData icon;

  /// Steht oben, solange man noch nirgends dabei ist.
  final String headline;
  final String intro;
  final String searchLabel;
  final String nameHint;

  /// Die erste ist vorgewählt. Vor [sealedBoard] steht immer [requestBoard]:
  /// Wer Fremde sofort mitlesen lässt, soll das ausdrücklich wählen.
  final List<BoardOption> options;

  List<BoardOption> get _choices => [
    for (final option in options) ...[
      if (option == sealedBoard && !options.contains(requestBoard))
        requestBoard,
      option,
    ],
  ];
}

/// Was jemand für eine neue Tafel eingegeben hat.
class NewBoard {
  const NewBoard(
    this.name,
    this.access, {
    this.about = '',
    this.data = const {'v': 1},
  });

  final String name;
  final BoardAccess access;
  final String about;
  final Map<String, dynamic> data;
}

/// Eigene Tafeln, Einladungen, Suche und das Eröffnen einer neuen.
class BoardsView extends StatefulWidget {
  const BoardsView({
    super.key,
    required this.store,
    required this.words,
    this.isStart = false,
    this.onCreate,
    this.beforeJoin,
    this.beforeLeave,
    this.header,
  });

  final AreaStore store;
  final BoardWords words;

  /// Steht als erste Seite da, solange es noch keine Tafel gibt.
  final bool isStart;

  /// Eigener Dialog zum Eröffnen, sonst fragt Simul Name, Zweck und Form ab.
  final Future<NewBoard?> Function(BuildContext context, String name)? onCreate;

  /// Etwas, das man vor dem Beitritt wissen muss. `false` bricht ab.
  final Future<bool> Function(BuildContext context, PluginBoard board)?
  beforeJoin;

  /// Etwas, das vor dem Verlassen zu regeln ist, etwa wer die Aufsicht
  /// übernimmt. `false` bricht ab.
  final Future<bool> Function(BuildContext context, PluginBoard board)?
  beforeLeave;
  final Widget? header;

  @override
  State<BoardsView> createState() => _BoardsViewState();
}

class _BoardsViewState extends State<BoardsView> {
  final _words = TextEditingController();
  final _server = TextEditingController();
  Future<List<PluginBoard>>? _found;
  bool _otherServer = false;
  bool _busy = false;

  AreaStore get _store => widget.store;
  PluginHost get _host => widget.store.host;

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
    _found = _host.findBoards(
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

  Future<void> _join(PluginBoard board) async {
    if (await widget.beforeJoin?.call(context, board) ?? true) {
      if (mounted) await _run(() => _host.joinBoard(board));
    }
  }

  Future<void> _ask(PluginBoard board) async {
    if (!(await widget.beforeJoin?.call(context, board) ?? true)) return;
    if (!mounted) return;
    final reason = await askText(
      context,
      title: 'Bei ${board.name} anfragen',
      action: 'Anfragen',
      label: 'Wer bist du? (freiwillig)',
      note:
          'Die Aufsicht entscheidet. Deinen Namen und diesen Text sehen alle '
          'Mitglieder und der Server.',
      maxLength: 300,
      required: false,
    );
    if (reason == null) return;
    await _run(
      () => _host.askToJoin(board, reason: reason.trim()),
      done: 'Angefragt. Eine Zusage kommt als Einladung.',
    );
  }

  Widget _enter(PluginBoard board) {
    if (board.asked) {
      return OutlinedButton(
        key: Key('board-withdraw-${board.id}'),
        onPressed: _busy ? null : () => _run(() => _host.leaveBoard(board.id)),
        child: const Text('Zurückziehen'),
      );
    }
    final asks = board.access == BoardAccess.onRequest;
    return FilledButton(
      key: Key('board-join-${board.id}'),
      onPressed: _busy ? null : () => asks ? _ask(board) : _join(board),
      child: Text(asks ? 'Anfragen' : 'Beitreten'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: _store,
      builder: (context, _) => PageList(children: _children(context)),
    );
    if (widget.isStart) return body;
    return Scaffold(
      appBar: AppBar(title: Text(widget.words.many)),
      body: body,
    );
  }

  List<Widget> _children(BuildContext context) {
    final skin = context.skin;
    final words = widget.words;
    return [
      if (widget.isStart) ...[
        const SizedBox(height: 12),
        Text(
          words.headline,
          style: TextStyle(
            color: skin.text,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(words.intro, style: TextStyle(color: skin.textMuted, height: 1.4)),
        const SizedBox(height: 18),
      ],
      ?widget.header,
      for (final board in _store.invitations) _invitation(board),
      if (!widget.isStart)
        for (final board in _store.boards) ...[
          _mine(board),
          for (final request in board.requests) _request(board, request),
        ],
      Heading('${words.many} finden'),
      TextField(
        key: const Key('board-search'),
        controller: _words,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => setState(_find),
        decoration: InputDecoration(
          labelText: words.searchLabel,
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
          key: const Key('board-server'),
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
                  leading: Icon(words.icon),
                  title: Text(board.name),
                  subtitle: Text(_about(board)),
                  trailing: _enter(board),
                ),
              if (open.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Hier ist noch nichts zu finden.',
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
          key: const Key('board-create'),
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add),
          label: Text(words.newOne),
        ),
      ),
    ];
  }

  Widget _mine(PluginBoard board) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      board.access == BoardAccess.closed
          ? Icons.lock_outline
          : widget.words.icon,
      color: context.skin.accent,
    ),
    title: Text(board.name),
    subtitle: Text(_about(board)),
    trailing: PopupMenuButton<VoidCallback>(
      key: Key('board-menu-${board.id}'),
      tooltip: 'Mehr',
      enabled: !_busy,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (board.canModerate ||
            board.access == BoardAccess.open ||
            board.access == BoardAccess.sealed)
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
              if (mounted) showNote(context, 'Kopiert: $address');
            },
            child: const MenuLine(Icons.link, 'Adresse kopieren'),
          ),
        if (board.access == BoardAccess.sealed && board.canModerate)
          PopupMenuItem(
            key: const Key('board-require'),
            value: () => _require(board),
            child: const MenuLine(
              Icons.how_to_reg_outlined,
              'Beitritt nur auf Anfrage',
            ),
          ),
        PopupMenuItem(
          value: () => _leave(board),
          child: const MenuLine(Icons.logout, 'Verlassen'),
        ),
      ],
    ),
  );

  Widget _request(PluginBoard board, BoardRequest request) {
    final skin = context.skin;
    final id = request.user.id;
    Future<void> answer(bool accept) => _run(
      () => _host.answerRequest(board.id, id, accept: accept),
      done: accept ? '${request.user.name} ist eingeladen' : null,
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${request.user.name} möchte zu ${board.name}',
            style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
          ),
          // Den Namen wählt jeder selbst, die Matrix-ID nicht.
          Text(id, style: TextStyle(color: skin.textMuted, fontSize: 13)),
          if (request.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(request.reason, style: TextStyle(color: skin.text)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                key: Key('request-accept-$id'),
                onPressed: _busy ? null : () => answer(true),
                child: const Text('Hereinlassen'),
              ),
              TextButton(
                key: Key('request-decline-$id'),
                onPressed: _busy ? null : () => answer(false),
                child: const Text('Ablehnen'),
              ),
              TextButton(
                key: Key('request-ban-$id'),
                onPressed: _busy
                    ? null
                    : () => _run(() => _host.excludeFromBoard(board.id, id)),
                child: const Text('Dauerhaft ablehnen'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _require(PluginBoard board) async {
    final sure = await confirm(
      context,
      title: 'Nur noch auf Anfrage?',
      text:
          'Neue müssen dann anfragen, und die Aufsicht entscheidet. Auch '
          'einladen kann nur noch sie. Wer schon dabei ist, bleibt.',
      action: 'Umstellen',
    );
    if (sure) await _run(() => _host.requireRequest(board.id));
  }

  Widget _invitation(PluginBoard board) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Einladung: ${board.name}',
          style: TextStyle(
            color: context.skin.text,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (board.about.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(board.about, style: TextStyle(color: context.skin.textMuted)),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              key: Key('board-accept-${board.id}'),
              onPressed: _busy ? null : () => _join(board),
              child: const Text('Beitreten'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() => _host.leaveBoard(board.id)),
              child: const Text('Ablehnen'),
            ),
          ],
        ),
      ],
    ),
  );

  String _about(PluginBoard board) => [
    if (board.access == BoardAccess.closed) 'Nur auf Einladung',
    if (board.asked) 'Deine Anfrage läuft',
    if (board.access == BoardAccess.onRequest && !board.asked) 'Auf Anfrage',
    if (board.access == BoardAccess.open) 'Öffentlich',
    board.members == 1 ? '1 Mitglied' : '${board.members} Mitglieder',
    if (board.about.isNotEmpty) board.about,
  ].join(' · ');

  Future<void> _invite(PluginBoard board) async {
    PluginUser? user;
    await _run(() async {
      user = await _host.pickPerson(
        context,
        title: 'Zu ${board.name} einladen',
      );
    });
    final id = user?.id;
    if (id == null || !mounted) return;
    await attemptInvite(
      context,
      id,
      ({required pardon}) => _host.inviteToBoard(board.id, id, pardon: pardon),
      from: board.name,
    );
  }

  Future<void> _leave(PluginBoard board) async {
    if (!(await widget.beforeLeave?.call(context, board) ?? true)) return;
    if (!mounted) return;
    final clean = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${board.name} verlassen?'),
        content: const SizedBox(
          width: 400,
          child: Text(
            'Was du dort eingestellt hast, kannst du später nicht mehr '
            'entfernen. Andere sehen es dann, bis es abläuft.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            key: const Key('board-leave-keep'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nur verlassen'),
          ),
          FilledButton(
            key: const Key('board-leave-clean'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Einträge entfernen und verlassen'),
          ),
        ],
      ),
    );
    if (clean == null) return;
    // Scheitert das Entfernen, bleibt man, um es noch einmal zu versuchen.
    await _run(() async {
      if (clean) await _store.removeOwn(board.id);
      await _host.leaveBoard(board.id);
    });
  }

  Future<void> _create() async {
    final name = _words.text.trim();
    final made = widget.onCreate == null
        ? await showDialog<NewBoard>(
            context: context,
            builder: (_) => _CreateDialog(name: name, words: widget.words),
          )
        : await widget.onCreate!(context, name);
    if (made == null) return;
    await _run(
      () => _host.createBoard(
        made.name,
        about: made.about,
        data: made.data,
        access: made.access,
      ),
      done: '${made.name} ist eröffnet',
    );
  }
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.name, required this.words});

  final String name;
  final BoardWords words;

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  late final _name = TextEditingController(text: widget.name);
  final _about = TextEditingController();
  late BoardOption _option = widget.words._choices.first;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.words._choices;
    return AlertDialog(
      title: Text(widget.words.newOne),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('board-name'),
                controller: _name,
                autofocus: true,
                maxLength: 60,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: widget.words.nameHint,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _about,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Worum geht es?'),
              ),
              if (options.length > 1)
                AccessChoice(
                  options: options,
                  value: _option,
                  onChanged: (option) => setState(() => _option = option),
                ),
              const SizedBox(height: 6),
              Text(
                _option.explains,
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
          key: const Key('board-ok'),
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  NewBoard(
                    _name.text.trim(),
                    _option.access,
                    about: _about.text.trim(),
                  ),
                ),
          child: const Text('Eröffnen'),
        ),
      ],
    );
  }
}

/// Wer eine neue Tafel finden und lesen kann.
class AccessChoice extends StatelessWidget {
  const AccessChoice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<BoardOption> options;
  final BoardOption value;
  final ValueChanged<BoardOption> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final option in options)
        ListTile(
          key: Key('board-access-${option.access.name}'),
          contentPadding: EdgeInsets.zero,
          selected: option == value,
          leading: Icon(
            option == value
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
          ),
          title: Text(option.label),
          subtitle: Text(option.hint),
          onTap: () => onChanged(option),
        ),
    ],
  );
}

/// Für neue Einträge: auf welche Tafel. Bei nur einer steht nichts da.
class BoardPicker extends StatelessWidget {
  const BoardPicker({
    super.key,
    required this.boards,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final List<PluginBoard> boards;
  final String? value;
  final ValueChanged<String> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) => boards.length < 2
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(label),
            Choices(
              values: boards,
              selected: (board) => board.id == value,
              label: (board) => board.name,
              onTap: (board) => onChanged(board.id),
            ),
          ],
        );
}

/// Fragt, auf welche Tafel etwas soll. Gibt es nur eine, ist es die.
Future<String?> pickBoard(
  BuildContext context,
  List<PluginBoard> boards,
) async {
  if (boards.length < 2) return boards.firstOrNull?.id;
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Wohin?'),
      children: [
        for (final board in boards)
          SimpleDialogOption(
            key: Key('pick-${board.id}'),
            onPressed: () => Navigator.pop(context, board.id),
            child: Text(board.name),
          ),
      ],
    ),
  );
}

/// Zeigt [builder], sobald es eine Tafel gibt, und davor [start].
class StoreBuilder<S extends AreaStore> extends StatelessWidget {
  const StoreBuilder({
    super.key,
    required this.store,
    required this.start,
    required this.builder,
  });

  final S store;
  final Widget start;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      if (!store.ready) return const Center(child: CircularProgressIndicator());
      return store.boards.isEmpty ? start : builder(context);
    },
  );
}

/// Zeigt oben auf einer Seite, wo man dabei ist, und führt zur Verwaltung.
class BoardBar extends StatelessWidget {
  const BoardBar({
    super.key,
    required this.store,
    required this.words,
    this.page,
  });

  final AreaStore store;
  final BoardWords words;

  /// Statt der üblichen [BoardsView].
  final Widget? page;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(words.icon, color: context.skin.accent),
    title: Text(
      store.boards.length == 1
          ? store.boards.single.name
          : '${store.boards.length} ${words.many}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
    subtitle: Text(
      store.invitations.isNotEmpty
          ? 'Du hast eine Einladung'
          : store.boards.any((b) => b.requests.isNotEmpty)
          ? 'Jemand möchte beitreten'
          : store.boards.length == 1
          ? store.boards.single.members == 1
                ? 'Noch bist du allein. Lade jemanden ein.'
                : '${store.boards.single.members} Mitglieder'
          : store.boards.map((b) => b.name).join(', '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () =>
        openPage<void>(context, page ?? BoardsView(store: store, words: words)),
  );
}
