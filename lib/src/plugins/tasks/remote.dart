import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart' show dayCode;
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/vikunja.dart';
import 'rule.dart';
import 'task.dart';

const _daySeconds = 24 * 60 * 60;

/// Wie Vikunja [rule] ausdrückt: Sekunden und Art. `null`: gar nicht.
(int, int)? vikunjaRepeat(Rule? rule, DateTime? day) {
  if (rule == null) return (0, 0);
  if (rule.nth != null) return null;
  final sameDay =
      rule.weekdays.isEmpty ||
      rule.weekdays.length == 1 && rule.weekdays.first == day?.weekday;
  return switch (rule.unit) {
    Unit.day => (rule.every * _daySeconds, rule.afterDone ? 2 : 0),
    Unit.week when sameDay => (
      rule.every * 7 * _daySeconds,
      rule.afterDone ? 2 : 0,
    ),
    Unit.month
        when rule.every == 1 &&
            !rule.afterDone &&
            // Vikunja merkt sich den 31. nicht, danach bliebe es beim 28.
            (rule.monthDay == null ||
                rule.monthDay == day?.day && rule.monthDay! <= 28) =>
      (0, 1),
    _ => null,
  };
}

/// Liest eine Wiederholung. Was Simul nicht ausdrücken kann, kommt als Text.
(Rule?, String?) readVikunjaRepeat(VikunjaTask task) {
  final (after, mode) = (task.repeatAfter, task.repeatMode);
  if (mode == 1) return (const Rule(Unit.month), null);
  if (after <= 0) return (null, null);
  if (mode != 0 && mode != 2) return (null, 'Wiederholt sich');
  final days = after ~/ _daySeconds;
  if (after % _daySeconds != 0 || days > 999) {
    return (null, 'Alle ${(after / 3600).ceil()} Stunden');
  }
  final done = mode == 2;
  return (
    days % 7 == 0
        ? Rule(Unit.week, every: days ~/ 7, afterDone: done)
        : Rule(Unit.day, every: days, afterDone: done),
    null,
  );
}

/// Der Text einer Beschreibung. Ihn zu lesen kostet Zeit, deshalb nur einmal.
({String text, bool styled}) _noteOf(VikunjaTask task) => _notes[task] ??= (
  text: htmlToText(task.html),
  styled: isStyledHtml(task.html),
);
final _notes = Expando<({String text, bool styled})>();

/// Eine Aufgabe aus Vikunja in den Angaben von Simul.
Fields fieldsOf(VikunjaTask task) {
  final (day, minutes) = switch (task.due) {
    final due? => readVikunjaDue(due),
    null => (null, null),
  };
  final due = day == null ? null : timeOn(day, minutes ?? 9 * 60);
  final first = switch (task.reminders.firstOrNull?['reminder']) {
    final String text => DateTime.tryParse(text)?.toLocal(),
    _ => null,
  };
  final before = due == null || first == null
      ? null
      : due.difference(first).inMinutes;
  final note = _noteOf(task).text;
  return {
    F.title: task.title,
    if (note.isNotEmpty) F.note: note,
    if (day != null) F.day: dayCode(day),
    F.minutes: ?minutes,
    if (before != null && before >= 0) F.remind: before,
    if (task.priority > 0) F.priority: task.priority,
    if (task.labels.isNotEmpty) F.tags: task.labels.values.toList()..sort(),
    F.rule: ?readVikunjaRepeat(task).$1?.toJson(),
    F.parent: ?task.parent?.toString(),
    F.list: '${task.project}',
    F.order: task.id,
    if (task.done)
      F.done: (task.doneAt ?? DateTime(2000)).millisecondsSinceEpoch,
  };
}

/// Ob zwei Angaben dasselbe sagen. Beim Erledigen zählt nur, ob.
bool sameField(String name, Object? a, Object? b) {
  if (name == F.done || name == F.gone) return (a == null) == (b == null);
  if (name == F.tags) {
    Set<String> set(Object? tags) => {
      for (final tag in tags as List<dynamic>? ?? const [])
        '$tag'.toLowerCase(),
    };
    final (x, y) = (set(a), set(b));
    return x.length == y.length && x.containsAll(y);
  }
  Object? plain(Object? v) =>
      v == '' || v == 0 && name == F.priority ? null : v;
  return jsonEncode(plain(a)) == jsonEncode(plain(b));
}

enum OpKind { create, change, trash, restore }

