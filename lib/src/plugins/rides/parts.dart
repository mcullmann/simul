import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'ride.dart';
import 'store.dart';

/// Ein Halt mit Uhrzeit. [strong]: Hier beginnt oder endet die Fahrt.
typedef Stop = ({
  String time,
  String place,
  String? note,
  bool strong,
  bool mine,
});

/// Eine Strecke von oben nach unten: links die Zeit, daneben der Ort.
class RouteLine extends StatelessWidget {
  const RouteLine(this.stops, {super.key});

  final List<Stop> stops;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    // Die Zeitspalte wächst mit der Schriftgröße des Geräts.
    final width = MediaQuery.textScalerOf(context).scale(46);
    return Column(
      children: [
        for (final (i, stop) in stops.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: width,
                  child: Text(
                    stop.time,
                    style: TextStyle(
                      color: stop.strong ? skin.text : skin.textMuted,
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: stop.strong ? FontWeight.w700 : null,
                    ),
                  ),
                ),
                SizedBox(
                  width: 26,
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      painter: _Track(
                        color: skin.accent,
                        ground: skin.surface,
                        first: i == 0,
                        last: i == stops.length - 1,
                        filled: stop.mine,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: i == stops.length - 1 ? 0 : 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.place,
                          style: TextStyle(
                            color: stop.strong || stop.mine
                                ? skin.text
                                : skin.textMuted,
                            fontSize: 15,
                            height: 1.35,
                            fontWeight: stop.strong || stop.mine
                                ? FontWeight.w600
                                : null,
                          ),
                        ),
                        if (stop.note case final note?)
                          Text(
                            note,
                            style: TextStyle(
                              color: skin.textMuted,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Track extends CustomPainter {
  const _Track({
    required this.color,
    required this.ground,
    required this.first,
    required this.last,
    required this.filled,
  });

  final Color color;
  final Color ground;
  final bool first;
  final bool last;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    const center = Offset(9, 10);
    final line = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    if (!first) canvas.drawLine(const Offset(9, 0), center, line);
    if (!last) canvas.drawLine(center, Offset(9, size.height), line);
    canvas
      ..drawCircle(center, 5, Paint()..color = filled ? color : ground)
      ..drawCircle(center, 5, line);
  }

  @override
  bool shouldRepaint(_Track old) =>
      old.color != color ||
      old.ground != ground ||
      old.first != first ||
      old.last != last ||
      old.filled != filled;
}

String _clock(int minutes) => showMinutes(minutes % (24 * 60));
String _around(int minutes) => _clock((minutes / 5).round() * 5);

/// Die Halte einer Richtung mit geschätzten Zeiten. Mit [full] alle, sonst nur
/// Anfang und Ende. [people] stehen dort, wo sie ein- und aussteigen.
List<Stop> stopsOf(Leg leg, {bool full = false}) {
  final route = leg.route;
  final stops = <Stop>[];
  for (final (i, place) in route.indexed) {
    final end = i == 0 || i == route.length - 1;
    if (!full && !end) continue;
    final time = leg.start + minutesFor(lengthOf(route.take(i + 1).toList()));
    stops.add((
      time: i == 0 ? _clock(time) : _around(time),
      place: full ? showPlace(place) : place.name,
      note: null,
      strong: end,
      mine: false,
    ));
  }
  return stops;
}

/// Die Strecke aus Sicht von jemandem, der mitfährt.
List<Stop> stopsFor(Fit fit, PluginPlace from, PluginPlace to) {
  final route = fit.leg.route;
  final end = stopsOf(fit.leg).last;
  bool same(PluginPlace a, PluginPlace b) => a.distanceTo(b) < 3;
  return [
    if (!same(route.first, from))
      (
        time: _clock(fit.leg.start),
        place: route.first.name,
        note: null,
        strong: false,
        mine: false,
      ),
    (
      time: same(route.first, from)
          ? _clock(fit.leg.start)
          : _around(fit.pickup),
      place: from.name,
      note: null,
      strong: true,
      mine: true,
    ),
    (
      time: _around(fit.dropoff),
      place: to.name,
      note: null,
      strong: true,
      mine: true,
    ),
    if (!same(route.last, to))
      (
        time: end.time,
        place: route.last.name,
        note: null,
        strong: false,
        mine: false,
      ),
  ];
}

/// Eine Fahrt in einer Liste.
class RideBody extends StatelessWidget {
  const RideBody({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = round.value;
    final ride = Ride.of(value);
    if (ride == null) return Text(value.title);
    final search = store.search;
    final fit = round.isOwn ? null : search.match(value, store.now).fit;
    final leg = fit?.leg ?? ride.legs(value).first;
    final next = value.isRegular ? Ride.days(value, store.now) : const [];
    final off = next.isNotEmpty && ride.off.contains(dayOf(next.first));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (value.isRegular || leg.isBack) ...[
          Text(
            [
              if (value.isRegular) showWeekdays(value.days),
              if (leg.isBack) 'Rückfahrt',
              if (off) 'fällt ${showDayNear(next.first, store.now)} aus',
            ].join(' · '),
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 6),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: RouteLine(
                fit == null
                    ? stopsOf(leg)
                    : stopsFor(fit, search.from!, search.to!),
              ),
            ),
            const SizedBox(width: 12),
            RidePrice(ride: ride, share: fit?.share ?? 1),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            store.host.avatar(round.sender, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Facts([
                round.isOwn ? 'Von dir' : shortName(round.sender),
                showSeats(value),
                if (fit != null)
                  fit.onTheWay
                      ? 'liegt auf dem Weg'
                      : 'etwa ${fit.detour.round()} km Umweg',
                if (ride.back != null && !leg.isBack)
                  'zurück ${showMinutes(ride.back!)}',
                if (ride.extras.contains(RideExtra.smokeFree)) 'rauchfrei',
                if (store.boards.length > 1) store.board(round.boardId)?.name,
              ]),
            ),
          ],
        ),
      ],
    );
  }
}

/// Die Beteiligung, für einen Teil der Strecke anteilig.
class RidePrice extends StatelessWidget {
  const RidePrice({super.key, required this.ride, this.share = 1});

  final Ride ride;
  final double share;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final cents = partOf(ride.cents, share);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          ride.cents == 0 ? 'Kostenlos' : showCents(cents),
          style: TextStyle(
            color: skin.text,
            fontSize: ride.cents == 0 ? 15 : 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (cents != ride.cents)
          Text(
            'anteilig',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
      ],
    );
  }
}

/// Strecke auf der Seite einer Fahrt: Hinfahrt und Rückfahrt, für den Fahrer mit
/// allen, die ein- und aussteigen.
class RideRoute extends StatelessWidget {
  const RideRoute({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = round.value;
    final ride = Ride.of(value);
    if (ride == null) return const SizedBox.shrink();
    final search = store.search;
    final fit = round.isOwn ? null : search.match(value, store.now).fit;
    final legs = ride.legs(value);
    final km = lengthOf(ride.route(value));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'Etwa ${km.round()} km, ${showDuration(minutesFor(km))}',
                  style: TextStyle(color: skin.textMuted, height: 1.6),
                ),
              ),
              RidePrice(ride: ride, share: fit?.share ?? 1),
            ],
          ),
          for (final leg in legs) ...[
            const SizedBox(height: 12),
            if (legs.length > 1) ...[
              Text(
                leg.isBack ? 'Rückfahrt' : 'Hinfahrt',
                style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
            ],
            RouteLine(
              fit != null && fit.leg.isBack == leg.isBack
                  ? stopsFor(fit, search.from!, search.to!)
                  : stopsOf(leg, full: true),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Ankunft und Länge sind auf dem Gerät geschätzt, ohne Verkehr.',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Wer mitfährt und wo jemand ein- und aussteigt. Sieht nur der Fahrer.
class Passengers extends StatelessWidget {
  const Passengers({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final guests = store.guestsOf(round);
    if (guests.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Fahren mit'),
        for (final user in guests)
          Panel(
            key: Key('guest-${user.id}'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                store.host.avatar(user, size: 36),
                const SizedBox(width: 12),
                Expanded(child: _guest(skin, user)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _guest(SkinTokens skin, PluginUser user) {
    final said = store.askOf(round.key, user.id);
    final seats = store.seatsOf(round.key, user.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          seats > 1 ? '${shortName(user)}, $seats Personen' : shortName(user),
          style: TextStyle(color: skin.text, fontWeight: FontWeight.w600),
        ),
        for (final line
            in RideAsk.of(said.more)?.lines(round.value) ?? const <String>[])
          Text(line, style: TextStyle(color: skin.text, height: 1.4)),
        if (said.note.isNotEmpty)
          EmojiText(
            said.note,
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
      ],
    );
  }
}

/// Die nächsten Tage einer regelmäßigen Fahrt. Der Fahrer lässt hier einzelne
/// ausfallen, die anderen sehen es.
class RideDays extends StatelessWidget {
  const RideDays({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  Future<void> _change(BuildContext context, DateTime day, bool runs) async {
    final when = showDay(day, now: store.now);
    if (runs) {
      final sure = await confirm(
        context,
        title: 'Fahrt am $when ausfallen lassen?',
        text: 'Es steht dann an der Tafel. Wer mitfährt, liest es im Gespräch.',
        action: 'Fällt aus',
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(context, () => store.setOff(round, day, off: runs));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ride = Ride.of(round.value);
    final days = Ride.days(round.value, store.now);
    if (ride == null || days.isEmpty) return const SizedBox.shrink();
    if (!round.isOwn && !days.any((day) => ride.off.contains(day))) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Nächste Fahrten'),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final day in days)
                if (!ride.off.contains(day) case final runs)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            runs
                                ? showDay(day, now: store.now)
                                : '${showDay(day, now: store.now)} fällt aus',
                            style: TextStyle(
                              color: runs ? skin.text : skin.textMuted,
                            ),
                          ),
                        ),
                        if (round.isOwn)
                          TextButton(
                            key: Key('off-${day.month}-${day.day}'),
                            onPressed: () => _change(context, day, runs),
                            child: Text(runs ? 'Fällt aus' : 'Findet statt'),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
