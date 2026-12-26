import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart' show dayFromCode;
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/vikunja.dart';
import 'parts.dart';
import 'pickers.dart';
import 'quick_add.dart';
import 'remote.dart';
import 'rule.dart';
import 'store.dart';
import 'task.dart';

void _search(BuildContext context, TaskStore store) =>
    unawaited(openPage<void>(context, SearchPage(store: store)));

IconButton _searchButton(BuildContext context, TaskStore store) => IconButton(
  key: const Key('task-search'),
  tooltip: 'Suchen',
  onPressed: () => _search(context, store),
  icon: const Icon(Icons.search),
);

/// Ob schon etwas zu zeigen ist, sonst dreht es sich.
bool _isEmptyStart(TaskStore store) =>
    !store.ready || !store.restored || store.tasks.isEmpty && store.isLoading;

const _wait = Padding(
  padding: EdgeInsets.symmetric(vertical: 48),
  child: Center(child: CircularProgressIndicator()),
);

class TodayPage extends StatefulWidget {
  const TodayPage({super.key, required this.store});

  final TaskStore store;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  final _focus = FocusNode();

  TaskStore get _store => widget.store;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Widget _lateToToday(BuildContext context) => TextButton(
    key: const Key('late-today'),
    onPressed: () => act(context, _store.lateToToday),
    child: const Text('Alle auf heute'),
  );

  @override
  Widget build(BuildContext context) => TaskFrame(
    store: _store,
    onNew: _focus.requestFocus,
    onSearch: () => _search(context, _store),
    bottom: QuickAdd(store: _store, focus: _focus, day: dayOf(_store.now)),
    builder: (context) {
      final (late, today) = (_store.late, _store.today);
      return RefreshIndicator(
        onRefresh: _store.refresh,
        child: PageList(
          children: [
            PageTitle('Heute', actions: [_searchButton(context, _store)]),
            RemoteState(store: _store),
            if (_isEmptyStart(_store))
              _wait
            else if (late.isEmpty && today.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: EmptyHint(
                  icon: Icons.today_outlined,
                  text: 'Für heute ist nichts offen',
                  detail:
                      'Unten schreibst du auf, was ansteht. Tag und Uhrzeit '
                      'versteht Simul im Satz.',
                ),
              ),
            if (late.isNotEmpty) ...[
              Heading(
                'Überfällig',
                trailing: hasLargeText(context) ? null : _lateToToday(context),
              ),
              if (hasLargeText(context))
                Align(
                  alignment: Alignment.centerLeft,
                  child: _lateToToday(context),
                ),
              for (final task in late)
                TaskRow(key: ValueKey(task.id), store: _store, task: task),
              if (today.isNotEmpty) const Heading('Heute'),
            ] else
              const SizedBox(height: 8),
            for (final task in today)
              TaskRow(
                key: ValueKey(task.id),
                store: _store,
                task: task,
                showDay: false,
              ),
          ],
        ),
      );
    },
  );
}

class UpcomingPage extends StatefulWidget {
  const UpcomingPage({super.key, required this.store});

  final TaskStore store;

  @override
  State<UpcomingPage> createState() => _UpcomingPageState();
}

class _UpcomingPageState extends State<UpcomingPage> {
  final _focus = FocusNode();

  TaskStore get _store => widget.store;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Die nächsten zwei Wochen nach Tagen, danach nach Monaten.
  String _group(DateTime day) {
    final now = _store.now;
    final ahead = daysBetween(now, day);
    if (ahead == 1) return 'Morgen';
    if (ahead < 14) return showDay(day, now: now);
    final year = day.year == now.year ? '' : ' ${day.year}';
    return '${monthNames[day.month - 1]}$year';
  }