/// Eine Änderung auf dem Weg zu Vikunja. Sie nennt nur, was sich ändern soll und
/// was vorher dastand.
class Op {
  Op({
    required this.kind,
    required this.key,
    required this.title,
    this.project = 0,
    Fields? set,
    Fields? base,
    this.force = false,
    this.after = 0,
    this.sent = false,
    this.problem,
    this.conflict = false,
  }) : set = set ?? {},
       base = base ?? {};

  static Op? of(Map<dynamic, dynamic> json) {
    final kind = json.pick('kind', OpKind.values);
    if (kind == null) return null;
    final problem = json.text('problem', 300);
    return Op(
      kind: kind,
      key: json.text('key', 40),
      title: json.text('title', Task.maxTitle),
      project: json.whole('project') ?? 0,
      set: {...json.child('set').cast<String, Object?>()},
      base: {...json.child('base').cast<String, Object?>()},
      force: json.flag('force'),
      after: json.whole('after') ?? 0,
      sent: json.flag('sent'),
      problem: problem.isEmpty ? null : problem,
      conflict: json.flag('conflict'),
    );
  }

  final OpKind kind;

  /// Kennung der Aufgabe. Beginnt mit `n`, solange der Server keine vergab.
  String key;
  String title;
  int project;
  final Fields set;
  final Fields base;

  /// Gilt auch, wenn sich am Server inzwischen etwas geändert hat.
  bool force;

  /// Beim Anlegen: die höchste Kennung, die es vorher gab.
  int after;

  /// Schon einmal abgeschickt, die Antwort fehlt.
  bool sent;

  /// Warum es ohne Entscheidung nicht weitergeht.
  String? problem;
  bool conflict;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'key': key,
    'title': title,
    'project': project,
    'set': set,
    'base': base,
    if (force) 'force': true,
    'after': after,
    if (sent) 'sent': true,
    'problem': ?problem,
    if (conflict) 'conflict': true,
  };
}

/// Ungesendetes eines Dienstes, der nicht mehr freigegeben ist.
typedef Orphan = ({String id, String name, int count, DateTime until});

/// Eine angebundene Vikunja: der letzte bekannte Stand, darüber die eigenen
/// Änderungen, die noch unterwegs sind.
class RemoteTasks {
  RemoteTasks({
    required this.id,
    required this.name,
    required this.canWrite,
    required this._host,
    required VikunjaSend send,
    required this._onChange,
    DateTime Function()? clock,
  }) : _api = Vikunja(send),
       _clock = clock ?? DateTime.now;

  final String id;
  String name;
  bool canWrite;
  final PluginHost _host;
  final Vikunja _api;
  final void Function() _onChange;
  final DateTime Function() _clock;

  Map<int, VikunjaProject> _projects = {};
  Map<int, VikunjaTask> _tasks = {};
  final ops = <Op>[];
  final _names = <String, String>{};
  Op? _sending;
  Future<void> _work = Future.value();
  Timer? _retry;
  int _failures = 0;
  bool _closed = false;

  bool _isPartial = false;

  /// Warum es gerade nicht weitergeht.
  VikunjaFault? fault;

  /// Wann der Stand zuletzt geholt wurde.
  DateTime? loadedAt;
  bool isLoading = false;

  static String fileOf(String id) => 'vikunja.$id';
  String get _file => fileOf(id);

  /// So lange bleibt Ungesendetes, wenn der Zugang fehlt.
  static const keptFor = Duration(days: 7);

  /// Ob für einen Dienst, der nicht mehr da ist, noch etwas wartet. Nach einer
  /// Woche ohne ihn nicht mehr.
  static Future<bool> isWaiting(
    PluginHost host,
    String id,
    DateTime now,
  ) async {
    final json = await host.read(fileOf(id));
    if (json is! Map<dynamic, dynamic>) return false;
    final missing = json.time('missing');
    return json.maps('ops').isNotEmpty &&
        (missing == null || now.difference(missing) < keptFor);
  }

  /// Behält von einem Dienst, der fehlt, nur das Ungesendete, merkt sich, seit
  /// wann, und liefert, was dort wartet.
  static Future<Orphan> orphan(PluginHost host, String id, DateTime now) async {
    final json = await host.read(fileOf(id));
    final all = json is Map<dynamic, dynamic> ? json : const {};
    final missing = all.time('missing');
    if (missing == null) {
      await host.write(fileOf(id), {
        'name': all['name'],
        'ops': all['ops'],
        'missing': now.millisecondsSinceEpoch,
      });
    }
    return (
      id: id,
      name: all.text('name', 60),
      count: all.maps('ops', max: 10000).length,
      until: (missing ?? now).add(keptFor),
    );
  }

