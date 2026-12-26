import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'model.dart';
import 'profile_editor.dart' show Pick;

/// Treffpunkte: verschlüsselte Räume je Gegend, in denen Profile stehen.
class MeetingPoints extends StatefulWidget {
  const MeetingPoints({super.key, required this.dating});

  final DatingController dating;

  @override
  State<MeetingPoints> createState() => _MeetingPointsState();
}

class _MeetingPointsState extends State<MeetingPoints> {
  late final _query = TextEditingController(
    text: _dating.hasMeetingPoint ? '' : _dating.suggestedRegion,
  );
  final _server = TextEditingController();
  List<PluginBoard>? _found;
  String? _error;
  bool _busy = false;
  bool _otherServer = false;

  /// Für die Gegend aus dem Profil gab es nichts, also steht alles da.
  bool _widened = false;

  DatingController get _dating => widget.dating;

  @override
  void initState() {
    super.initState();
    _search(mayWiden: true);
  }

  @override
  void dispose() {
    _query.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _search({bool mayWiden = false}) async {
    setState(() => _busy = true);
    try {
      var found = await _find(_query.text.trim());
      _widened = mayWiden && found.isEmpty && _query.text.isNotEmpty;
      if (_widened) found = await _find('');
      _found = found;
      _error = null;
    } on PluginException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<List<PluginBoard>> _find(String query) async {
    final server = _server.text.trim();
    final found = await _dating.host.findBoards(
      query,
      server: server.isEmpty ? null : server,
    );
    // Offen Lesbares ist kein Ort für ein Profil.
    return [
      for (final b in found)
        if (!b.joined &&
            (b.access == BoardAccess.sealed ||
                b.access == BoardAccess.onRequest))
          b,
    ]..sort((a, b) => b.members.compareTo(a.members));
  }

  Future<void> _run(Future<void> Function() action, [String? done]) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    final ok = await attempt(context, () async {
      await action();
      return true;
    });
    if (ok != null && done != null) {
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    }
    if (mounted) await _search();
  }

  Future<void> _ask(PluginBoard board) async {
    final sure = await confirm(
      context,
      title: 'Bei ${cleanName(board.name)} anfragen?',
      text:
          'Die Aufsicht entscheidet. Deine Matrix-ID und dein Name '
          '„${_dating.host.me.name}“ sind dabei für alle Mitglieder und den '
          'Server zu sehen. Dein Profil geht erst nach der Zusage hin.',
      action: 'Anfragen',
    );
    if (!sure || !mounted) return;
    await _run(
      () => _dating.host.askToJoin(board),
      'Angefragt. Eine Zusage kommt als Einladung.',
    );
  }

  Future<void> _leave(PluginBoard board) async {
    if (board.canModerate && board.members > 1) {
      final sure = await confirm(
        context,
        title: '${cleanName(board.name)} verlassen?',
        text:
            'Du hast hier die Aufsicht. Gib sie vorher weiter, sonst lässt '
            'vielleicht niemand mehr Neue herein und niemand entfernt falsche '
            'Profile.',
        action: 'Trotzdem verlassen',
      );
      if (!sure || !mounted) return;
    }
    await _run(() => _dating.leaveMeetingPoint(board.id));
  }

  Widget _enter(PluginBoard board) {
    if (board.asked) {
      return OutlinedButton(
        key: Key('dating-unask-${board.id}'),
        onPressed: _busy
            ? null
            : () => _run(() => _dating.host.leaveBoard(board.id)),
        child: const Text('Zurückziehen'),
      );
    }
    final asks = board.access == BoardAccess.onRequest && !board.invited;
    return FilledButton(
      key: Key('dating-join-${board.id}'),
      onPressed: _busy
          ? null
          : () =>
                asks ? _ask(board) : _run(() => _dating.host.joinBoard(board)),
      child: Text(
        asks
            ? 'Anfragen'
            : board.invited
            ? 'Annehmen'
            : 'Beitreten',
      ),
    );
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
    final made = await openSheet<(String, BoardAccess)>(
      context,
      _dating.mode,
      _CreateSheet(suggestion: _dating.suggestedRegion),
    );
    if (made == null || !mounted) return;
    final (name, access) = made;
    await _run(
      () => _dating.host.createBoard(
        name,
        about: 'Treffpunkt zum Kennenlernen, ab 18',
        access: access,
      ),
    );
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
              'verschlüsselt, aber alle Mitglieder können es lesen. Dass du '
              'Mitglied bist, sieht auch der Server.',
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
                      if (board.canModerate)
                        PopupMenuItem(
                          value: () => openSheet<void>(
                            context,
                            _dating.mode,
                            _KeeperSheet(host: _dating.host, board: board),
                          ),
                          child: const MenuLine(
                            Icons.shield_outlined,
                            'Aufsicht weitergeben',
                          ),
                        ),
                      if (board.canModerate &&
                          board.access == BoardAccess.sealed)
                        PopupMenuItem(
                          value: () => _run(
                            () => _dating.host.requireRequest(board.id),
                            'Neue müssen jetzt anfragen',
                          ),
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
                ),
                if (_dating.waitingForConsent[board.id] case final count?)
                  _Contacts(
                    count: count,
                    onShow: () => _run(() => _dating.consentTo(board.id)),
                    onLeave: () => _leave(board),
                  ),
                for (final request in board.requests)
                  _Request(
                    request: request,
                    onAnswer: _busy
                        ? null
                        : (accept) => _run(
                            () => _dating.host.answerRequest(
                              board.id,
                              request.user.id,
                              accept: accept,
                            ),
                            accept ? 'Eingeladen' : null,
                          ),
                    onBan: _busy
                        ? null
                        : () => _run(
                            () => _dating.host.excludeFromBoard(
                              board.id,
                              request.user.id,
                            ),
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
              if (_otherServer)
                TextField(
                  key: const Key('dating-server'),
                  controller: _server,
                  autocorrect: false,
                  onSubmitted: (_) => _search(),
                  decoration: const InputDecoration(
                    hintText: 'Anderer Server, zum Beispiel matrix.org',
                  ),
                )
              else
                TextButton(
                  key: const Key('dating-other-server'),
                  onPressed: () => setState(() => _otherServer = true),
                  child: const Text('Auf einem anderen Server suchen'),
                ),
              const SizedBox(height: 10),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?)
                Text(error, style: TextStyle(color: skin.danger)),
              if (_widened && found.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'Für ${_query.text} gibt es noch keinen. Diese sind schon '
                    'da:',
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
              for (final board in found)
                _Row(board: board, action: _enter(board)),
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

/// Bevor ein Profil an einen neuen Treffpunkt geht, an dem eigene Kontakte
/// sind.
class _Contacts extends StatelessWidget {
  const _Contacts({
    required this.count,
    required this.onShow,
    required this.onLeave,
  });

  final int count;
  final VoidCallback onShow;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => Notice(
    key: const Key('dating-contacts'),
    icon: Icons.contacts_outlined,
    title: count == 1
        ? 'Einer deiner Kontakte ist hier'
        : '$count deiner Kontakte sind hier',
    text:
        'Dein Profil steht deshalb noch nicht da. Gezählt hat Simul nur auf '
        'diesem Gerät, wer es ist, erfährst du nicht.',
    actions: [
      TextButton(
        key: const Key('dating-contacts-ok'),
        onPressed: onShow,
        child: const Text('Trotzdem zeigen'),
      ),
      TextButton(onPressed: onLeave, child: const Text('Verlassen')),
    ],
  );
}

/// Fremder Text für ein Zitat: eine Zeile und keine Anführungszeichen, damit
/// er nicht daraus ausbricht.
String _quoted(String text) => cleanText(
  text.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp('["„“”«»‹›]'), '’'),
  300,
);

/// Jemand möchte an einen Treffpunkt, den man betreut.
class _Request extends StatelessWidget {
  const _Request({
    required this.request,
    required this.onAnswer,
    required this.onBan,
  });

  final BoardRequest request;
  final void Function(bool accept)? onAnswer;
  final VoidCallback? onBan;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.skin.textMuted, fontSize: 13);
    final id = request.user.id;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText('${cleanName(request.user.name)} möchte dazukommen'),
          // Den Namen wählt jeder selbst, die Matrix-ID nicht.
          Text(id, style: muted),
          // Als Zitat, damit es nicht aussieht, als sagte das Simul.
          if (_quoted(request.reason) case final reason when reason.isNotEmpty)
            EmojiText('Schreibt dazu: „$reason“'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonal(
                key: Key('dating-request-yes-$id'),
                onPressed: onAnswer == null ? null : () => onAnswer!(true),
                child: const Text('Hereinlassen'),
              ),
              TextButton(
                onPressed: onAnswer == null ? null : () => onAnswer!(false),
                child: const Text('Ablehnen'),
              ),
              TextButton(
                onPressed: onBan,
                child: const Text('Dauerhaft ablehnen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Wer einen Treffpunkt mitbetreuen soll.
class _KeeperSheet extends StatefulWidget {
  const _KeeperSheet({required this.host, required this.board});

  final PluginHost host;
  final PluginBoard board;

  @override
  State<_KeeperSheet> createState() => _KeeperSheetState();
}

class _KeeperSheetState extends State<_KeeperSheet> {
  late final _members = widget.host.members(widget.board.id);
  String _word = '';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Aufsicht weitergeben',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Text(
        'Die Aufsicht lässt Neue herein, entfernt falsche Profile und '
        'schließt Leute aus. Gib sie nur jemandem, dem du vertraust, nehmen '
        'lässt sie sich nicht mehr.',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const SizedBox(height: 12),
      TextField(
        onChanged: (v) => setState(() => _word = v.trim().toLowerCase()),
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Name oder Matrix-ID',
        ),
      ),
      StreamBuilder(
        stream: _members,
        builder: (context, found) {
          final others = [
            for (final m in found.data ?? const <PluginMember>[])
              if (!m.isOwn &&
                  !m.invited &&
                  '${m.user.name} ${m.user.id}'.toLowerCase().contains(_word))
                m,
          ];
          if (others.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Hier ist noch niemand.'),
            );
          }
          return Column(
            children: [
              for (final m in others.take(30))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: EmojiText(cleanName(m.user.name)),
                  subtitle: Text(m.user.id),
                  trailing: m.moderates
                      ? const Text('Aufsicht')
                      : TextButton(
                          key: Key('dating-keeper-${m.user.id}'),
                          onPressed: () => attempt(
                            context,
                            () => widget.host.setModerator(
                              widget.board.id,
                              m.user.id,
                              true,
                              canPassOn: true,
                            ),
                          ),
                          child: const Text('Aufsicht geben'),
                        ),
                ),
              if (others.length > 30)
                const Text('Es sind mehr. Such nach einem Namen.'),
            ],
          );
        },
      ),
    ],
  );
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
                cleanName(board.name),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                [
                  board.members == 1
                      ? '1 Mitglied'
                      : '${board.members} Mitglieder',
                  if (board.asked)
                    'Deine Anfrage läuft'
                  else if (board.access == BoardAccess.onRequest)
                    'Auf Anfrage',
                ].join(' · '),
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
  BoardOption _option = requestBoard;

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
        'Nimm eine Gegend, die groß genug ist: Es braucht viele Menschen, damit '
        'zwei zueinanderfinden.',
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
      AccessChoice(
        options: const [requestBoard, sealedBoard],
        value: _option,
        onChanged: (option) => setState(() => _option = option),
      ),
      const SizedBox(height: 6),
      Text(
        _option == requestBoard
            ? 'Ohne deine Zusage kommt niemand hinein. Die Aufsicht kannst du '
                  'mit anderen teilen. Lesen können nur Mitglieder.'
            : 'Jeder Fremde kann sofort beitreten und alle Profile lesen, die '
                  'danach erneuert werden.',
        style: TextStyle(color: context.skin.textMuted, fontSize: 13),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('dating-board-create'),
          onPressed: () {
            final name = _name.text.trim();
            if (name.isNotEmpty) {
              Navigator.of(context).pop((name, _option.access));
            }
          },
          child: const Text('Gründen'),
        ),
      ),
    ],
  );
}