  @override
  Widget build(BuildContext context) => TaskFrame(
    store: _store,
    onNew: _focus.requestFocus,
    onSearch: () => _search(context, _store),
    bottom: QuickAdd(
      store: _store,
      focus: _focus,
      day: addDays(dayOf(_store.now), 1),
    ),
    builder: (context) {
      final groups = <String, List<Task>>{};
      for (final task in _store.upcoming) {
        groups.putIfAbsent(_group(task.day!), () => []).add(task);
      }
      return RefreshIndicator(
        onRefresh: _store.refresh,
        child: PageList(
          children: [
            PageTitle('Demnächst', actions: [_searchButton(context, _store)]),
            RemoteState(store: _store),
            if (_isEmptyStart(_store))
              _wait
            else if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: EmptyHint(
                  icon: Icons.event_outlined,
                  text: 'Noch nichts geplant',
                  detail: 'Hier steht alles, was nach heute dran ist.',
                ),
              ),
            for (final MapEntry(:key, :value) in groups.entries) ...[
              Heading(key),
              for (final task in value)
                TaskRow(
                  key: ValueKey(task.id),
                  store: _store,
                  task: task,
                  showDay: daysBetween(_store.now, task.day!) >= 14,
                ),
            ],
          ],
        ),
      );
    },
  );
}

/// Alle Listen, erst die eigenen, dann die geteilten, dann die Projekte
/// angebundener Dienste.
class ListsPage extends StatefulWidget {
  const ListsPage({super.key, required this.store});

  final TaskStore store;

  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  final _focus = FocusNode();

  TaskStore get _store => widget.store;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _open(TaskList list) => unawaited(
    openPage<void>(context, ListPage(store: _store, listId: list.id)),
  );

  Future<void> _new() async {
    final name = await _askName(context, 'Neue Liste', 'Anlegen');
    if (name == null || !mounted) return;
    String? id;
    await attempt(context, () async => id = await _store.addList(name));
    if (id == null || !mounted) return;
    if (_store.list(id!) case final list?) _open(list);
  }

