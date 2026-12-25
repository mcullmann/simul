import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'ride.dart';

/// Eine gemerkte Suche. Sie liegt nur auf diesem Gerät: Weder der Server noch
/// die Mitglieder der Tafeln erfahren davon.
class RideAlert {
  RideAlert(this.id, this.search, this.told);

  final String id;
  final RideSearch search;

  /// Fahrten, die schon gemeldet oder beim Merken schon da waren.
  final Set<String> told;
}

/// Runden, dazu die laufende und die gemerkten Suchen und das eigene Auto.
class RideStore extends RoundStore {
  RideStore(super.host)
    : super(
        fits: rideFits,
        // Start und Ziel gehen den Server nichts an.
        groupName: (round) => 'Fahrt mit ${shortName(host.me)}',
      );

  static const maxAlerts = 10;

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
          RideAlert(json.text('id', 40), search, {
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
              'told': alert.told.skip(max(0, alert.told.length - 300)).toList(),
            },
        ])
        .catchError((Object _) {}),
  );

  Future<void> keepCar(String car) async {
    if (car == this.car) return;
    this.car = car;
    await host.write('rides.car', car.isEmpty ? null : car);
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
      RideAlert(newKey(), search, {for (final hit in hits(search)) hit.id}),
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
    var dirty = false;
    // Nach dem Tag ist eine gemerkte Suche erledigt.
    alerts.removeWhere((alert) {
      final day = alert.search.day;
      final over = day != null && day.isBefore(dayOf(now));
      dirty |= over;
      return over;
    });
    final news = <String, Entry<Round>>{};
    for (final alert in alerts) {
      for (final hit in hits(alert.search)) {
        if (alert.told.add(hit.id)) news[hit.id] = hit;
      }
    }
    for (final round in news.values) {
      host.notify('Neue Fahrt: ${round.value.title}, ${round.value.when(now)}');
    }
    if (dirty || news.isNotEmpty) _saveAlerts();
  }

  /// Lässt eine regelmäßige Fahrt an [day] ausfallen oder doch stattfinden und
  /// schreibt es in die Gruppe.
  Future<void> setOff(
    Entry<Round> entry,
    DateTime day, {
    required bool off,
  }) async {
    final ride = Ride.of(entry.value)!;
    final today = dayOf(now);
    final days = {
      for (final day in ride.off)
        if (!day.isBefore(today)) day,
    };
    if (off) {
      days.add(dayOf(day));
    } else {
      days.remove(dayOf(day));
    }
    final value = entry.value.copyWith(more: ride.withOff(days).toData());
    await revise(entry, value.toData(), text: entry.card.text);
    if (groupOf(entry) case final group?) {
      await host.sendText(
        group.id,
        off
            ? 'Am ${showDay(day, now: now)} fällt die Fahrt aus.'
            : 'Am ${showDay(day, now: now)} findet die Fahrt doch statt.',
      );
    }
  }
}