  /// Ob der Stand auf dem Gerät gelesen ist. Vorher darf ihn nichts ersetzen.
  bool _isRead = false;

  bool get isRead => _isRead;

  Future<void> restore() async {
    final Object? json;
    try {
      json = await _host.read(_file);
    } on PluginException {
      // Der nächste Abruf versucht es wieder.
      return;
    }
    _isRead = true;
    if (json is Map<dynamic, dynamic>) {
      _projects = {
        for (final p
            in json.maps('projects', max: 10000).map(VikunjaProject.of))
          ?p?.id: ?p,
      };
      _tasks = {
        for (final t in json.maps('tasks', max: 10000).map(VikunjaTask.of))
          ?t?.id: ?t,
      };
      // Älter als alles, was seit dem Start dazukam.
      ops.insertAll(0, [
        for (final o in json.maps('ops', max: 10000)) ?Op.of(o),
      ]);
      loadedAt = json.time('at');
    }
    _changed();
  }

  bool _isForgotten = false;

  Future<void> _save() async {
    if (_isForgotten) return;
    await _host.write(_file, {
      'name': name,
      'projects': [for (final p in _projects.values) p.toJson()],
      'tasks': [for (final t in _tasks.values) t.toJson()],
      'ops': [for (final op in ops) op.toJson()],
      'at': ?loadedAt?.millisecondsSinceEpoch,
    });
  }

  Future<void> _keep() async {
    if (!_isRead) return;
    try {
      await _save();
    } on PluginException {
      // Der Stand kommt beim nächsten Abruf wieder.
    }
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }

  /// Entfernt den Stand und alle wartenden Änderungen sofort vom Gerät, auch
  /// wenn gerade noch eine Anfrage läuft.
  Future<void> forget() async {
    close();
    _isForgotten = true;
    ops.clear();
    await _host.write(_file, null);
  }

  /// Hört auf, weil der Zugang fehlt. Ungesendetes bleibt vorerst liegen.
  Future<void> retire() async {
    close();
    await _work;
    if (ops.isEmpty) await _host.write(_file, null);
  }

  void _changed() {
    _seen = null;
    if (!_closed) _onChange();
  }

  void update(String name, {required bool canWrite}) {
    this.name = name;
    this.canWrite = canWrite;
    _changed();
  }

  // Was zu sehen ist.

  ({List<TaskList> lists, List<Task> tasks})? _seen;

  List<TaskList> get lists => _read().lists;
  List<Task> get tasks => _read().tasks;

  /// Die heutige Kennung einer Aufgabe, die hier angelegt wurde.
  String keyNow(String key) => _names[key] ?? key;

  ({List<TaskList> lists, List<Task> tasks}) _read() =>
      _seen ??= (lists: _readLists(), tasks: _readTasks());

  String listId(Object project) => 'v:$id:$project';
  String taskId(String key) => 'v:$id:$key';

  List<TaskList> _readLists() {
    final children = <int?, List<VikunjaProject>>{};
    for (final project in _projects.values) {
      final parent = _projects.containsKey(project.parent)
          ? project.parent
          : null;
      children.putIfAbsent(parent, () => []).add(project);
    }
    final found = <TaskList>[];
    final seen = <int>{};
    void walk(int? parent, int depth) {
      final below = children[parent] ?? const [];
      for (final project in [...below]..sort(_byPosition)) {
        if (!seen.add(project.id)) continue;
        found.add(
          TaskList(
            id: listId(project.id),
            key: '${project.id}',
            name: project.title,
            origin: Origin.vikunja,
            place: id,
            depth: min(depth, 5),
            order: found.length.toDouble(),
            canWrite: canWrite && project.canWrite,
          ),
        );
        walk(project.id, depth + 1);
      }
    }

    walk(null, 0);
    return found;
  }

  static int _byPosition(VikunjaProject a, VikunjaProject b) {
    final byPlace = a.position.compareTo(b.position);
    return byPlace != 0 ? byPlace : a.id.compareTo(b.id);
  }