  Widget _row(TaskList list) {
    final count = _store.tasks
        .where((t) => t.isOpen && t.list.id == list.id)
        .length;
    return Padding(
      padding: EdgeInsets.only(left: 20.0 * list.depth),
      child: ListTile(
        key: Key('list-${list.name}'),
        contentPadding: const EdgeInsets.only(left: 10, right: 12),
        leading: Icon(listIcon(list), size: 22, color: context.skin.accent),
        title: EmojiText(
          list.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: count == 0
            ? null
            : Text(
                '$count',
                style: TextStyle(color: context.skin.textMuted, fontSize: 14),
              ),
        onTap: () => _open(list),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TaskFrame(
    store: _store,
    onNew: _focus.requestFocus,
    onSearch: () => _search(context, _store),
    bottom: QuickAdd(store: _store, focus: _focus),
    builder: (context) {
      final lists = _store.lists;
      final shared = [
        for (final list in lists)
          if (list.origin == Origin.shared) list,
      ];
      final trash = _store.trash.length;
      return RefreshIndicator(
        onRefresh: _store.refresh,
        child: PageList(
          children: [
            PageTitle(
              'Listen',
              actions: [
                IconButton(
                  key: const Key('list-new'),
                  tooltip: 'Neue Liste',
                  onPressed: _new,
                  icon: const Icon(Icons.add),
                ),
                _searchButton(context, _store),
              ],
            ),
            for (final board in _store.invitations)
              _Invitation(store: _store, board: board),
            RemoteState(store: _store),
            const SizedBox(height: 8),
            for (final list in lists)
              if (list.origin == Origin.own) _row(list),
            if (shared.isNotEmpty) ...[
              const Heading('Geteilt'),
              for (final list in shared) _row(list),
            ],
            for (final remote in _store.remotes) ...[
              Heading(
                remote.name,
                hint: remote.canWrite ? 'Vikunja' : 'Vikunja, nur zum Lesen',
              ),
              for (final list in remote.lists) _row(list),
              if (remote.lists.isEmpty && remote.isLoading) _wait,
            ],
            if (_store.restored && _store.remotes.isEmpty) ...[
              const SizedBox(height: 16),
              Panel(
                title: 'Deine Vikunja',
                hint:
                    'Zeigt deine Projekte neben den eigenen Listen. Die '
                    'Verbindung geht direkt von diesem Gerät zu deinem Server.',
                child: ServiceGate(
                  host: _store.host,
                  kind: ServiceKind.vikunja,
                  builder: (_, _) => const SizedBox.shrink(),
                ),
              ),
            ],
            if (trash > 0) ...[
              const SizedBox(height: 16),
              ListTile(
                key: const Key('trash'),
                contentPadding: const EdgeInsets.only(left: 10, right: 12),
                leading: Icon(
                  Icons.delete_outline,
                  size: 22,
                  color: context.skin.textMuted,
                ),
                title: const Text('Papierkorb'),
                trailing: Text(
                  '$trash',
                  style: TextStyle(color: context.skin.textMuted, fontSize: 14),
                ),
                onTap: () => openPage<void>(context, TrashPage(store: _store)),
              ),
            ],
          ],
        ),
      );
    },
  );
}

Future<String?> _askName(
  BuildContext context,
  String title,
  String action, [
  String initial = '',
]) => askText(
  context,
  title: title,
  action: action,
  label: 'Name',
  hint: 'Haushalt',
  initial: initial,
  maxLength: 60,
  lines: 1,
);

class _Invitation extends StatelessWidget {
  const _Invitation({required this.store, required this.board});

  final TaskStore store;
  final PluginBoard board;

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Einladung zu einer gemeinsamen Liste',
    hint:
        'Den Namen der Liste siehst du nach dem Annehmen. Die anderen sehen '
        'dann deinen Namen und was du dort einträgst.',
    child: Row(
      spacing: 12,
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () =>
                attempt(context, () => store.host.leaveBoard(board.id)),
            child: const Text('Ablehnen'),
          ),
        ),
        Expanded(
          child: FilledButton(
            key: const Key('invitation-accept'),
            onPressed: () =>
                attempt(context, () => store.host.joinBoard(board)),
            child: const Text('Annehmen'),
          ),
        ),
      ],
    ),
  );
}

/// Eine Liste mit Offenem in eigener Reihenfolge und Erledigtem darunter.
class ListPage extends StatefulWidget {
  const ListPage({super.key, required this.store, required this.listId});

  final TaskStore store;
  final String listId;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  final _focus = FocusNode();
  bool _showDone = false;

  TaskStore get _store => widget.store;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Setzt die Aufgabe an Stelle [from] vor die an Stelle [to] der alten Folge.
  Future<void> _place(List<Task> open, int from, int to) async {
    if (to == from || to == from + 1 || to < 0 || to > open.length) return;
    await attempt(
      context,
      () => _store.place(
        open[from],
        after: to == 0 ? null : open[to - 1],
        before: to == open.length ? null : open[to],
      ),
    );
  }

  Future<void> _rename(TaskList list) async {
    final name = await _askName(
      context,
      'Liste umbenennen',
      'Speichern',
      list.name,
    );
    if (name == null || !mounted) return;
    await attempt(context, () => _store.renameList(list, name));
  }

