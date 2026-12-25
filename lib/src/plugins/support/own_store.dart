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

  static OwnStore of(PluginHost host) =>
      _stores[host] ??= OwnStore(read: host.read, write: host.write);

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
    _entries.clear();
    _strange.clear();
    _months.clear();
    marks = const [];
    plan = const Plan();
  });
}