  List<Task> _readTasks() {
    final lists = {for (final list in _readLists()) list.key: list};
    final fields = <String, Fields>{
      for (final task in _tasks.values) '${task.id}': fieldsOf(task),
    };
    final waiting = <String>{};
    for (final op in ops) {
      if (op.problem == null) waiting.add(op.key);
      switch (op.kind) {
        case OpKind.create:
          fields[op.key] = {
            ...op.set,
            F.list: '${op.project}',
            F.order: (1 << 40) + ops.indexOf(op),
          };
        case OpKind.change:
          fields[op.key]?.addAll(op.set);
        case OpKind.trash:
          fields[op.key]?[F.gone] = _clock().millisecondsSinceEpoch;
        case OpKind.restore:
          fields[op.key]?.remove(F.gone);
      }
    }
    return [
      for (final MapEntry(:key, :value) in fields.entries)
        if (lists[value[F.list]] case final list?)
          Task(
            id: taskId(key),
            key: key,
            list: list,
            fields: value,
            waiting: waiting.contains(key),
            assigned: _tasks[int.tryParse(key)]?.assignees ?? const [],
            otherRule: switch (_tasks[int.tryParse(key)]) {
              final task? => readVikunjaRepeat(task).$2,
              null => null,
            },
            styledNote: switch (_tasks[int.tryParse(key)]) {
              final task? => _noteOf(task).styled,
              null => false,
            },
            isCut: _tasks[int.tryParse(key)]?.isCut ?? false,
          ),
    ];
  }

  /// Was auf eine Entscheidung wartet.
  List<Op> get problems => [
    for (final op in ops)
      if (op.problem != null) op,
  ];

  /// Worin sich [op] und der Stand in Vikunja unterscheiden: die Angabe, was
  /// hier gelten soll und was dort steht.
  List<(String, Object?, Object?)> differences(Op op) {
    final task = _tasks[int.tryParse(op.key)];
    if (task == null) return const [];
    final theirs = fieldsOf(task);
    return [
      for (final key in {...op.set.keys, ...op.base.keys})
        if ((op.set.containsKey(key) ? op.set[key] : op.base[key])
            case final mine when !sameField(key, mine, theirs[key]))
          (key, mine, theirs[key]),
    ];
  }

  int get waiting => ops.length - problems.length;

  // Ändern.

  void _check(Fields set, DateTime? day) {
    if (!set.containsKey(F.rule)) return;
    if (vikunjaRepeat(Rule.of(set[F.rule]), day) != null) return;
    throw const PluginException(
      'Diese Wiederholung kennt Vikunja nicht. Möglich sind alle paar Tage oder '
      'Wochen und jeden Monat bis zum 28.',
    );
  }

  /// Legt eine Aufgabe an und liefert ihre vorläufige Kennung.
  Future<String> add(TaskList list, Fields fields) async {
    final set = {...fields}
      ..remove(F.list)
      ..remove(F.order)
      ..remove(F.who);
    _check(set, _probe(set).day);
    final key = 'n${newKey()}';
    ops.add(
      Op(
        kind: OpKind.create,
        key: key,
        title: fields.text(F.title, Task.maxTitle),
        project: int.parse(list.key),
        set: set,
      ),
    );
    _changed();
    await _save();
    unawaited(flush());
    return key;
  }

  static Task _probe(Fields fields) => Task(
    id: '',
    key: '',
    list: const TaskList(id: '', key: '', name: '', origin: Origin.vikunja),
    fields: fields,
  );

  Task? find(String key) {
    final now = keyNow(key);
    return tasks.where((t) => t.key == now).firstOrNull;
  }

  /// Ändert die genannten Angaben. [force] überschreibt auch, was sich am Server
  /// inzwischen geändert hat, etwa beim Zurücknehmen.
  /// [base] nennt, was vor der Änderung dastand, falls das nicht mehr der
  /// heutige Stand ist.
  Future<void> change(
    String key,
    Fields set, {
    bool force = false,
    Fields base = const {},
  }) async {
    final task = find(key);
    if (task == null) {
      throw const PluginException('Die Aufgabe gibt es nicht mehr');
    }
    if (set.containsKey(F.gone)) {
      _trash(task, set[F.gone] != null);
    } else {
      _check(set, _probe({...task.fields, ...set}).day);
      _patch(task, set, force, base);
    }
    _changed();
    await _save();
    unawaited(flush());
  }