  Future<void> _drop(TaskList list) async {
    if (await act(context, () => _store.dropList(list)) && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _share(TaskList list) async {
    final sure = await confirm(
      context,
      title: '${list.name} teilen?',
      text:
          'Die Liste zieht in einen eigenen verschlüsselten Raum um. Alle, die du '
          'einlädst, lesen und ändern dann alles darin, auch die Notizen, und '
          'sehen, von wem es ist. Der Server erfährt, wer dabei ist, aber nicht, '
          'was darin steht.',
      action: 'Teilen',
    );
    if (!sure || !mounted) return;
    String? id;
    final done = await attempt(
      context,
      () async => id = await _store.share(list),
    );
    if (!done || !mounted) return;
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => InheritedTheme.captureAll(
            context,
            ListPage(store: _store, listId: id!),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final list = _store.list(widget.listId);
      if (list == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(
            child: EmptyHint(
              icon: Icons.checklist_outlined,
              text: 'Diese Liste gibt es nicht mehr',
            ),
          ),
        );
      }
      final own = list.origin == Origin.own && !list.isInbox;
      final shared = list.origin == Origin.shared;
      return Scaffold(
        appBar: AppBar(
          title: EmojiText(list.name),
          actions: [
            if (shared)
              IconButton(
                key: const Key('list-members'),
                tooltip: 'Wer dabei ist',
                onPressed: () => openPage<void>(
                  context,
                  MembersPage(store: _store, listId: list.id),
                ),
                icon: const Icon(Icons.group_outlined),
              ),
            if (own || shared)
              PopupMenuButton<VoidCallback>(
                key: const Key('list-menu'),
                tooltip: 'Mehr',
                onSelected: (run) => run(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('list-rename'),
                    value: () => _rename(list),
                    child: const MenuLine(Icons.edit_outlined, 'Umbenennen'),
                  ),
                  if (own)
                    PopupMenuItem(
                      key: const Key('list-share'),
                      value: () => _share(list),
                      child: const MenuLine(
                        Icons.person_add_alt_outlined,
                        'Teilen',
                      ),
                    ),
                  if (own)
                    PopupMenuItem(
                      key: const Key('list-drop'),
                      value: () => _drop(list),
                      child: const MenuLine(
                        Icons.delete_outline,
                        'Liste löschen',
                      ),
                    ),
                ],
              ),
          ],
        ),
        body: TaskFrame(
          store: _store,
          onNew: _focus.requestFocus,
          onSearch: () => _search(context, _store),
          bottom: list.canWrite
              ? QuickAdd(store: _store, focus: _focus, list: list)
              : null,
          builder: (context) => _body(context, list),
        ),
      );
    },
  );

