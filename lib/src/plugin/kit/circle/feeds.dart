import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api.dart';
import '../data.dart';
import '../dav.dart';
import '../ical.dart';
import '../when.dart';
import 'ics.dart';
import 'occasion.dart';
import 'store.dart';

/// Ein eingebundener Kalender dieses Geräts.
class CalendarFeed {
  CalendarFeed._(this.service);

  final PluginService service;

  /// Welche Kalender eines CalDAV-Zugangs gezeigt werden.
  List<DavCalendar> chosen = const [];
  bool shown = true;

  /// Wann er zuletzt gelesen wurde.
  DateTime? at;
  String? error;
  List<String> hints = const [];
  bool isLoading = false;
  List<Happening> _all = const [];

  String get name => service.name;
  int get count => _all.length;

  /// Ob noch zu wählen ist, was gezeigt wird.
  bool get needsChoice => service.kind == ServiceKind.caldav && chosen.isEmpty;
}

/// Zeigt eigene fremde Kalender (Abo oder CalDAV) neben denen des Kreises. Was
/// darin steht, bleibt auf diesem Gerät. Gelesen wird, wenn der Bereich offen
/// ist und der letzte Stand älter als [_fresh] ist.
mixin ForeignCalendars on CircleStore {
  static const _kinds = {ServiceKind.ics, ServiceKind.caldav};
  static const _fresh = Duration(hours: 6);

  /// So viel wird gemerkt, je Kalender.
  static const _maxKept = 1000;
  static const _daysBack = 31;
  static const _daysAhead = 400;

  final _feeds = <String, CalendarFeed>{};
  StreamSubscription<List<PluginService>>? _services;

  List<CalendarFeed> get feeds => _feeds.values.toList();

  @override
  Iterable<Happening> foreign(DateTime from, DateTime to) sync* {
    for (final feed in _feeds.values) {
      if (!feed.shown) continue;
      for (final next in feed._all) {
        if (next.day.isAfter(to)) continue;
        if (next.occasion.lastOn(next.day).isBefore(from)) continue;
        yield next;
      }
    }
  }

  @override
  Future<void> restore() async {
    await super.restore();
    final kept = switch (await host.read('feeds')) {
      final Map<dynamic, dynamic> map => map,
      _ => const <dynamic, dynamic>{},
    };
    final first = Completer<void>();
    _services = host.services().listen(
      (all) {
        _use([
          for (final service in all)
            if (_kinds.contains(service.kind)) service,
        ], first.isCompleted ? const {} : kept);
        if (!first.isCompleted) first.complete();
      },
      onError: (Object _) {
        if (!first.isCompleted) first.complete();
      },
    );
  }

  @override
  void dispose() {
    unawaited(_services?.cancel());
    super.dispose();
  }

  void _use(List<PluginService> services, Map<dynamic, dynamic> kept) {
    final before = _feeds.length;
    final ids = {for (final service in services) service.id};
    // Wer einen Dienst trennt, will auch dessen Termine nicht mehr hier haben.
    _feeds.removeWhere((id, _) => !ids.contains(id));
    var changed = _feeds.length != before;
    for (final service in services) {
      final old = _feeds[service.id];
      if (old != null && old.service == service) continue;
      changed = true;
      final feed = _feeds[service.id] = CalendarFeed._(service);
      if (old != null) {
        feed
          ..chosen = old.chosen
          ..shown = old.shown;
        _keepEvents(feed, [for (final next in old._all) _pack(next)]);
      } else {
        _load(feed, kept.child(service.id));
      }
    }
    if (!changed) return;
    _saveFeeds();
    notifyListeners();
  }

  void _load(CalendarFeed feed, Map<dynamic, dynamic> data) {
    feed
      ..shown = !data.flag('hidden')
      ..at = data.time('at')
      ..chosen = [
        for (final one in data.maps('chosen', max: 100))
          if (one.text('path', 2000) case final path when path.isNotEmpty)
            DavCalendar(path, one.text('name', 60)),
      ];
    _keepEvents(feed, data.maps('events', max: _maxKept));
  }

  static Map<String, dynamic> _pack(Happening next) => {
    ...next.occasion.toData(),
    'key': next.key,
  };

  void _keepEvents(CalendarFeed feed, Iterable<Map<dynamic, dynamic>> events) {
    feed._all = [
      for (final data in events)
        if (Occasion.of(data) case final occasion?)
          Happening.foreign(
            data.text('key', keyLength),
            occasion,
            occasion.day,
            source: feed.name,
          ),
    ];
  }

  void _saveFeeds() => keep(
    'feeds',
    _feeds.isEmpty
        ? null
        : {
            for (final feed in _feeds.values)
              feed.service.id: {
                if (!feed.shown) 'hidden': true,
                'at': ?feed.at?.millisecondsSinceEpoch,
                'chosen': [
                  for (final one in feed.chosen)
                    {'path': one.path, 'name': one.name},
                ],
                'events': [for (final next in feed._all) _pack(next)],
              },
          },
  );

  /// Der Nutzer trennt den Dienst. Seine Termine müssen vom Gerät.
  Future<void> forgetFeed(String serviceId) async {
    if (_feeds.remove(serviceId) != null) notifyListeners();
    // Auch, wenn der Bereich noch nicht geladen hat.
    final kept = await host.read('feeds');
    if (kept is! Map<dynamic, dynamic> || !kept.containsKey(serviceId)) return;
    await host.write('feeds', {...kept}..remove(serviceId));
  }

  void showFeed(CalendarFeed feed, bool shown) {
    feed.shown = shown;
    _saveFeeds();
    notifyListeners();
  }

  /// Was sich aus [feed] für alle übernehmen lässt.
  List<IcsOffer> offersFrom(CalendarFeed feed) => [
    for (final next in feed._all)
      if (!next.occasion.lastOn(next.day).isBefore(dayOf(now)))
        IcsOffer(next.key, next.occasion),
  ];

  Future<List<DavCalendar>> calendarsOf(CalendarFeed feed) =>
      CalDav(host, feed.service.id).calendars();

  Future<void> chooseCalendars(CalendarFeed feed, List<DavCalendar> chosen) {
    feed.chosen = chosen;
    if (chosen.isEmpty) feed._all = const [];
    _saveFeeds();
    notifyListeners();
    return readFeed(feed);
  }

  /// Der Bereich ist zu sehen: Veraltetes neu lesen.
  @override
  void opened() {
    super.opened();
    for (final feed in feeds) {
      final at = feed.at;
      if (at != null && now.difference(at).abs() < _fresh) continue;
      unawaited(readFeed(feed));
    }
  }

  Future<void> readFeed(CalendarFeed feed) async {
    if (feed.isLoading || feed.needsChoice) return;
    feed.isLoading = true;
    notifyListeners();
    final from = addDays(dayOf(now), -_daysBack);
    final to = addDays(dayOf(now), _daysAhead);
    final chosen = feed.chosen;
    try {
      final List<int> bytes;
      List<String>? parts;
      if (feed.service.kind == ServiceKind.caldav) {
        bytes = const [];
        var size = 0;
        parts = [];
        final dav = CalDav(host, feed.service.id);
        for (final calendar in chosen) {
          for (final part in await dav.events(calendar.path, from, to)) {
            size += part.length;
            if (size > CalDav.maxBytes) {
              throw const PluginException(CalDav.tooLarge);
            }
            parts.add(part);
          }
        }
      } else {
        final answer = await host.request(
          feed.service.id,
          const ServiceRequest(
            '',
            headers: {'accept': 'text/calendar, */*;q=0.5'},
          ),
        );
        if (!answer.ok) {
          throw PluginException(
            'Der Kalender antwortet mit Fehler ${answer.status}.',
          );
        }
        bytes = answer.bytes;
      }
      final read = await readCalendar((
        bytes: bytes,
        parts: parts,
        from: from,
        to: to,
        max: _maxKept,
      ));
      if (isClosed || !identical(_feeds[feed.service.id], feed)) return;
      _keepEvents(feed, read.events);
      feed
        ..hints = read.hints
        ..error = null
        ..at = now;
    } on PluginException catch (e) {
      feed.error = e.message;
    } on FormatException catch (e) {
      feed.error = e.message;
    } finally {
      feed.isLoading = false;
      if (!isClosed) {
        if (feed.error == null) _saveFeeds();
        notifyListeners();
      }
    }
    // Inzwischen anders gewählt: noch einmal.
    if (!isClosed && !identical(chosen, feed.chosen)) await readFeed(feed);
  }
}