  void _trash(Task task, bool gone) {
    final last = ops.where((op) => op.key == task.key).lastOrNull;
    if (last != null && last != _sending && !last.sent) {
      // Beides noch hier: Dann erfährt der Server nichts davon.
      if (gone && last.kind == OpKind.create) {
        ops.removeWhere((op) => op.key == task.key);
        return;
      }
      if (!gone && last.kind == OpKind.trash) {
        ops.remove(last);
        return;
      }
    }
    ops.add(
      Op(
        kind: gone ? OpKind.trash : OpKind.restore,
        key: task.key,
        title: task.title,
      ),
    );
  }

  void _patch(Task task, Fields set, bool force, Fields base) {
    Object? before(String key) =>
        base.containsKey(key) ? base[key] : task.fields[key];
    final news = {
      for (final MapEntry(:key, :value) in set.entries)
        // Beim Zurücknehmen kann der hiesige Stand noch der alte sein.
        if (force || !sameField(key, task.fields[key], value)) key: value,
    };
    if (news.isEmpty) return;
    final last = ops.where((op) => op.key == task.key).lastOrNull;
    if (last != null && last != _sending && !last.sent) {
      if (last.kind == OpKind.create) {
        last.set.addAll(news);
        if (news[F.title] case final String title) last.title = title;
        if (int.tryParse('${news[F.list]}') case final project?) {
          last.project = project;
        }
        return;
      }
      if (last.kind == OpKind.change) {
        for (final MapEntry(:key, :value) in news.entries) {
          last.base.putIfAbsent(key, () => before(key));
          last.set[key] = value;
          if (sameField(key, last.base[key], value)) last.set.remove(key);
        }
        last.force |= force;
        if (last.set.isEmpty) ops.remove(last);
        return;
      }
    }
    ops.add(
      Op(
        kind: OpKind.change,
        key: task.key,
        title: task.title,
        set: news,
        base: {
          for (final key in news.keys) key: before(key),
          // Hat jemand anders schon abgehakt, ist es ein anderer Termin.
          if (news.containsKey(F.done) &&
              (task.rule != null || task.otherRule != null)) ...{
            F.day: task.fields[F.day],
            F.minutes: task.fields[F.minutes],
          },
        },
        force: force,
      ),
    );
  }

  /// Sendet eine angehaltene Änderung doch, über den Stand am Server hinweg.
  Future<void> insist(Op op) async {
    op
      ..force = true
      ..conflict = false
      ..problem = null;
    _changed();
    await _keep();
    await flush();
  }

  /// Verwirft eine angehaltene Änderung.
  Future<void> discard(Op op) async {
    ops.remove(op);
    if (op.kind == OpKind.create) ops.removeWhere((o) => o.key == op.key);
    _changed();
    await _keep();
  }

  // Abgleichen. Immer nur eines zur Zeit, sonst überholt ein Abruf eine Änderung.

  Future<void> _queue(Future<void> Function() work) {
    final next = _work.then((_) async {
      if (_closed) return;
      try {
        await work();
        fault = _isPartial
            ? const VikunjaFault(
                VikunjaTrouble.partial,
                'Dort sind mehr Aufgaben, als Simul lädt. Die ältesten fehlen '
                'hier.',
              )
            : null;
        _failures = 0;
      } on VikunjaFault catch (error) {
        fault = error;
        if (error.trouble.passes) _later(error.retryAfter);
      } on PluginException catch (error) {
        fault = VikunjaFault(VikunjaTrouble.refused, error.message);
      }
      isLoading = false;
      _changed();
    });
    return _work = next;
  }

  void _later(Duration? asked) {
    _retry?.cancel();
    if (_closed) return;
    final wait = asked ?? Duration(seconds: 30 * (1 << min(_failures++, 5)));
    _retry = Timer(
      wait > const Duration(hours: 1) ? const Duration(hours: 1) : wait,
      () => unawaited(refresh()),
    );
  }

  Future<void> flush() => _queue(_flush);

  /// Sendet Wartendes und holt dann den Stand.
  Future<void> refresh() => _queue(() async {
    isLoading = true;
    _changed();
    if (!_isRead) await restore();
    await _flush();
    final projects = await _api.projects();
    final tasks = await _api.tasks(
      doneSince: _clock().subtract(const Duration(days: 7)),
    );
    _projects = {for (final project in projects) project.id: project};
    _tasks = {for (final task in tasks) task.id: task};
    _isPartial = _api.isPartial;
    loadedAt = _clock();
    await _keep();
  });

