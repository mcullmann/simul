import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'ride.dart';

/// Eine gemerkte Suche. Sie liegt nur auf diesem Gerät: Weder der Server noch
/// die Mitglieder der Tafeln erfahren davon.
class RideAlert {
  RideAlert(this.id, this.search, this.at, this.told);

  final String id;
  final RideSearch search;

  /// Seit wann. Ohne festen Tag gilt sie [life] lang.
  final DateTime at;
  static const life = Duration(days: 60);

  bool isOver(DateTime now) => switch (search.day) {
    final day? => day.isBefore(dayOf(now)),
    null => now.difference(at) > life,
  };

  /// Fahrten, die schon gemeldet oder beim Merken schon da waren.
  final Set<String> told;
}

/// Runden, dazu die laufende und die gemerkten Suchen und das eigene Auto.
class RideStore extends RoundStore {
  RideStore(super.host)
    // Start und Ziel gehen den Server nichts an.
    : super(fits: rideFits, maxAsk: 4, groupName: (_) => 'Fahrt');

  static const maxAlerts = 10;

  @override
  Round? readRound(PluginCard card) => switch (super.readRound(card)) {
    final round? => Ride.read(round),
    null => null,
  };

  @override
  Set<String> partsOf(Round round, [Map<dynamic, dynamic>? more]) {
    final ride = Ride.of(round);
    if (ride == null) return const {};
    final ask = more == null ? null : RideAsk.of(more);
    return ride.parts(round, ask?.way ?? Way.both, ask?.days ?? const {});
  }

  /// Wo jemand einsteigt und das Kennzeichen braucht nach der Fahrt niemand.
  @override
  Duration get keeps => const Duration(days: 1);
  @override
  bool get clearsMeet => true;

  /// Hin und zurück gehen oft an verschiedenen Tagen.
  @override
  bool get manyWishes => true;

  /// Was gerade gesucht wird. Eine Anfrage beginnt damit.
  RideSearch search = const RideSearch();
  RideSort sort = RideSort.time;
  List<RideAlert> alerts = [];

  /// Auto und Kennzeichen der letzten eigenen Fahrt.
  String car = '';

  void look(RideSearch search) {
    this.search = search;
    notifyListeners();
  }

  void order(RideSort sort) {
    this.sort = sort;
    notifyListeners();
  }

  @override
  Future<void> restore() async {
    if (await host.read('rides.alerts') case final List<dynamic> all) {
      for (final json in all.whereType<Map<dynamic, dynamic>>()) {
        final search = RideSearch.of(json.child('search'));
        if (search == null) continue;
        alerts.add(
          RideAlert(json.text('id', 40), search, json.time('at') ?? now, {
            ...json.texts('told', max: 300, length: 300),
          }),
        );
      }
    }
    if (await host.read('rides.car') case final String text) car = text;
    await super.restore();
  }

  void _saveAlerts() => unawaited(
    host
        .write('rides.alerts', [
          for (final alert in alerts)
            {
              'id': alert.id,
              'search': alert.search.toData(),
              'at': alert.at.millisecondsSinceEpoch,
              'told': alert.told.skip(max(0, alert.told.length - 300)).toList(),
            },
        ])
        .catchError((Object _) {}),
  );

  Future<void> keepCar(String car) async {
    if (car == this.car) return;
    this.car = car;
    await host.write('rides.car', car.isEmpty ? null : car);
    notifyListeners();
  }

  /// Was gerade zu [search] passt, ohne Eigenes.
  Iterable<Entry<Round>> hits(RideSearch search) => rounds.where(
    (round) => !round.isOwn && search.match(round.value, now).shown,
  );

  RideAlert? alertFor(RideSearch search) => alerts
      .where((a) => '${a.search.toData()}' == '${search.toData()}')
      .firstOrNull;

  void remember(RideSearch search) {
    if (!search.hasRoute || alertFor(search) != null) return;
    if (alerts.length >= maxAlerts) {
      throw const PluginException(
        'Mehr als $maxAlerts Suchen merkt sich Simul nicht. Entferne zuerst '
        'eine.',
      );
    }
    alerts.add(
      RideAlert(newKey(), search, now, {
        for (final hit in hits(search)) hit.id,
      }),
    );
    _saveAlerts();
    notifyListeners();
  }

  void forget(RideAlert alert) {
    alerts.remove(alert);
    _saveAlerts();
    notifyListeners();
  }

  @override
  void changed() {
    super.changed();
    if (!restored || !ready || alerts.isEmpty) return;
    final count = alerts.length;
    alerts.removeWhere((alert) => alert.isOver(now));
    final news = <String, Entry<Round>>{};
    for (final alert in alerts) {
      for (final hit in hits(alert.search)) {
        if (alert.told.add(hit.id)) news[hit.id] = hit;
      }
    }
    for (final round in news.values) {
      host.notify('Neue Fahrt: ${round.value.title}, ${round.value.when(now)}');
    }
    if (alerts.length < count || news.isNotEmpty) _saveAlerts();
  }

  /// Lässt eine regelmäßige Fahrt an [day] ausfallen oder doch stattfinden und
  /// schreibt es in die Gruppe.
  Future<void> setOff(
    Entry<Round> entry,
    DateTime day, {
    required bool off,
    required String Function(Round round) asText,
  }) async {
    final today = dayOf(now);
    final days = {
      for (final day in entry.value.off)
        if (!day.isBefore(today)) day,
    };
    if (off) {
      days.add(dayOf(day));
    } else {
      days.remove(dayOf(day));
    }
    final value = entry.value.copyWith(off: days);
    // Die Gruppe bekommt damit auch die neuen Termine.
    await change(entry, value, text: asText(value));
  }
}