  Widget _body(BuildContext context, TaskList list) {
    final open = _store.open(list);
    final done = _store.doneIn(list);
    final sorts = !list.isRemote;
    Widget row(int i) => TaskRow(
      key: ValueKey(open[i].id),
      store: _store,
      task: open[i],
      showList: false,
      menu: [
        if (sorts && i > 0)
          (Icons.arrow_upward, 'Nach oben', () => _place(open, i, i - 1)),
        if (sorts && i < open.length - 1)
          (Icons.arrow_downward, 'Nach unten', () => _place(open, i, i + 2)),
      ],
      handle: !sorts
          ? null
          : ReorderableDragStartListener(
              index: i,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    Icons.drag_indicator,
                    size: 18,
                    color: context.skin.textMuted.withValues(alpha: .6),
                    semanticLabel: 'Ziehen zum Sortieren',
                  ),
                ),
              ),
            ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final side = EdgeInsets.symmetric(
          horizontal: sideMargin(box.maxWidth, 680),
        );
        return RefreshIndicator(
          onRefresh: _store.refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: side.copyWith(top: 8),
                sliver: SliverToBoxAdapter(child: RemoteState(store: _store)),
              ),
              if (open.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: _isEmptyStart(_store)
                        ? _wait
                        : EmptyHint(
                            icon: Icons.checklist_outlined,
                            text: 'Nichts offen',
                            // Ältere Einträge schickt erst jemand, der schon
                            // dabei war, neu verschlüsselt nach.
                            detail: done.isEmpty && _store.isGuest(list)
                                ? 'Bist du neu dabei? Was vorher eingetragen '
                                      'wurde, erscheint nach etwa einer Minute, '
                                      'sobald bei einem anderen Mitglied Simul '
                                      'läuft.'
                                : null,
                          ),
                  ),
                ),
              SliverPadding(
                padding: side,
                sliver: SliverReorderableList(
                  itemCount: open.length,
                  onReorderItem: (from, to) =>
                      _place(open, from, to > from ? to + 1 : to),
                  proxyDecorator: (child, _, _) => Material(
                    color: context.skin.surfaceRaised,
                    borderRadius: BorderRadius.circular(
                      context.skin.controlRadius,
                    ),
                    child: child,
                  ),
                  itemBuilder: (_, i) => row(i),
                ),
              ),
              SliverPadding(
                padding: side.copyWith(bottom: 32),
                sliver: SliverList.list(
                  children: [
                    if (done.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key('show-done'),
                          onPressed: () =>
                              setState(() => _showDone = !_showDone),
                          icon: Icon(
                            _showDone ? Icons.expand_less : Icons.expand_more,
                          ),
                          label: Text('Erledigt (${done.length})'),
                        ),
                      ),
                    if (_showDone)
                      for (final task in done.take(200))
                        TaskRow(
                          key: ValueKey(task.id),
                          store: _store,
                          task: task,
                          showList: false,
                        ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.store});

  final TaskStore store;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _toggle(String tag) {
    final words = _text.text.split(' ').where((w) => w.isNotEmpty).toList();
    if (!words.remove('#$tag')) words.add('#$tag');
    setState(() => _text.text = words.join(' '));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Aufgaben suchen')),
    body: TaskFrame(
      store: widget.store,
      builder: (context) {
        final store = widget.store;
        final found = store.search(_text.text);
        final tags = store.tags.take(12);
        final words = _text.text.split(' ');
        return PageList(
          children: [
            TextField(
              key: const Key('search-text'),
              controller: _text,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Titel, Notiz, Liste oder #schlagwort',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _text.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Leeren',
                        onPressed: () => setState(_text.clear),
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Choices(
                values: tags,
                selected: (tag) => words.contains('#$tag'),
                label: (tag) => '#$tag',
                onTap: _toggle,
              ),
            ],
            const SizedBox(height: 12),
            for (final task in found.take(200))
              TaskRow(key: ValueKey(task.id), store: store, task: task),
            if (found.isEmpty && _text.text.trim().isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.search_off,
                  text: 'Nichts gefunden',
                ),
              ),
          ],
        );
      },
    ),
  );
}

class TrashPage extends StatelessWidget {
  const TrashPage({super.key, required this.store});

  final TaskStore store;

  Future<void> _empty(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Papierkorb leeren?',
      text:
          '${store.trash.length} Aufgaben verschwinden endgültig, auf allen '
          'Geräten. Das lässt sich nicht zurücknehmen.',
      action: 'Leeren',
    );
    if (sure && context.mounted) await attempt(context, store.emptyTrash);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final trash = store.trash;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Papierkorb'),
          actions: [
            if (trash.isNotEmpty)
              TextButton(
                key: const Key('trash-empty'),
                onPressed: () => _empty(context),
                child: const Text('Leeren'),
              ),
          ],
        ),
        body: PageList(
          children: [
            Text(
              'Gelöschtes bleibt ${trashLife.inDays} Tage. Was du in Vikunja '
              'löschst, liegt dort im Papierkorb.',
              style: TextStyle(color: context.skin.textMuted),
            ),
            const SizedBox(height: 8),
            for (final task in trash)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: EmojiText(task.title),
                subtitle: Text(
                  'Gelöscht ${showAgo(task.gone!, now: store.now)}',
                ),
                trailing: TextButton(
                  key: Key('restore-${task.title}'),
                  onPressed: () =>
                      attempt(context, () => store.restoreTask(task)),
                  child: const Text('Zurückholen'),
                ),
              ),
          ],
        ),
      );
    },
  );
}

final _matrixId = RegExp(r'^@[^\s:]+:[^\s:]+(:\d+)?$');

class MembersPage extends StatelessWidget {
  const MembersPage({super.key, required this.store, required this.listId});

