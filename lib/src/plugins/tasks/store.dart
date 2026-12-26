import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/vikunja.dart';
import 'remote.dart';
import 'task.dart';

const taskKind = 'task';
const listKind = 'list';

/// Der Eingang. Er ist immer da und braucht keine Karte.
const inboxKey = 'inbox';

const _ownBoard = 'own';
const _sharedBoard = 'shared';

/// So lange lässt sich Gelöschtes zurückholen.
const trashLife = Duration(days: 30);

/// Später als alles, was eine Karte nennt.
const _forever = 1 << 52;

/// Ein Wert mit dem Zeitpunkt seiner letzten Änderung.
typedef Stamped = ({int at, Object? value});

/// Der Stand eines Eintrags, je Angabe mit Zeitpunkt.
typedef Record = Map<String, Stamped>;

/// Liest die Angaben einer Karte. Zeitpunkte in der Zukunft zählen nicht, sonst
/// legte eine falsch gehende Uhr eine Angabe für immer fest.
Record readRecord(PluginCard card) =>
    _readRecord(card, card.at.millisecondsSinceEpoch);

Record _readRecord(PluginCard card, int newest) {
  return {
    for (final MapEntry(:key, :value) in card.data.child('f').entries.take(60))
      if ((key, value) case (final String key, [final int at, final Object? v]))
        key: (at: min(at, newest), value: v),
  };
}

/// Führt zwei Fassungen zusammen: Je Angabe gilt die jüngere. So geht nichts
/// verloren, wenn einer abhakt, während ein anderer den Titel ändert.
Record mergeRecords(Record a, Record b) => {
  ...a,
  for (final MapEntry(:key, :value) in b.entries)
    if (_isNewer(value, a[key])) key: value,
};

/// Bei Gleichstand entscheidet der Inhalt, damit alle dasselbe sehen.
bool _isNewer(Stamped a, Stamped? b) =>
    b == null ||
    a.at > b.at ||
    a.at == b.at && '${a.value}'.compareTo('${b.value}') > 0;

/// Ob [a] alles enthält, was in [b] steht.
bool covers(Record a, Record b) =>
    b.entries.every((e) => a[e.key] != null && !_isNewer(e.value, a[e.key]));

class _Item {
  _Item(this.board, this.kind, this.key);

  final String board;
  final String kind;
  final String key;
  final cards = <PluginCard>[];
  Record record = {};

  Fields get fields => {
    for (final MapEntry(:key, :value) in record.entries)
      if (value.value != null) key: value.value,
  };
}

/// Nimmt zurück, was [text] nennt.
class Undo {
  const Undo(this.text, this.run);

  final String text;
  final Future<void> Function() run;
}

/// Alle Aufgaben: eigene Listen auf einer verschlüsselten Tafel nur für das eigene
/// Konto, geteilte Listen auf je einer eigenen und dazu, was in einer
/// angebundenen Vikunja steht. Aufbau in `docs/aufgaben.md`.
class TaskStore extends AreaStore {
  TaskStore(super.host, {this._clock = DateTime.now});

  static final slot = StoreSlot<TaskStore>(TaskStore.new);

  static TaskStore of(PluginHost host) => slot.of(host);

  final DateTime Function() _clock;

  @override
  DateTime get now => _clock();
  @override
  bool get watchesChats => false;
  // Aufgaben sollen bleiben, bis sie jemand löscht.
  @override
  Duration get life => const Duration(days: 365 * 30);
  @override
  int get maxLoads => 400;

  final remotes = <RemoteTasks>[];

  /// Nennt den Titel in Meldungen, also auch auf dem Sperrbildschirm.
  bool namesTasks = false;

  /// Wann woran erinnert wird, auch über einen Neustart hinweg. Der Text fehlt
  /// danach, dann wird noch einmal geplant.
  final _planned = <String, ({DateTime at, String? text})>{};
  bool _servicesKnown = false;
  Timer? _tick;
  StreamSubscription<List<PluginService>>? _granted;

  /// Eigene Änderungen, die noch in keiner Karte zu sehen sind.
  final _drafts = <(String, String, String), Record>{};
  final _busy = <String>{};
  Map<(String, String, String), _Item>? _items;
  ({List<TaskList> lists, List<Task> tasks})? _view;
  final _members = <String, List<PluginMember>>{};
  final _people = <String, StreamSubscription<List<PluginMember>>>{};