  Future<void> _flush() async {
    while (!_closed && canWrite) {
      final blocked = <String>{};
      Op? next;
      for (final op in ops) {
        final parent = op.set[F.parent];
        final stuck = blocked.contains(op.key) || blocked.contains(parent);
        if (op.problem == null && !stuck) {
          next = op;
          break;
        }
        blocked.add(op.key);
      }
      if (next == null) return;
      _sending = next;
      try {
        await _perform(next);
        ops.remove(next);
      } on VikunjaFault catch (error) {
        if (next.kind == OpKind.change) next.sent |= error.sent;
        if (error.trouble.passes ||
            error.trouble == VikunjaTrouble.signedOut ||
            error.trouble == VikunjaTrouble.refused) {
          rethrow;
        }
        next.problem = error.message;
      } finally {
        _sending = null;
        await _keep();
        _changed();
      }
    }
  }

  Future<void> _perform(Op op) async {
    if (op.kind == OpKind.create) return _create(op);
    final id = int.parse(op.key);
    switch (op.kind) {
      case OpKind.trash:
        try {
          await _api.trash(id);
        } on VikunjaFault catch (error) {
          // Schon weg ist auch weg.
          if (error.trouble != VikunjaTrouble.missing) rethrow;
        }
        // Der Rest bleibt für ein Zurücknehmen lesbar.
        _bin[id] = _tasks.remove(id) ?? _bin[id];
      case OpKind.restore:
        await _api.restore(id);
        _tasks[id] = await _api.task(id);
      case OpKind.change:
        await _change(op, id);
      case OpKind.create:
    }
  }

  final _bin = <int, VikunjaTask?>{};

  /// Holt eine gelöschte Aufgabe zurück.
  Future<void> undelete(String key) async {
    final now = keyNow(key);
    if (find(now) != null) return change(now, {F.gone: null});
    ops.add(
      Op(
        kind: OpKind.restore,
        key: now,
        title: _bin[int.tryParse(now)]?.title ?? '',
      ),
    );
    _changed();
    await _save();
    unawaited(flush());
  }

  Future<void> _create(Op op) async {
    VikunjaTask? made;
    if (op.sent) {
      made = await _api.created(op.project, op.title, op.after);
    } else {
      op.after = _tasks.keys.fold(0, max);
    }
    if (made == null) {
      op.sent = true;
      // Erst merken, dann senden: Geht die Antwort verloren, sieht Simul nach,
      // statt noch einmal anzulegen.
      await _save();
      try {
        made = await _api.create(op.project, _body(op.set, op.set));
      } on VikunjaFault catch (error) {
        op.sent =
            error.sent ||
            error.trouble == VikunjaTrouble.server && error.trouble.passes;
        rethrow;
      }
    }
    _tasks[made.id] = made;
    _rename(op.key, '${made.id}');
    // Schlagwörter und Zugehörigkeit gehen nur einzeln.
    final rest = {
      if (op.set[F.tags] case final List<dynamic> tags when tags.isNotEmpty)
        F.tags: tags,
      F.parent: ?op.set[F.parent],
      if (op.set[F.done] != null) F.done: op.set[F.done],
    };
    if (rest.isNotEmpty) {
      ops.insert(
        ops.indexOf(op) + 1,
        Op(
          kind: OpKind.change,
          key: '${made.id}',
          title: op.title,
          set: rest,
          force: true,
        ),
      );
    }
  }

  void _rename(String old, String key) {
    _names[old] = key;
    for (final op in ops) {
      if (op.kind != OpKind.create && op.key == old) op.key = key;
      if (op.set[F.parent] == old) op.set[F.parent] = key;
    }
  }