typedef CalendarTask = ({
  List<int> bytes,

  /// Einzelne Dateien von einem CalDAV-Server. `null`: Es zählt `bytes`.
  List<String>? parts,
  DateTime from,
  DateTime to,
  int max,
});
typedef CalendarText = ({
  List<Map<String, dynamic>> events,
  List<String> hints,
});

/// Rechnet eine Kalenderdatei in einzelne Termine um. Große laufen nebenher,
/// damit die Oberfläche nicht stockt.
Future<CalendarText> readCalendar(CalendarTask task) async {
  final size = (task.parts ?? const []).fold(
    task.bytes.length,
    (sum, p) => sum + p.length,
  );
  if (size > 20 * 1024 * 1024) {
    throw const FormatException('Der Kalender ist zu groß.');
  }
  return size > 100 * 1024 ? compute(_flatten, task) : _flatten(task);
}

CalendarText _flatten(CalendarTask task) {
  final events = <Map<String, dynamic>>[];
  final hints = <String>{};
  final files = <IcsFile>[];
  final parts = task.parts;
  if (parts == null) files.add(IcsFile.parseBytes(task.bytes));
  // Auf einem Server liegt je Termin eine Datei. Eine kaputte hält die anderen
  // nicht auf.
  for (final part in (parts ?? const <String>[]).take(IcsFile.maxEvents)) {
    try {
      files.add(IcsFile.parse(part));
    } on FormatException {
      hints.add('Einzelne Termine waren nicht lesbar.');
    }
  }
  for (final file in files) {
    hints.addAll(file.hints);
    for (final hit in file.between(task.from, task.to, max: task.max + 1)) {
      events.add({
        ...occasionOf(hit).toData(),
        'key': icsKey('${hit.event.uid} ${hit.start.toIso8601String()}'),
      });
    }
  }
  events.sort((a, b) => '${a['day']}'.compareTo('${b['day']}'));
  if (events.length > task.max) {
    hints.add('Es sind nur die nächsten ${task.max} Termine dabei.');
  }
  return (events: events.take(task.max).toList(), hints: hints.toList());
}
