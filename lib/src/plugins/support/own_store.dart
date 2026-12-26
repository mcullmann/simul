import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'plan.dart';

/// Tagebuch und Plan. Beides liegt nur verschlüsselt auf diesem Gerät. Dieses
/// Objekt bekommt mit Absicht nur Lesen und Schreiben der Ablage und nicht den
/// ganzen Host: Es kann nichts senden.
class OwnStore extends ChangeNotifier {
  OwnStore({required this._read, required this._write}) {
    ready = _load();
  }

  static final _stores = Expando<OwnStore>();

  static OwnStore of(PluginHost host) => _stores[host] ??= OwnStore(
    read: (key) => host.read(key, personal: true),
    write: (key, value) => host.write(key, value, personal: true),
  );

  static void close(PluginHost host) {
    _stores[host]?.dispose();
    _stores[host] = null;
  }

  final Future<Object?> Function(String key) _read;
  final Future<void> Function(String key, Object? value) _write;

  /// Endet, wenn die Ablage gelesen ist.
  late final Future<void> ready;
  bool isReady = false;

  /// Lesen ging schief. Dann wird nichts geschrieben, sonst ginge verloren, was
  /// noch da ist.
  String? error;

  final _entries = <String, DiaryEntry>{};

  /// Was diese Fassung von Simul nicht versteht, je Monat. Es bleibt liegen.
  final _strange = <String, List<Object?>>{};
  List<Mark> marks = const [];
  Plan plan = const Plan();

  /// Angefangenes, falls man die Seite ohne Speichern verlässt.
  final _drafts = <String, DiaryEntry>{};
  List<DiaryEntry>? _sorted;
  Future<void> _last = Future.value();
  bool _closed = false;

  DateTime get now => DateTime.now();

  /// Das Neueste zuerst.
  List<DiaryEntry> get entries =>
      _sorted ??= _entries.values.toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  @override
  void notifyListeners() {
    _sorted = null;
    if (!_closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final months = {'all': await _read('diary.months')}
          .texts('all', max: 2000, length: 7);
      for (final month in months) {
        final all = await _read('diary.$month');
        if (all is! List<dynamic>) continue;
        for (final data in all) {
          final entry = data is Map ? DiaryEntry.of(data) : null;
          if (entry == null) {
            (_strange[month] ??= []).add(data);
          } else {
            _entries[entry.id] = entry;
          }
        }
        // Auch leere Monate zählen als bekannt.
        _months.add(month);
      }
      marks = [
        for (final data in {'all': await _read('marks')}.maps('all'))
          ?Mark.of(data),
      ];
      if (await _read('plan') case final Map<dynamic, dynamic> data) {
        plan = Plan.of(data);
      }
      for (final data in {
        'all': await _read('drafts'),
      }.maps('all', max: 1 << 30)) {
        if (DiaryEntry.of(data) case final entry?) _drafts[entry.id] = entry;
      }
      isReady = true;
    } on PluginException catch (e) {
      error = e.message;
    }
    notifyListeners();
  }

  final _months = <String>{};

