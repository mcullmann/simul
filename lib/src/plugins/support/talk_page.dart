import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'group_page.dart';
import 'info_page.dart';
import 'meet_page.dart';
import 'post.dart';
import 'post_page.dart';
import 'store.dart';

enum _View {
  posts('Beiträge'),
  meets('Treffen'),
  infos('Wissen');

  const _View(this.label);

  final String label;
}

/// Eine Gruppe: Beiträge, Treffen und was zum Nachschlagen bleibt.
class TalkPage extends StatefulWidget {
  TalkPage({super.key, required PluginHost host})
    : store = SupportStore.of(host);

  final SupportStore store;

  @override
  State<TalkPage> createState() => _TalkPageState();
}

class _TalkPageState extends State<TalkPage> {
  final _words = TextEditingController();
  _View _view = _View.posts;
  bool _searching = false;
  bool _waiting = false;

  SupportStore get _store => widget.store;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _write(PluginBoard group) async {
    if (!await ensureAlias(context, _store, group.id) || !mounted) return;
    await openPage<bool>(context, WritePost(store: _store, boardId: group.id));
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: supportBoardsView(_store, isStart: true),
    builder: (context) {
      final group = _store.group!;
      final (label, icon, onPressed) = switch (_view) {
        _View.posts => (
          'Schreiben',
          Icons.edit_outlined,
          _store.canWrite(group) ? () => _write(group) : null,
        ),
        _View.meets => (
          'Neues Treffen',
          Icons.event_outlined,
          _store.mayLead(group, _store.host.me.id)
              ? () => openPage<bool>(
                  context,
                  MeetEditor(store: _store, boardId: group.id),
                )
              : null,
        ),
        _View.infos => (
          'Neuer Eintrag',
          Icons.add,
          _store.mayLead(group, _store.host.me.id)
              ? () => openPage<bool>(
                  context,
                  InfoEditor(store: _store, boardId: group.id),
                )
              : null,
        ),
      };
      return WithAction(
        actionKey: Key(switch (_view) {
          _View.posts => 'post-new',
          _View.meets => 'meet-new',
          _View.infos => 'info-new',
        }),
        label: label,
        icon: icon,
        onPressed: onPressed,
        child: PageList(
          children: [
            ..._head(group),
            const SizedBox(height: 8),
            Segments(
              values: _View.values,
              selected: _view,
              label: (view) => view.label,
              keyOf: (view) => Key('view-${view.name}'),
              onSelected: (view) => setState(() => _view = view),
            ),
            const SizedBox(height: 12),
            ...switch (_view) {
              _View.posts => _posts(group),
              _View.meets => meetList(context, _store, group),
              _View.infos => infoList(context, _store, group),
            },
            const SizedBox(height: 8),
            TextButton(
              key: const Key('groups-all'),
              onPressed: () =>
                  openPage<void>(context, supportBoardsView(_store)),
              child: Text(
                _store.invitations.isEmpty
                    ? 'Andere Gruppen'
                    : 'Du hast eine Einladung',
              ),
            ),
          ],
        ),
      );
    },
  );

