import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/vikunja.dart';
import 'store.dart';
import 'things.dart';

/// Aufgaben aus der eigenen Vikunja. Nur ihr Besitzer sieht sie, bis er sie auf
/// eine Liste der Familie setzt.
class VikunjaPage extends StatelessWidget {
  const VikunjaPage({super.key, required this.store, required this.list});

  final FamilyStore store;

  /// Wohin Übernommenes kommt.
  final String list;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Aus Vikunja übernehmen')),
    body: PageList(
      children: [
        ServiceGate(
          host: store.host,
          kind: ServiceKind.vikunja,
          builder: (context, services) =>
              _Tasks(store: store, list: list, services: services),
        ),
      ],
    ),
  );
}

class _Tasks extends StatefulWidget {
  const _Tasks({
    required this.store,
    required this.list,
    required this.services,
  });

  final FamilyStore store;
  final String list;
  final List<PluginService> services;

  @override
  State<_Tasks> createState() => _TasksState();
}

class _TasksState extends State<_Tasks> {
  late PluginService _service = widget.services.first;
  List<VikunjaProject> _projects = const [];
  VikunjaProject? _project;
  List<VikunjaTask>? _tasks;
  final _chosen = <int>{};
  bool _finish = false;
  bool _busy = false;

  Vikunja get _vikunja => Vikunja(vikunjaOver(widget.store.host, _service.id));

  bool get _mayFinish => _service.canWrite && (_project?.canWrite ?? false);

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  @override
  void didUpdateWidget(_Tasks old) {
    super.didUpdateWidget(old);
    final now = widget.services.where((s) => s.id == _service.id).firstOrNull;
    if (now != null) {
      _service = now;
    } else {
      _service = widget.services.first;
      _loadProjects();
    }
  }

  Future<void> _loadProjects() async {
    final service = _service;
    setState(() {
      _projects = const [];
      _project = null;
      _tasks = null;
    });
    await attempt(context, () async {
      final all = await _vikunja.projects();
      if (!mounted || service.id != _service.id) return;
      setState(
        () => _projects = [
          for (final one in all)
            if (one.title.isNotEmpty) one,
        ],
      );
    });
  }

  Future<void> _open(VikunjaProject? project) async {
    setState(() {
      _project = project;
      _tasks = null;
      _chosen.clear();
      _finish = false;
    });
    if (project == null) return;
    await attempt(context, () async {
      final tasks = await _vikunja.tasks(project: project.id);
      if (!mounted || _project?.id != project.id) return;
      setState(
        () => _tasks = [
          for (final task in tasks.reversed)
            if (!task.done) task,
        ],
      );
    });
  }

  Item _itemOf(VikunjaTask task) => Item(
    list: widget.list,
    title: String.fromCharCodes(task.title.runes.take(Item.maxTitle)),
    due: task.due == null || widget.store.isShop(widget.list)
        ? null
        : readVikunjaDue(task.due!).$1,
  );