  /// Schreibt nacheinander, damit keine Fassung eine jüngere überholt.
  Future<void> _change(Future<void> Function() work) {
    final done = _last.then((_) async {
      await ready;
      if (error != null) {
        throw const PluginException(
          'Deine Aufzeichnungen ließen sich nicht lesen. Damit nichts '
          'verloren geht, wird gerade nichts gespeichert. Starte Simul neu.',
        );
      }
      await work();
      notifyListeners();
    });
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  Future<void> _writeMonth(String month, Map<String, DiaryEntry> all) async {
    if (!_months.contains(month)) {
      await _write('diary.months', [..._months, month]);
      _months.add(month);
    }
    await _write('diary.$month', [
      ...?_strange[month],
      for (final entry in all.values)
        if (entry.month == month) entry.toData(),
    ]);
  }

  /// Legt [entry] an oder ersetzt ihn.
  Future<void> save(DiaryEntry entry) => _change(() async {
    final old = _entries[entry.id];
    final all = {..._entries, entry.id: entry};
    await _writeMonth(entry.month, all);
    _entries[entry.id] = entry;
    if (old != null && old.month != entry.month) {
      await _writeMonth(old.month, all);
    }
  });

  Future<void> remove(DiaryEntry entry) => _change(() async {
    await _writeMonth(entry.month, {..._entries}..remove(entry.id));
    _entries.remove(entry.id);
  });

  /// Ein angefangener, noch nie gespeicherter Eintrag.
  DiaryEntry? get unsaved =>
      _drafts.values.where((d) => !_entries.containsKey(d.id)).firstOrNull;

  DiaryEntry? draftOf(DiaryEntry entry) => _drafts[entry.id];

  Future<void> keepDraft(DiaryEntry entry) => _change(() async {
    _drafts[entry.id] = entry;
    await _writeDrafts();
  });

  Future<void> dropDraft(String id) => _change(() async {
    if (_drafts.remove(id) != null) await _writeDrafts();
  });

  Future<void> _writeDrafts() => _write(
    'drafts',
    _drafts.isEmpty
        ? null
        : [for (final entry in _drafts.values) entry.toData()],
  );

  /// Alles aus „Für dich“ zum Aufbewahren.
  Map<String, dynamic> backup() => {
    'simul': _backupName,
    'v': 1,
    'entries': [
      ..._strange.values.expand((all) => all),
      for (final entry in entries) entry.toData(),
    ],
    'marks': [for (final mark in marks) mark.toData()],
    'plan': plan.toData(),
  };

  /// Holt eine Sicherung zurück und liefert, wie viele Einträge neu sind.
  /// Vorhandenes bleibt: Einträge kommen dazu, einen Plan ersetzt sie nur, wenn
  /// es noch keinen gibt.
  Future<int> restore(Map<dynamic, dynamic> data) async {
    if (data['simul'] != _backupName) {
      throw const PluginException('Das ist keine Sicherung aus „Für dich“.');
    }
    var count = 0;
    await _change(() async {
      final fresh = <String, DiaryEntry>{
        for (final item in data.maps('entries', max: 1 << 30))
          if (DiaryEntry.of(item) case final entry?
              when !_entries.containsKey(entry.id))
            entry.id: entry,
      };
      final all = {..._entries, ...fresh};
      for (final month in {for (final entry in fresh.values) entry.month}) {
        await _writeMonth(month, all);
      }
      _entries.addAll(fresh);
      count = fresh.length;
      final known = {for (final mark in marks) mark.id};
      final added = [
        ...marks,
        for (final item in data.maps('marks', max: 1000))
          if (Mark.of(item) case final mark? when known.add(mark.id)) mark,
      ];
      if (added.length > marks.length) {
        await _write('marks', [for (final mark in added) mark.toData()]);
        marks = added;
      }
      final other = Plan.of(data.child('plan'));
      if (plan.isEmpty && !other.isEmpty) {
        await _write('plan', other.toData());
        plan = other;
      }
    });
    return count;
  }

  static const _backupName = 'fuer-dich';

  Future<void> setMarks(List<Mark> all) => _change(() async {
    await _write('marks', [for (final mark in all) mark.toData()]);
    marks = all;
  });

  Future<void> setPlan(Plan value) => _change(() async {
    await _write('plan', value.isEmpty ? null : value.toData());
    plan = value;
  });

  /// Entfernt Tagebuch, Merkmale und Plan von diesem Gerät.
  Future<void> clear() => _change(() async {
    for (final month in _months.toList()) {
      await _write('diary.$month', null);
    }
    await _write('diary.months', null);
    await _write('marks', null);
    await _write('plan', null);
    await _write('drafts', null);
    _drafts.clear();
    _entries.clear();
    _strange.clear();
    _months.clear();
    marks = const [];
    plan = const Plan();
  });
}