  List<Widget> _head(PluginBoard group) {
    final carer = Carer.of(group);
    final reports = _store.reports.where((r) => r.board.id == group.id).length;
    final asks = group.requests.length;
    final fresh = _store.newcomers(group.id);
    void open() =>
        openPage<void>(context, GroupPage(store: _store, boardId: group.id));
    final look = TextButton(onPressed: open, child: const Text('Ansehen'));
    return [
      if (_store.boards.length > 1) ...[
        Choices(
          values: _store.boards,
          selected: (board) => board.id == group.id,
          label: (board) => board.name,
          onTap: (board) => _store.show(board.id),
        ),
        const SizedBox(height: 8),
      ],
      ListTile(
        key: const Key('group-open'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(supportBoards.icon, color: context.skin.accent),
        title: Text(
          group.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          !Carer.isKnown(group)
              ? 'Angaben zur Gruppe werden geladen'
              : carer == null
              ? 'Diese Gruppe hat keinen Träger'
              : 'Begleitet von ${carer.org}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: open,
      ),
      if (reports > 0)
        Notice(
          icon: Icons.flag_outlined,
          text: reports == 1
              ? 'Eine Meldung wartet auf dich.'
              : '$reports Meldungen warten auf dich.',
          actions: [look],
        ),
      if (asks > 0)
        Notice(
          icon: Icons.person_add_outlined,
          text: asks == 1
              ? 'Jemand möchte in die Gruppe.'
              : '$asks Leute möchten in die Gruppe.',
          actions: [look],
        ),
      if (fresh > 0)
        Notice(
          key: const Key('newcomers'),
          icon: Icons.group_outlined,
          text:
              '${fresh == 1 ? 'Jemand Neues liest' : '$fresh Neue lesen'} seit '
              'Kurzem mit. Was vorher geschrieben wurde, sehen Neue nicht.',
          actions: [
            TextButton(
              key: const Key('newcomers-ok'),
              onPressed: () => _store.welcome(group.id),
              child: const Text('Verstanden'),
            ),
          ],
        ),
      if (!_store.canWrite(group))
        const Notice(
          strong: true,
          icon: Icons.public,
          text:
              'Diese Gruppe kann jeder mitlesen, auch ohne beizutreten. '
              'Schreiben ist hier deshalb abgeschaltet.',
        )
      else if (group.access == BoardAccess.sealed && Carer.isKnown(group))
        Notice(
          strong: true,
          icon: Icons.lock_open_outlined,
          text:
              'Jeder kann dieser Gruppe beitreten und dann mitlesen, ohne dass '
              'jemand zustimmt.${carer == null ? ' Niemand begleitet sie.' : ''} '
              'Schreib hier nichts, was dir schaden könnte.',
          actions: [
            if (group.canModerate)
              TextButton(
                key: const Key('group-require'),
                onPressed: () => attempt(
                  context,
                  () => _store.host.requireRequest(group.id),
                  done: 'Neue müssen jetzt anfragen.',
                ),
                child: const Text('Nur noch auf Anfrage'),
              ),
          ],
        ),
    ];
  }

  List<Widget> _posts(PluginBoard group) {
    final wanted = _words.text.trim().toLowerCase();
    final all = _store.posts(group.id);
    final waiting = _store.isCarer(group, _store.host.me.id)
        ? _store.waiting(group.id)
        : const <Entry<Post>>[];
    final onlyWaiting = _waiting && waiting.isNotEmpty;
    final seen = [
      for (final post in onlyWaiting ? waiting : all)
        if (!_store.isHidden(post)) post,
    ];
    final away = all.where(_store.isHidden).length;
    final posts = [
      for (final post in seen)
        if (wanted.isEmpty ||
            post.value.text.toLowerCase().contains(wanted) ||
            post.value.alias.toLowerCase().contains(wanted) ||
            _store
                .replies(post)
                .any((r) => r.value.text.toLowerCase().contains(wanted)))
          post,
    ];
    return [
      if (waiting.isNotEmpty || all.length > 5)
        Row(
          children: [
            Expanded(
              child: waiting.isEmpty
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        key: const Key('posts-waiting'),
                        label: Text('Noch ohne Antwort: ${waiting.length}'),
                        selected: onlyWaiting,
                        onSelected: (value) => setState(() => _waiting = value),
                      ),
                    ),
            ),
            if (all.length > 5)
              IconButton(
                key: const Key('posts-search'),
                tooltip: _searching ? 'Suche schließen' : 'Suchen',
                onPressed: () => setState(() {
                  _searching = !_searching;
                  _words.clear();
                }),
                icon: Icon(_searching ? Icons.close : Icons.search),
              ),
          ],
        ),
      if (_searching)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: const Key('posts-words'),
            controller: _words,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'In Beiträgen und Antworten suchen',
            ),
          ),
        ),
      for (final post in posts) PostTile(store: _store, entry: post),
      if (away > 0)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            away == 1
                ? '1 Beitrag zu einem ausgeblendeten Thema'
                : '$away Beiträge zu ausgeblendeten Themen',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.skin.textMuted),
          ),
        ),
      if (posts.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: _store.isLoading
              ? const Center(child: CircularProgressIndicator())
              : EmptyHint(
                  icon: Icons.forum_outlined,
                  text: wanted.isEmpty
                      ? 'Hier stehen die Beiträge der Gruppe'
                      : 'Dazu steht hier nichts',
                ),
        )
      else if (_store.hasOlder)
        TextButton(
          onPressed: _store.isLoading
              ? null
              : () => attempt(context, _store.loadOlder),
          child: const Text('Ältere laden'),
        ),
    ];
  }
}