  Future<void> _take() async {
    final some = [
      for (final task in _tasks!)
        if (_chosen.contains(task.id)) task,
    ];
    setState(() => _busy = true);
    final done = await attempt(context, () async {
      for (final task in some) {
        final item = _itemOf(task);
        if (widget.store.isShop(widget.list)) {
          // Ein Komma im Titel soll hier nicht trennen.
          await widget.store.add(
            widget.list,
            item.title.replaceAll(RegExp(r'[,;]\s*'), ' '),
          );
        } else {
          await widget.store.saveItem(item);
        }
        if (_finish) await _vikunja.setDone(task.id, true);
        if (!mounted) return;
        setState(() {
          _chosen.remove(task.id);
          if (_finish) _tasks!.remove(task);
        });
      }
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) return;
    showNote(
      context,
      some.length == 1 ? 'Übernommen' : '${some.length} übernommen',
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final store = widget.store;
    final tasks = _tasks;
    final name = store.lists[widget.list]?.name ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Notice(
          icon: Icons.visibility_outlined,
          text:
              'Diese Aufgaben siehst nur du. Was du übernimmst, steht danach '
              'für alle auf der Liste $name.',
        ),
        if (widget.services.length > 1) ...[
          const Heading('Vikunja'),
          Choices(
            values: widget.services,
            selected: (service) => service.id == _service.id,
            label: (service) => service.name,
            keyOf: (service) => Key('vikunja-${service.id}'),
            onTap: (service) {
              _service = service;
              _loadProjects();
            },
          ),
        ],
        const SizedBox(height: 14),
        Picker<VikunjaProject>(
          key: const Key('vikunja-project'),
          label: 'Projekt',
          values: _projects,
          value: _project,
          show: (project) => project.title,
          onChanged: _open,
        ),
        if (_project != null && tasks == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (tasks != null && tasks.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: EmptyHint(
              icon: Icons.checklist_outlined,
              text: 'In diesem Projekt ist nichts offen',
            ),
          ),
        for (final task in tasks ?? const <VikunjaTask>[])
          CheckboxListTile(
            key: Key('vikunja-task-${task.id}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _chosen.contains(task.id),
            onChanged: _busy
                ? null
                : (value) => setState(
                    () =>
                        value! ? _chosen.add(task.id) : _chosen.remove(task.id),
                  ),
            title: EmojiText(task.title),
            subtitle: switch ([
              if (task.due case final due?)
                'bis ${showDayNear(readVikunjaDue(due).$1, store.now)}',
            ]) {
              [] => null,
              final parts => Text(
                parts.join(' · '),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            },
          ),
        if (tasks != null && tasks.isNotEmpty) ...[
          const SizedBox(height: 8),
          if (_mayFinish)
            SwitchListTile(
              key: const Key('vikunja-finish'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Danach in Vikunja abhaken'),
              subtitle: const Text('Damit sie nicht an zwei Orten offen steht'),
              value: _finish,
              onChanged: (value) => setState(() => _finish = value),
            )
          else
            Text(
              'In Vikunja bleiben sie offen, dort darf Simul nur lesen.',
              style: TextStyle(color: skin.textMuted),
            ),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('vikunja-take'),
            onPressed: _busy || _chosen.isEmpty ? null : _take,
            child: Text(
              _chosen.isEmpty
                  ? 'Übernehmen'
                  : '${_chosen.length} auf die Liste $name',
            ),
          ),
        ],
      ],
    );
  }
}

/// Setzt eine Aufgabe der Familie in die eigene Vikunja.
Future<void> copyToVikunja(
  BuildContext context,
  FamilyStore store,
  Item item,
) async {
  final service = await writableService(
    context,
    store.host,
    ServiceKind.vikunja,
  );
  if (service == null || !context.mounted) return;
  final vikunja = Vikunja(vikunjaOver(store.host, service.id));
  var projects = const <VikunjaProject>[];
  final read = await attempt(context, () async {
    projects = [
      for (final one in await vikunja.projects())
        if (one.canWrite && one.title.isNotEmpty) one,
    ];
  });
  if (!read || !context.mounted) return;
  final project = await openSheet<VikunjaProject>(
    context,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading(
          'In welches Projekt?',
          hint: 'Dort gilt, wer das Projekt in Vikunja sieht.',
        ),
        for (final one in projects)
          Builder(
            builder: (context) => ListTile(
              key: Key('to-project-${one.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(one.title),
              onTap: () => Navigator.pop(context, one),
            ),
          ),
        if (projects.isEmpty)
          const Text('In Vikunja gibt es kein Projekt, das du ändern darfst.'),
      ],
    ),
  );
  if (project == null || !context.mounted) return;
  await attempt(
    context,
    () => vikunja.create(project.id, {
      'title': item.title,
      if (item.due case final due?)
        'due_date': vikunjaDue(due, null).toUtc().toIso8601String(),
    }),
    done: 'Steht in ${project.title}',
  );
}