  Future<void> _change(Op op, int id) async {
    final before = _tasks[id] = await _api.task(id);
    final now = fieldsOf(before);
    if (op.sent &&
        op.set[F.done] != null &&
        op.base.containsKey(F.day) &&
        (!sameField(F.day, now[F.day], op.base[F.day]) ||
            !sameField(F.minutes, now[F.minutes], op.base[F.minutes]))) {
      // Die verlorene Antwort war ein Ja: Der nächste Termin steht schon da.
      return;
    }
    if (!op.force) {
      final changed = {...op.base.keys, ...op.set.keys}.any(
        (key) =>
            key != F.order &&
            !sameField(key, now[key], op.base[key]) &&
            !(op.set.containsKey(key) && sameField(key, now[key], op.set[key])),
      );
      if (changed) {
        op.conflict = true;
        throw const VikunjaFault(
          VikunjaTrouble.invalid,
          'In Vikunja wurde das inzwischen auch geändert',
        );
      }
    }
    final wanted = {...now, ...op.set};
    final body = _body(op.set, wanted, before);
    if (body.isNotEmpty) {
      var task = await _api.change(id, body);
      final due = task.due;
      // „Ab dem Erledigen“ rechnet mit der Uhrzeit des Erledigens. Ein Tag ohne
      // Uhrzeit soll einer bleiben.
      if (op.set[F.done] != null &&
          before.repeatMode == 2 &&
          due != null &&
          now[F.minutes] == null) {
        task = await _api.change(id, {
          'due_date': vikunjaTime(vikunjaDue(due, null)),
        });
      }
      _tasks[id] = task;
    }
    if (op.set.containsKey(F.tags)) await _label(id, before, op.set[F.tags]);
    if (int.tryParse('${op.set[F.parent]}') case final parent?
        when parent != before.parent) {
      await _api.addStep(parent, id);
    }
    // Die Antwort auf eine Änderung nennt weder Schlagwörter noch Verwandte.
    _tasks[id] = await _api.task(id);
  }

  Future<void> _label(int id, VikunjaTask task, Object? wanted) async {
    final names = {
      for (final tag in wanted as List<dynamic>? ?? const [])
        '$tag'.toLowerCase(): '$tag',
    };
    for (final MapEntry(:key, :value) in task.labels.entries) {
      // Lange Schlagwörter kennt Simul nur gekürzt.
      final name = value.toLowerCase();
      final short = name.length > 40 ? name.substring(0, 40).trim() : name;
      if (names.remove(name) == null && names.remove(short) == null) {
        await _api.removeLabel(id, key);
      }
    }
    if (names.isEmpty) return;
    final known = {
      for (final MapEntry(:key, :value) in (await _api.labels()).entries)
        value.toLowerCase(): key,
    };
    for (final MapEntry(:key, :value) in names.entries) {
      await _api.addLabel(id, known[key] ?? await _api.createLabel(value));
    }
  }

  /// Der Rumpf für die Angaben [set]. [all] ist der Stand danach.
  Map<String, Object?> _body(Fields set, Fields all, [VikunjaTask? before]) {
    final task = _probe(all);
    bool has(String key) => set.containsKey(key);
    final body = <String, Object?>{
      if (has(F.title)) 'title': task.title,
      if (has(F.note)) 'description': textToHtml(task.note),
      if (has(F.priority)) 'priority': task.priority,
      if (has(F.day) || has(F.minutes))
        'due_date': task.day == null
            ? null
            : vikunjaTime(vikunjaDue(task.day!, task.minutes)),
      if (before != null && has(F.done)) 'done': set[F.done] != null,
      if (before != null && has(F.list))
        'project_id': int.tryParse('${set[F.list]}'),
    };
    if (has(F.rule)) {
      final (after, mode) = vikunjaRepeat(task.rule, task.day) ?? (0, 0);
      body['repeat_after'] = after;
      body['repeat_mode'] = mode;
    }
    final moved = has(F.day) || has(F.minutes);
    final several = (before?.reminders.length ?? 0) > 1;
    if (moved && several) {
      // Simul zeigt nur die erste. Alle rücken mit, keine geht verloren.
      final due = task.day == null ? null : vikunjaDue(task.day!, task.minutes);
      final by = due == null || before?.due == null
          ? Duration.zero
          : due.difference(before!.due!);
      if (by != Duration.zero) {
        body['reminders'] = [
          for (final one in before!.reminders)
            {
              ...one,
              'reminder': switch (DateTime.tryParse('${one['reminder']}')) {
                final at? => vikunjaTime(at.add(by)),
                null => one['reminder'],
              },
            },
        ];
      }
    } else if (has(F.remind) || moved && task.remind != null) {
      final at = task.remindAt;
      body['reminders'] = [
        if (at != null)
          {
            'reminder': vikunjaTime(at),
            // Dann verschiebt Vikunja sie mit der Fälligkeit.
            if (task.minutes != null) ...{
              'relative_to': 'due_date',
              'relative_period': -task.remind! * 60,
            },
          },
      ];
    }
    return body;
  }
}