  final TaskStore store;
  final String listId;

  Future<void> _invite(BuildContext context, TaskList list) async {
    final user = await askText(
      context,
      title: 'Jemanden einladen',
      action: 'Einladen',
      label: 'Matrix-ID',
      hint: '@name:server.de',
      note:
          'Wer dabei ist, liest und ändert alles in dieser Liste. Älteres '
          'erscheint nach etwa einer Minute.',
      maxLength: 255,
      lines: 1,
      valid: _matrixId.hasMatch,
    );
    if (user == null || !context.mounted) return;
    var excluded = false;
    var sent = await attempt(context, () async {
      try {
        await store.invite(list, user);
      } on ExcludedException {
        excluded = true;
      }
    });
    if (excluded && context.mounted) {
      final pardon = await confirm(
        context,
        title: 'Wieder einladen?',
        text:
            '$user wurde aus dieser Liste ausgeschlossen. Mit der Einladung '
            'endet das.',
        action: 'Wieder einladen',
      );
      if (!pardon || !context.mounted) return;
      sent = await attempt(
        context,
        () => store.invite(list, user, pardon: true),
      );
    }
    if (sent && context.mounted) showNote(context, 'Eingeladen: $user');
  }

  Future<void> _exclude(
    BuildContext context,
    TaskList list,
    PluginMember member,
  ) async {
    final name = shortName(member.user);
    final sure = await confirm(
      context,
      title: '$name ausschließen?',
      text:
          'Die Person liest ab jetzt nicht mehr mit. Was sie schon gelesen hat, '
          'bleibt auf ihrem Gerät. Zurück kommt sie nur mit einer neuen '
          'Einladung.',
      action: 'Ausschließen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => store.exclude(list, member.user.id));
    }
  }