  @override
  Future<void> restore() async {
    namesTasks = await host.read('names') == true;
    if (await host.read('planned') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        if (all.time(id) case final at?) _planned[id] = (at: at, text: null);
      }
    }
    if (isClosed) return;
    _granted = host.services().listen(
      (services) => unawaited(_setServices(services)),
      onError: (Object _) {},
    );
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _beat());
  }

  int _beats = 0;

  void _beat() {
    _remind();
    // Der Tag kann gewechselt haben.
    if (++_beats % 2 == 0) notifyListeners();
    // Im Hintergrund nur selten, damit Erinnerungen stimmen.
    if (_beats % (_viewers > 0 ? 10 : 120) == 0) unawaited(refresh());
  }

  int _viewers = 0;

  /// Eine Seite ist offen. Der Stand soll dann nicht älter als eine Minute sein.
  void opened() {
    _viewers++;
    for (final remote in remotes) {
      final at = remote.loadedAt;
      if (at == null || now.difference(at) > const Duration(minutes: 1)) {
        unawaited(remote.refresh());
      }
    }
  }

  void left() => _viewers--;

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_granted?.cancel());
    for (final subscription in _people.values) {
      unawaited(subscription.cancel());
    }
    for (final remote in remotes) {
      remote.close();
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    _items = null;
    _view = null;
    super.notifyListeners();
  }

  // Angebundene Dienste.

  Future<void> _setting = Future.value();

  Future<void> _setServices(List<PluginService> services) => _setting = _setting
      .then((_) => _takeServices(services))
      .catchError((Object _) {});

  /// Nimmt die freigegebenen Dienste an. Was fehlt, ist entzogen und verschwindet
  /// samt Zwischenspeicher.
  Future<void> _takeServices(List<PluginService> all) async {
    if (isClosed) return;
    final services = [
      for (final service in all)
        if (service.kind == ServiceKind.vikunja) service,
    ];
    final ids = {for (final service in services) service.id};
    for (final remote in [...remotes]) {
      if (ids.contains(remote.id)) continue;
      remotes.remove(remote);
      unawaited(
        remote
            .retire()
            .then((_) => _forgetOthers({for (final r in remotes) r.id}))
            .catchError((Object _) {}),
      );
    }
    final fresh = <RemoteTasks>[];
    for (final service in services) {
      final known = remotes.where((r) => r.id == service.id).firstOrNull;
      if (known != null) {
        known.update(service.name, canWrite: service.canWrite);
        continue;
      }
      final remote = RemoteTasks(
        id: service.id,
        name: service.name,
        canWrite: service.canWrite,
        host: host,
        send: vikunjaOver(host, service.id),
        onChange: notifyListeners,
        clock: _clock,
      );
      remotes.add(remote);
      fresh.add(remote);
    }
    await _forgetOthers(ids);
    notifyListeners();
    for (final remote in fresh) {
      await remote.restore();
      unawaited(remote.refresh());
    }
    _servicesKnown = true;
  }

  /// Ungesendetes für Dienste, die nicht mehr freigegeben sind.
  List<Orphan> orphans = const [];

  /// Die Freigabe endet, der Nutzer weiß, was verloren geht.
  Future<void> forgetService(String id) async {
    final remote = remotes.where((r) => r.id == id).firstOrNull;
    if (remote == null) return host.write(RemoteTasks.fileOf(id), null);
    remotes.remove(remote);
    notifyListeners();
    await remote.forget();
  }

  Future<void> dropOrphan(Orphan orphan) async {
    await host.write(RemoteTasks.fileOf(orphan.id), null);
    orphans = [
      for (final one in orphans)
        if (one.id != orphan.id) one,
    ];
    notifyListeners();
  }

  /// Auch was entzogen wurde, während Simul nicht lief, soll weg.
  Future<void> _forgetOthers(Set<String> ids) async {
    try {
      final known = switch (await host.read('services')) {
        final List<dynamic> all => all.whereType<String>().toSet(),
        _ => <String>{},
      };
      final keep = {...ids};
      final left = <Orphan>[];
      for (final id in known.difference(ids)) {
        // Ungesendetes bleibt, bis jemand es verwirft oder eine Woche um ist.
        // Der Dienst kann auch nur fehlen, weil der Schlüsselbund gesperrt ist.
        if (await RemoteTasks.isWaiting(host, id, now)) {
          keep.add(id);
          left.add(await RemoteTasks.orphan(host, id, now));
        } else {
          await host.write(RemoteTasks.fileOf(id), null);
        }
      }
      orphans = left;
      notifyListeners();
      if (keep.length == known.length && keep.containsAll(known)) return;
      await host.write('services', keep.toList());
    } on PluginException {
      // Beim nächsten Start wieder.
    }
  }

  Future<void> refresh() =>
      Future.wait([for (final remote in remotes) remote.refresh()]);

  RemoteTasks? remoteOf(TaskList list) =>
      remotes.where((r) => list.isRemote && r.id == list.place).firstOrNull;

  // Eigene Einträge.

  /// Name und Art wählt, wer eine Tafel anlegt. Die eigene ist nur, was das
  /// eigene Konto angelegt hat, sonst landete Privates bei einem Einladenden.
  bool _isOwnBoard(PluginBoard board) =>
      board.kind == _ownBoard &&
      board.isFounder &&
      board.access == BoardAccess.closed;

  /// Einladungen zu etwas anderem als einer gemeinsamen Liste gibt es nicht.
  @override
  List<PluginBoard> get invitations => [
    for (final board in super.invitations)
      if (board.kind == _sharedBoard) board,
  ];

  Map<(String, String, String), _Item> _collect() {
    final known = _items;
    if (known != null) return known;
    final found = <(String, String, String), _Item>{};
    for (final card in cards) {
      if (card.kind != taskKind && card.kind != listKind) continue;
      final key = card.data.text('key', 40);
      if (key.isEmpty) continue;
      final id = (card.roomId, card.kind, key);
      final item = found[id] ??= _Item(card.roomId, card.kind, key);
      item.cards.add(card);
      item.record = mergeRecords(item.record, readRecord(card));
    }
    for (final MapEntry(key: id, value: draft) in _drafts.entries) {
      final item = found[id] ??= _Item(id.$1, id.$2, id.$3);
      item.record = mergeRecords(item.record, draft);
    }
    return _items = found;
  }

  ({List<TaskList> lists, List<Task> tasks}) _read() {
    final known = _view;
    if (known != null) return known;
    final items = _collect().values;
    final own = [
      for (final board in boards)
        if (_isOwnBoard(board)) board.id,
      ?_founded,
    ];
    final lists = <TaskList>[
      TaskList(
        id: inboxKey,
        key: inboxKey,
        name: 'Eingang',
        origin: Origin.own,
        place: _homeBoard?.id ?? _founded ?? '',
        order: double.negativeInfinity,
        isInbox: true,
      ),
    ];
    for (final item in items) {
      if (item.kind != listKind || item.key == inboxKey) continue;
      final fields = item.fields;
      final name = fields.text(F.name, 60);
      if (name.isEmpty || fields.time(F.gone) != null) continue;
      final shared = !own.contains(item.board);
      // Auf einer geteilten Tafel gibt es genau eine Liste.
      if (shared && item.key != _mainKey) continue;
      lists.add(
        TaskList(
          id: 'm:${shared ? item.board : item.key}',
          key: item.key,
          name: name,
          origin: shared ? Origin.shared : Origin.own,
          place: item.board,
          order: switch (fields[F.order]) {
            final num n when n.isFinite => n.toDouble(),
            _ => 0,
          },
        ),
      );
    }
    // Bis die Karte mit dem Namen da ist, hat eine geteilte Liste keinen.
    for (final board in boards) {
      if (_isOwnBoard(board) || lists.any((l) => l.place == board.id)) continue;
      lists.add(
        TaskList(
          id: 'm:${board.id}',
          key: _mainKey,
          name: 'Gemeinsame Liste',
          origin: Origin.shared,
          place: board.id,
        ),
      );
    }
    lists.sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
    });
    final byKey = {
      for (final list in lists)
        if (list.origin == Origin.own) list.key: list,
    };
    final byBoard = {
      for (final list in lists)
        if (list.origin == Origin.shared) list.place: list,
    };
    final tasks = <Task>[];
    for (final item in items) {
      if (item.kind != taskKind) continue;
      final fields = item.fields;
      if (fields.text(F.title, Task.maxTitle).isEmpty) continue;
      tasks.add(
        Task(
          id: 'm:${item.board}:${item.key}',
          key: item.key,
          // Ist die Liste verschwunden, bleibt die Aufgabe im Eingang.
          list:
              byBoard[item.board] ??
              byKey[fields.text(F.list, 40)] ??
              lists.first,
          fields: fields,
          waiting: item.cards.any((c) => c.pending),
        ),
      );
    }
    return _view = (
      lists: [...lists, for (final remote in remotes) ...remote.lists],
      tasks: [...tasks, for (final remote in remotes) ...remote.tasks],
    );
  }

  static const _mainKey = 'main';

  List<TaskList> get lists => _read().lists;
  List<Task> get tasks => _read().tasks;
  TaskList get inbox => lists.first;

  TaskList? list(String id) => lists.where((l) => l.id == id).firstOrNull;

  /// Findet eine Aufgabe auch dann, wenn sie bei Vikunja inzwischen eine andere
  /// Kennung bekam.
  Task? task(String id) {
    final direct = tasks.where((t) => t.id == id).firstOrNull;
    if (direct != null) return direct;
    for (final remote in remotes) {
      final start = 'v:${remote.id}:';
      if (id.startsWith(start)) return remote.find(id.substring(start.length));
    }
    return null;
  }

  // Ansichten.

  int _compare(Task a, Task b) {
    int by(Comparable<Object?> x, Object? y) => x.compareTo(y);
    final byDay = (a.day ?? DateTime(9999)).compareTo(b.day ?? DateTime(9999));
    if (byDay != 0) return byDay;
    final byTime = by(a.minutes ?? 9999, b.minutes ?? 9999);
    if (byTime != 0) return byTime;
    final byPriority = by(b.priority, a.priority);
    return byPriority != 0 ? byPriority : inOrder(a, b);
  }

  static int inOrder(Task a, Task b) {
    // Die Reihenfolge zählt nur in einer Quelle, Eigenes steht vorn.
    if (a.list.isRemote != b.list.isRemote) return a.list.isRemote ? 1 : -1;
    final byOrder = a.order.compareTo(b.order);
    return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
  }

  Iterable<Task> get _dated => tasks.where((t) => t.isOpen && t.day != null);

  /// Was vor heute dran war.
  List<Task> get late =>
      _dated.where((t) => t.day!.isBefore(dayOf(now))).toList()..sort(_compare);

  List<Task> get today =>
      _dated.where((t) => t.day == dayOf(now)).toList()..sort(_compare);

  /// Alles nach heute, das Früheste zuerst.
  List<Task> get upcoming =>
      _dated.where((t) => t.day!.isAfter(dayOf(now))).toList()..sort(_compare);

  /// Offenes ohne Tag in Listen, die Einzelschritte ausgenommen.
  List<Task> open(TaskList list) => [
    for (final task in tasks)
      if (task.isOpen && task.list.id == list.id && _top(task)) task,
  ]..sort(inOrder);

  /// Ein Schritt, dessen Aufgabe es nicht mehr gibt, steht für sich.
  bool _top(Task task) => task.parent.isEmpty || parentOf(task) == null;

  Task? parentOf(Task task) => task.parent.isEmpty
      ? null
      : tasks
            .where(
              (t) =>
                  t.key == task.parent &&
                  t.id != task.id &&
                  t.gone == null &&
                  t.list.place == task.list.place,
            )
            .firstOrNull;

  /// Erledigtes, das Jüngste zuerst.
  List<Task> doneIn(TaskList list) => [
    for (final task in tasks)
      if (task.done != null && task.gone == null && task.list.id == list.id)
        if (_top(task)) task,
  ]..sort((a, b) => b.done!.compareTo(a.done!));

  List<Task> steps(Task task) => [
    for (final step in tasks)
      if (step.parent == task.key &&
          step.gone == null &&
          step.id != task.id &&
          step.list.place == task.list.place)
        step,
  ]..sort(inOrder);

  /// Gelöschtes aus eigenen und geteilten Listen, das Jüngste zuerst.
  List<Task> get trash => [
    for (final task in tasks)
      if (task.gone != null && !task.list.isRemote) task,
  ]..sort((a, b) => b.gone!.compareTo(a.gone!));

  /// Sucht in Titeln, Notizen, Schlagwörtern und Listen, Offenes zuerst.
  List<Task> search(String query) {
    final words = [
      for (final word in query.toLowerCase().split(RegExp(r'\s+')))
        if (word.isNotEmpty) word,
    ];
    if (words.isEmpty) return const [];
    bool matches(Task task) {
      final text = [
        task.title,
        task.note,
        task.list.name,
        for (final tag in task.tags) '#$tag',
      ].join('\n').toLowerCase();
      return words.every(text.contains);
    }

    return tasks.where((t) => t.gone == null && matches(t)).toList()
      ..sort((a, b) {
        if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
        return _compare(a, b);
      });
  }

  /// Alle benutzten Schlagwörter, das häufigste zuerst.
  List<String> get tags {
    final count = <String, int>{};
    for (final task in tasks) {
      for (final tag in task.isOpen ? task.tags : const <String>[]) {
        count[tag] = (count[tag] ?? 0) + 1;
      }
    }
    return count.keys.toList()..sort((a, b) {
      final byCount = count[b]!.compareTo(count[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  }

  // Schreiben in eigene und geteilte Listen.

  PluginBoard? get _homeBoard {
    final own = [
      for (final board in boards)
        if (_isOwnBoard(board)) board,
    ]..sort((a, b) => a.id.compareTo(b.id));
    return own.firstOrNull;
  }

  Future<String>? _founding;

  /// Eben angelegt. Bis die Tafel gemeldet wird, vergeht ein Moment.
  String? _founded;

  /// Die eigene Tafel. Sie entsteht mit dem ersten Eintrag. Zwei Geräte können
  /// das gleichzeitig tun, dann gelten beide Tafeln.
  Future<String> _home() async {
    for (var i = 0; i < 100 && !ready && !isClosed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_homeBoard?.id ?? _founded case final id?) return id;
    if (!ready || error != null) {
      throw const PluginException('Simul ist noch nicht verbunden');
    }
    // Name und Angaben liest der Server, deshalb verraten sie nichts.
    return _founding ??= host
        .createBoard(
          'Aufgaben',
          data: const {'v': 1},
          access: BoardAccess.closed,
          kind: _ownBoard,
        )
        .then((id) => _founded = id)
        .whenComplete(() => _founding = null);
  }

  Future<void> _put(
    String board,
    String kind,
    String key,
    Fields change,
  ) async {
    if (this.board(board) case final home?
        when _isOwnBoard(home) && home.members > 1) {
      throw const PluginException(
        'Im Raum deiner eigenen Aufgaben ist noch jemand. Damit niemand mitliest, '
        'schreibt Simul dort nichts mehr hinein.',
      );
    }
    final id = (board, kind, key);
    final item = _collect()[id];
    final record = item?.record ?? const {};
    final stamp = now.millisecondsSinceEpoch;
    final next = mergeRecords(record, {
      for (final MapEntry(:key, :value) in change.entries)
        // Auch wenn die eigene Uhr nachgeht, ist dies die jüngere Fassung.
        key: (at: max(stamp, (record[key]?.at ?? 0) + 1), value: value),
    });
    _drafts[id] = next;
    notifyListeners();
    try {
      await _post(board, kind, key, next);
    } on Object {
      if (identical(_drafts[id], next)) _drafts.remove(id);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _post(String board, String kind, String key, Record record) {
    final fields = {
      for (final MapEntry(:key, :value) in record.entries)
        if (value.value != null) key: value.value,
    };
    return host.post(
      board,
      CardDraft(
        kind: kind,
        data: {
          'v': 1,
          'key': key,
          'f': {
            for (final MapEntry(:key, :value) in record.entries)
              key: [value.at, value.value],
          },
        },
        text: kind == taskKind
            ? describe(fields, now)
            : fields[F.gone] == null
            ? 'Liste: ${fields.text(F.name, 60)}'
            : 'Gelöschte Liste',
      ),
    );
  }

  // Listen.

  Future<String> addList(String name) async {
    final key = newKey();
    await _put(await _home(), listKind, key, {
      F.name: name.trim(),
      F.order: _lastOrder(lists.where((l) => !l.isRemote).map((l) => l.order)),
    });
    return 'm:$key';
  }

  Future<void> renameList(TaskList list, String name) =>
      _put(list.place, listKind, list.key, {F.name: name.trim()});

  /// Entfernt eine eigene Liste. Ihre Aufgaben kommen in den Papierkorb.
  Future<Undo> dropList(TaskList list) async {
    final stamp = now.millisecondsSinceEpoch;
    final inside = [
      for (final task in tasks)
        if (task.list.id == list.id && task.gone == null) task,
    ];
    Future<void> set(int? gone) async {
      await _put(list.place, listKind, list.key, {F.gone: gone});
      for (final task in inside) {
        await _put(list.place, taskKind, task.key, {F.gone: gone});
      }
    }

    await set(stamp);
    return Undo('Liste gelöscht', () => set(null));
  }

  double _lastOrder(Iterable<double> all) =>
      all.where((o) => o.isFinite).fold(0.0, max) + 1024;

  // Aufgaben.

  /// Legt eine Aufgabe an und liefert ihre Kennung.
  Future<String> add(TaskList list, Fields fields) async {
    if (!list.canWrite) {
      throw PluginException('In ${list.name} darfst du nichts ändern');
    }
    if (remoteOf(list) case final remote?) {
      return remote.taskId(await remote.add(list, fields));
    }
    final board = list.origin == Origin.shared ? list.place : await _home();
    final key = newKey();
    await _put(board, taskKind, key, {
      ...fields,
      if (list.origin == Origin.own) F.list: list.key,
      F.order: _lastOrder(
        tasks.where((t) => t.list.id == list.id).map((t) => t.order),
      ),
    });
    return 'm:$board:$key';
  }

  /// Die Tafel einer eigenen oder geteilten Aufgabe. Ihr Name enthält selbst
  /// Doppelpunkte.
  static String _boardOf(Task task) =>
      task.id.substring(2, task.id.lastIndexOf(':'));

  Future<void> _set(
    Task task,
    Fields fields, {
    bool force = false,
    Fields base = const {},
  }) {
    if (!task.list.canWrite) {
      throw PluginException('In ${task.list.name} darfst du nichts ändern');
    }
    final remote = remoteOf(task.list);
    return remote == null
        ? _put(_boardOf(task), taskKind, task.key, fields)
        : remote.change(task.key, fields, force: force, base: base);
  }

  /// Ändert die genannten Angaben. Das Ergebnis stellt die alten wieder her.
  /// [base] nennt, was der Nutzer beim Ändern vor sich hatte.
  Future<Undo> change(
    Task task,
    Fields fields, {
    String text = 'Geändert',
    Fields base = const {},
  }) async {
    final before = {for (final key in fields.keys) key: task.fields[key]};
    await _set(task, fields, base: base);
    return Undo(text, () async {
      final now = this.task(task.id);
      if (now != null) await _set(now, before, force: true);
    });
  }

  /// Setzt Tag und Uhrzeit. Bei Wiederkehrendem gilt der Plan ab dort.
  Future<Undo> plan(Task task, DateTime? day, [int? minutes]) => change(
    task,
    {
      ...whenFields(day, minutes),
      if (day == null) ...{F.remind: null, F.rule: null},
    },
    text: day == null
        ? 'Tag entfernt'
        : 'Verschoben auf ${showDayNear(day, now)}',
  );

  /// Hakt ab oder öffnet wieder. Wiederkehrendes rückt auf den nächsten Termin.
  Future<Undo> tick(Task task) async {
    final rule = task.rule;
    if (task.done != null) {
      return change(task, {F.done: null}, text: 'Wieder offen');
    }
    final stamp = now.millisecondsSinceEpoch;
    if (task.list.isRemote) {
      // Vikunja verschiebt selbst. Zurück müssen auch die alten Termine.
      final before = {
        F.done: null,
        if (rule != null || task.otherRule != null) ...{
          F.day: task.fields[F.day],
          F.minutes: task.fields[F.minutes],
          F.remind: ?task.fields[F.remind],
        },
      };
      await _set(task, {F.done: stamp});
      return Undo('Erledigt', () async {
        final now = this.task(task.id);
        if (now != null) await _set(now, before, force: true);
      });
    }
    if (rule == null) return change(task, {F.done: stamp}, text: 'Erledigt');
    final next = rule.next(task.day, now);
    final undos = [
      await change(task, whenFields(next, task.minutes)),
      // Beim nächsten Mal sind alle Schritte wieder zu tun.
      for (final step in steps(task))
        if (step.done != null) await change(step, {F.done: null}),
    ];
    return Undo('Erledigt, wieder ${showDayNear(next, now)}', () async {
      for (final undo in undos) {
        await undo.run();
      }
    });
  }

  /// Löscht eine Aufgabe samt Schritten. Eigene bleiben 30 Tage im Papierkorb.
  Future<Undo> drop(Task task) async {
    final stamp = now.millisecondsSinceEpoch;
    final all = [task, ...steps(task)];
    for (final one in all) {
      await _set(one, {F.gone: stamp});
    }
    return Undo('Gelöscht', () async {
      for (final one in all) {
        await restoreTask(one);
      }
    });
  }

  Future<void> restoreTask(Task task) {
    final remote = remoteOf(task.list);
    return remote == null
        ? _set(task, {F.gone: null})
        : remote.undelete(task.key);
  }

  /// Verschiebt in eine andere Liste, mit allen Schritten. Zwischen Matrix und
  /// Vikunja wird kopiert und das Alte gelöscht.
  Future<Undo> move(Task task, TaskList target) async {
    final steps = this.steps(task);
    final sameHome =
        task.list.place == target.place && task.list.origin == target.origin;
    if (sameHome) {
      final undos = [
        for (final one in [task, ...steps])
          await change(one, {
            F.list: target.key,
            if (one == task && one.parent.isNotEmpty && !target.isRemote)
              F.parent: null,
          }),
      ];
      return Undo('Verschoben nach ${target.name}', () async {
        for (final undo in undos) {
          await undo.run();
        }
      });
    }
    Fields copy(Task one, String? parent) => {
      for (final MapEntry(:key, :value) in one.fields.entries)
        if (!const {F.list, F.order, F.parent, F.gone, F.who}.contains(key))
          key: value,
      F.parent: ?parent,
    };
    final id = await add(target, copy(task, null));
    final key = id.substring(id.lastIndexOf(':') + 1);
    final made = [id];
    for (final step in steps) {
      made.add(await add(target, copy(step, key)));
    }
    final back = await drop(task);
    return Undo('Verschoben nach ${target.name}', () async {
      await back.run();
      for (final id in made) {
        final one = this.task(id);
        if (one != null) await _set(one, {F.gone: now.millisecondsSinceEpoch});
      }
    });
  }

  /// Setzt [task] in ihrer Liste zwischen zwei andere.
  Future<void> place(Task task, {Task? after, Task? before}) => _set(task, {
    F.order: switch ((after?.order, before?.order)) {
      (null, null) => task.order,
      (final a?, null) => a + 1024,
      (null, final b?) => b - 1024,
      (final a?, final b?) => (a + b) / 2,
    },
  });

  Future<Undo> lateToToday() async {
    final undos = [
      for (final task in late)
        if (task.list.canWrite) await plan(task, dayOf(now), task.minutes),
    ];
    return Undo('${undos.length} auf heute gelegt', () async {
      for (final undo in undos) {
        await undo.run();
      }
    });
  }

  /// Alle eigenen und geteilten Listen als Text, in der heutigen Fassung.
  String export() => [
    for (final list in lists)
      if (!list.isRemote)
        [
          '${list.name}${list.origin == Origin.shared ? ' (geteilt)' : ''}',
          for (final task in [...open(list), ...doneIn(list)]) ...[
            describe(task.fields, now),
            for (final step in steps(task))
              describe(
                step.fields,
                now,
              ).split('\n').map((l) => '  $l').join('\n'),
          ],
        ].join('\n'),
  ].join('\n\n');

  // Teilen.

  List<PluginMember> members(TaskList list) => _members[list.place] ?? const [];

  /// Macht aus einer eigenen Liste eine geteilte: eine neue, eigene Tafel, auf der
  /// nichts anderes steht.
  Future<String> share(TaskList list) async {
    final board = await host.createBoard(
      'Gemeinsame Liste',
      data: const {'v': 1},
      access: BoardAccess.closed,
      kind: _sharedBoard,
    );
    await _put(board, listKind, _mainKey, {
      F.name: list.name,
      F.order: list.order,
    });
    final inside = [
      for (final task in tasks)
        if (task.list.id == list.id && task.gone == null) task,
    ];
    for (final task in inside) {
      await _put(board, taskKind, task.key, {...task.fields}..remove(F.list));
    }
    await dropList(list);
    return 'm:$board';
  }

  Future<void> invite(TaskList list, String userId, {bool pardon = false}) =>
      host.inviteToBoard(list.place, userId, pardon: pardon);
  Future<void> exclude(TaskList list, String userId) =>
      host.excludeFromBoard(list.place, userId);
  Future<void> leave(TaskList list) => host.leaveBoard(list.place);

  /// Ob jemand anders diese geteilte Liste angelegt hat.
  bool isGuest(TaskList list) =>
      list.origin == Origin.shared && board(list.place)?.isFounder == false;

  /// Wer die Aufsicht übernehmen kann, wenn sonst niemand sie hätte. Leer, wenn
  /// es auch ohne einen selbst weitergeht oder niemand mehr da ist.
  List<PluginMember> heirs(TaskList list) {
    final others = [
      for (final member in members(list))
        if (!member.isOwn && !member.invited) member,
    ];
    return !moderates(list.place) || others.any((m) => m.moderates)
        ? const []
        : others;
  }

  Future<void> handOver(TaskList list, String userId) =>
      host.setModerator(list.place, userId, true, canPassOn: true);

  // Von selbst.

  @override
  bool keepsAlive(PluginCard card) =>
      (card.kind == taskKind || card.kind == listKind) &&
      // Auf der eigenen Tafel kommt niemand dazu, für den man erneuern müsste.
      !boards.any((b) => b.id == card.roomId && _isOwnBoard(b)) &&
      !_isCovered(card);

  /// Ob eine andere Karte alles enthält, was in [card] steht.
  bool _isCovered(PluginCard card) {
    final item =
        _collect()[(card.roomId, card.kind, card.data.text('key', 40))];
    if (item == null) return false;
    final mine = readRecord(card);
    return item.cards.any((other) {
      if (other.id == card.id || other.pending) return false;
      final theirs = readRecord(other);
      if (!covers(theirs, mine)) return false;
      // Sind beide gleich, bleibt eine übrig, überall dieselbe.
      if (!covers(mine, theirs)) return true;
      final byTime = other.at.compareTo(card.at);
      return byTime != 0 ? byTime > 0 : other.id.compareTo(card.id) > 0;
    });
  }

  @override
  void changed() {
    if (_founded != null && board(_founded) != null) _founded = null;
    if (!restored || !ready) return;
    _settleDrafts();
    _watchPeople();
    _tidy();
    _remind();
  }

  /// Ein Entwurf hat ausgedient, sobald die eigene Karte da ist. Verglichen wird
  /// mit dem, was sie nennt: Geht die eigene Uhr vor, zählt danach die Zeit des
  /// Servers, und Jüngeres von anderen kommt wieder zum Vorschein.
  void _settleDrafts() {
    if (_drafts.isEmpty) return;
    final before = _drafts.length;
    final items = _collect();
    _drafts.removeWhere(
      (id, draft) =>
          items[id]?.cards.any(
            (c) =>
                c.isOwn &&
                !c.pending &&
                covers(_readRecord(c, _forever), draft),
          ) ??
          false,
    );
    if (_drafts.length != before) {
      _items = null;
      _view = null;
      // Die Anzeige beruhte noch auf dem Entwurf.
      scheduleMicrotask(notifyListeners);
    }
  }

  void _watchPeople() {
    final ids = {
      for (final board in boards)
        if (!_isOwnBoard(board)) board.id,
    };
    for (final id in _people.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_people.remove(id)?.cancel());
      _members.remove(id);
    }
    for (final id in ids) {
      _people[id] ??= host.members(id).listen((members) {
        _members[id] = members;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  /// Entfernt eigene Karten, die in jüngeren aufgegangen sind, führt
  /// auseinandergelaufene zusammen und leert den Papierkorb.
  void _tidy() {
    final oldest = now.subtract(trashLife);
    for (final item in _collect().values.toList()) {
      final settled = item.cards.where((c) => !c.pending).toList();
      if (settled.length > 1) {
        final open = <PluginCard>[];
        for (final card in settled) {
          if (!_isCovered(card)) {
            open.add(card);
          } else if (card.isOwn) {
            unawaited(_remove(card, () => _isCovered(card)));
          }
        }
        // Nur einer führt zusammen: wem die erste Karte gehört.
        open.sort((a, b) => a.id.compareTo(b.id));
        if (open.length > 1 && open.first.isOwn && !isLoading) {
          _heal(item);
        }
        continue;
      }
      final gone = item.fields.time(F.gone);
      final card = settled.firstOrNull;
      if (card != null &&
          card.isOwn &&
          item.cards.length == 1 &&
          !isLoading &&
          !hasOlder &&
          gone != null &&
          gone.isBefore(oldest)) {
        unawaited(_remove(card, () => true));
      }
    }
  }

  void _heal(_Item item) {
    final name = 'heal ${item.board} ${item.key}';
    if (!_busy.add(name)) return;
    unawaited(
      _post(item.board, item.kind, item.key, item.record)
          .catchError((Object _) {})
          .whenComplete(
            () => Timer(const Duration(seconds: 30), () => _busy.remove(name)),
          ),
    );
  }

  Future<void> _remove(PluginCard card, bool Function() still) async {
    if (!_busy.add(card.id)) return;
    try {
      await settled(card.roomId);
      // Inzwischen kann die andere Fassung verschwunden sein.
      if (!still()) return;
      await host.remove(card.roomId, card.id);
    } on PluginException {
      // Die Karte ist ohnehin überholt.
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Entfernt eine gelöschte Aufgabe endgültig. Fremde Karten kann nur ihr
  /// Absender entfernen, dann bleibt eine leere zurück.
  Future<void> purge(Task task) async {
    final board = _boardOf(task);
    final item = _collect()[(board, taskKind, task.key)];
    if (item == null) return;
    if (item.cards.every((c) => c.isOwn || moderates(board))) {
      for (final card in [...item.cards]) {
        await host.remove(board, card.id);
      }
      _drafts.remove((board, taskKind, task.key));
      notifyListeners();
      return;
    }
    await _put(board, taskKind, task.key, {
      for (final key in item.record.keys)
        if (key != F.gone) key: null,
    });
  }

  Future<void> emptyTrash() async {
    for (final task in trash) {
      await purge(task);
    }
  }

  // Erinnern.

  Future<void> setNames(bool value) {
    namesTasks = value;
    notifyListeners();
    return host.write('names', value);
  }

  /// Der Host stellt je Bereich höchstens 200 zu. Was später kommt, rückt nach.
  static const _maxPlanned = 150;

  /// Ob alles da ist. Vorher hieße „fehlt“ nicht, dass es erledigt ist.
  bool get _isComplete =>
      ready &&
      error == null &&
      !isLoading &&
      !hasOlder &&
      _servicesKnown &&
      remotes.every((r) => r.isRead);

  /// Hält die geplanten Erinnerungen auf dem Stand der Aufgaben. Zustellen kann
  /// sie das System auch, wenn Simul zu ist.
  void _remind() {
    if (!restored || isClosed) return;
    final wanted = <(String, DateTime, String)>[];
    for (final task in tasks) {
      final at = task.isOpen ? task.remindAt : null;
      // Nach langer Pause kommt nicht alles auf einmal.
      if (at == null || now.difference(at) > const Duration(hours: 12)) {
        continue;
      }
      if (task.list.origin == Origin.shared &&
          task.who.isNotEmpty &&
          task.who != host.me.id) {
        continue;
      }
      wanted.add((
        task.id,
        at,
        namesTasks ? task.title : 'Eine Aufgabe steht an',
      ));
    }
    wanted.sort((a, b) => a.$2.compareTo(b.$2));
    var changed = false;
    final kept = <String>{};
    for (final (id, at, text) in wanted.take(_maxPlanned)) {
      kept.add(id);
      final known = _planned[id];
      final passed = !at.isAfter(now);
      if (known?.at == at && (passed || known?.text == text)) continue;
      if (known?.at != at) changed = true;
      _planned[id] = (at: at, text: text);
      if (passed) {
        // Erst jetzt erfahren, etwa von einem anderen Gerät.
        host.notify(text);
      } else {
        unawaited(
          host.remind(id, at, text).catchError((Object _) {
            _planned.remove(id);
          }),
        );
      }
    }
    for (final MapEntry(key: id, value: known) in _planned.entries.toList()) {
      if (kept.contains(id)) continue;
      final task = this.task(id);
      if (task == null && !_isComplete) continue;
      changed = true;
      _planned.remove(id);
      if (known.at.isAfter(now)) {
        unawaited(host.cancelReminder(id).catchError((Object _) {}));
      }
    }
    if (!changed) return;
    unawaited(
      host
          .write('planned', {
            for (final MapEntry(:key, :value) in _planned.entries)
              key: value.at.millisecondsSinceEpoch,
          })
          .catchError((Object _) {}),
    );
  }
}