  Future<void> _leave(BuildContext context, TaskList list) async {
    final heirs = store.heirs(list);
    final alone = store.members(list).every((m) => m.isOwn || m.invited);
    if (heirs.isNotEmpty) {
      final heir = await openSheet<PluginMember>(context, _heirs(heirs));
      if (heir == null || !context.mounted) return;
      if (!await attempt(context, () => store.handOver(list, heir.user.id))) {
        if (!context.mounted) return;
        final anyway = await confirm(
          context,
          title: 'Ohne Aufsicht verlassen?',
          text:
              'Die Aufsicht ließ sich nicht weitergeben. Ohne sie kann danach '
              'niemand mehr jemanden einladen oder ausschließen.',
          action: 'Trotzdem verlassen',
        );
        if (!anyway) return;
      }
    } else {
      final sure = await confirm(
        context,
        title: '${list.name} verlassen?',
        text: alone
            ? 'Außer dir ist niemand dabei. Danach kommt niemand mehr an diese '
                  'Liste heran, auch du nicht.'
            : 'Du kommst nur mit einer neuen Einladung zurück. Was du '
                  'eingetragen hast, bleibt für die anderen stehen.',
        action: 'Verlassen',
      );
      if (!sure) return;
    }
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => store.leave(list))) {
      navigator
        ..pop()
        ..pop();
    }
  }

  Widget _heirs(List<PluginMember> heirs) => Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Wer übernimmt die Aufsicht?'),
        const Text(
          'Sonst kann danach niemand mehr jemanden einladen oder ausschließen. '
          'Mit der Auswahl verlässt du die Liste und kommst nur mit einer neuen '
          'Einladung zurück. Was du eingetragen hast, bleibt für die anderen '
          'stehen.',
        ),
        const SizedBox(height: 8),
        for (final heir in heirs)
          ListTile(
            key: Key('heir-${heir.user.id}'),
            contentPadding: EdgeInsets.zero,
            leading: store.host.avatar(heir.user, size: 36),
            title: Text(shortName(heir.user)),
            subtitle: Text(heir.user.id),
            onTap: () => Navigator.pop(context, heir),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final list = store.list(listId);
      if (list == null) return Scaffold(appBar: AppBar());
      final members = store.members(list);
      final leads = store.moderates(list.place);
      return Scaffold(
        appBar: AppBar(title: const Text('Wer dabei ist')),
        body: PageList(
          children: [
            for (final member in members)
              ListTile(
                key: Key('member-${member.user.id}'),
                contentPadding: EdgeInsets.zero,
                leading: store.host.avatar(member.user, size: 40),
                title: Text(member.isOwn ? 'Du' : shortName(member.user)),
                subtitle: Text(
                  [
                    member.user.id,
                    if (member.invited) 'Eingeladen',
                    if (member.moderates) 'Aufsicht',
                  ].join(' · '),
                ),
                trailing: leads && !member.isOwn
                    ? IconButton(
                        tooltip: 'Ausschließen',
                        onPressed: () => _exclude(context, list, member),
                        icon: const Icon(Icons.person_off_outlined),
                      )
                    : null,
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (leads)
                  FilledButton(
                    key: const Key('member-invite'),
                    onPressed: () => _invite(context, list),
                    child: const Text('Jemanden einladen'),
                  ),
                TextButton(
                  key: const Key('list-leave'),
                  onPressed: () => _leave(context, list),
                  child: const Text('Liste verlassen'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// Sagt, wie es um angebundene Dienste steht, sobald es etwas zu sagen gibt.
class RemoteState extends StatelessWidget {
  const RemoteState({super.key, required this.store});

  final TaskStore store;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final remote in store.remotes) ...[
        if (remote.problems case final problems when problems.isNotEmpty)
          Notice(
            icon: Icons.sync_problem_outlined,
            text: problems.length == 1
                ? 'Eine Änderung in ${remote.name} braucht deine Entscheidung.'
                : '${problems.length} Änderungen in ${remote.name} brauchen '
                      'deine Entscheidung.',
            actions: [
              TextButton(
                key: const Key('problems'),
                onPressed: () => openSheet<void>(
                  context,
                  ProblemsSheet(store: store, remote: remote),
                ),
                child: const Text('Ansehen'),
              ),
            ],
          ),
        if (remote.fault case final fault?) _fault(context, remote, fault),
      ],
      for (final orphan in store.orphans)
        Notice(
          icon: Icons.link_off,
          text:
              '${orphan.name.isEmpty ? 'Vikunja' : orphan.name} ist nicht mehr '
              'freigegeben. ${orphan.count == 1 ? 'Eine Änderung wurde' : '${orphan.count} Änderungen wurden'} '
              'nicht mehr gesendet. Simul hebt das bis '
              '${showDay(orphan.until, now: store.now)} auf, falls du den Zugang '
              'wieder freigibst.',
          actions: [
            TextButton(
              key: const Key('orphan-drop'),
              onPressed: () => _dropOrphan(context, orphan),
              child: const Text('Verwerfen'),
            ),
          ],
        ),
    ],
  );

  Future<void> _dropOrphan(BuildContext context, Orphan orphan) async {
    final sure = await confirm(
      context,
      title: 'Ungesendetes verwerfen?',
      text: 'Es ist nur auf diesem Gerät und lässt sich nicht zurückholen.',
      action: 'Verwerfen',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () => store.dropOrphan(orphan));
  }

  Widget _fault(BuildContext context, RemoteTasks remote, VikunjaFault fault) {
    final waiting = switch (remote.waiting) {
      0 => '',
      1 => ' Eine Änderung wartet.',
      final n => ' $n Änderungen warten.',
    };
    final since = switch (remote.loadedAt) {
      final at? => ' Stand: ${showWhen(at, store.now)}.',
      null => '',
    };
    if (fault.trouble.passes) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Row(
          spacing: 8,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 18,
              color: context.skin.textMuted,
            ),
            Expanded(
              child: Text(
                '${remote.name} ist gerade nicht erreichbar.$since$waiting',
                key: const Key('remote-offline'),
                style: TextStyle(color: context.skin.textMuted, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    if (fault.trouble == VikunjaTrouble.partial) {
      return Notice(
        icon: Icons.unfold_less,
        text: '${remote.name}: ${fault.message}',
      );
    }
    return Notice(
      icon: Icons.key_off_outlined,
      text:
          '${remote.name}: ${fault.message}$waiting'
          '${fault.trouble == VikunjaTrouble.signedOut ? ' Erneuern kannst du '
                    'den Zugang in den Einstellungen unter „Externe Dienste“.' : ''}',
      actions: [
        TextButton(
          key: const Key('remote-again'),
          onPressed: remote.refresh,
          child: const Text('Noch einmal versuchen'),
        ),
      ],
    );
  }
}

/// Änderungen, die ohne Entscheidung nicht weiterkommen.
class ProblemsSheet extends StatelessWidget {
  const ProblemsSheet({super.key, required this.store, required this.remote});

  final TaskStore store;
  final RemoteTasks remote;

  static const _names = {
    F.title: 'Titel',
    F.note: 'Notiz',
    F.day: 'Tag',
    F.minutes: 'Uhrzeit',
    F.remind: 'Erinnerung',
    F.priority: 'Priorität',
    F.tags: 'Schlagwörter',
    F.rule: 'Wiederholung',
    F.list: 'Liste',
    F.done: 'Erledigt',
  };

  String _show(String key, Object? value) {
    final fields = <String, Object?>{key: value};
    final text = switch (key) {
      F.title || F.note => '${value ?? ''}'.trim(),
      F.day => switch (dayFromCode('${value ?? ''}')) {
        final day? => showDayNear(day, store.now),
        null => '',
      },
      F.minutes => switch (fields.whole(key)) {
        final minutes? => '${showMinutes(minutes)} Uhr',
        null => '',
      },
      F.remind => switch (fields.whole(key)) {
        final before? => remindLabel(before, timed: true),
        null => '',
      },
      F.priority => priorityNames[fields.whole(key, max: 5) ?? 0],
      F.tags => fields.texts(key, max: 50, length: 40).join(', '),
      F.rule => Rule.of(value)?.label ?? '',
      F.list =>
        remote.lists.where((l) => l.key == '$value').firstOrNull?.name ?? '',
      F.done => value == null ? 'offen' : 'erledigt',
      _ => '$value',
    };
    return text.isEmpty ? 'nichts' : text;
  }

  Widget _compare(BuildContext context, (String, Object?, Object?) part) {
    final (key, mine, theirs) = part;
    Widget line(String who, Object? value) => Text(
      '$who: ${_show(key, value)}',
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _names[key]!,
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
          line('Bei dir', mine),
          line('In Vikunja', theirs),
        ],
      ),
    );
  }

  String _what(Op op) => switch (op.kind) {
    OpKind.create => 'Neue Aufgabe',
    OpKind.trash => 'Löschen',
    OpKind.restore => 'Zurückholen',
    OpKind.change =>
      'Geändert: ${op.set.keys.map((k) => _names[k]).nonNulls.join(', ')}',
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Offene Entscheidungen'),
        if (remote.problems.isEmpty) const Text('Alles ist geklärt.'),
        for (final op in remote.problems)
          Panel(
            title: op.title,
            hint: '${_what(op)}. ${op.problem}.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final part in remote.differences(op))
                  if (_names.containsKey(part.$1)) _compare(context, part),
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('problem-discard'),
                        onPressed: () => remote.discard(op),
                        child: Text(
                          op.conflict ? 'Vikunja behalten' : 'Verwerfen',
                        ),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        key: const Key('problem-insist'),
                        onPressed: () => remote.insist(op),
                        child: Text(
                          op.conflict ? 'Meine senden' : 'Noch einmal',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
