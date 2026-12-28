import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'ride.dart';
import 'store.dart';

/// Ein Halt mit Uhrzeit. [strong]: Hier beginnt oder endet die Fahrt.
typedef Stop = ({
  String time,

  /// Geschätzt, nicht angegeben.
  bool about,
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
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final hasAbout = stops.any((stop) => stop.about);
    // Die Zeitspalte wächst mit der Schrift. Ist sie sehr groß, steht die Zeit
    // über dem Ort.
    final stacked = scale > 1.3;
    final width = (hasAbout ? 80 : 46) * scale;
    Widget time(Stop stop) => Text(
      stop.about ? 'etwa ${stop.time}' : stop.time,
      style: TextStyle(
        color: stop.strong ? skin.text : skin.textMuted,
        fontSize: 15,
        height: 1.35,
        fontWeight: stop.strong ? FontWeight.w700 : null,
      ),
    );
    return Column(
      children: [
        for (final (i, stop) in stops.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!stacked) SizedBox(width: width, child: time(stop)),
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
                        if (stacked) time(stop),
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

/// Ein Halt zur Zeit [minutes]. Geschätztes steht auf fünf Minuten da.
Stop _stop(
  int minutes,
  String place, {
  bool about = false,
  bool strong = false,
  bool mine = false,
}) {
  const day = 24 * 60;
  final time = about ? (minutes / 5).round() * 5 : minutes;
  return (
    time: showMinutes(time % day),
    about: about,
    place: place,
    note: time < day ? null : 'am Tag danach',
    strong: strong,
    mine: mine,
  );
}

/// Die Halte einer Richtung mit geschätzten Zeiten. Mit [full] alle, sonst nur
/// Anfang und Ende.
List<Stop> stopsOf(Leg leg, {bool full = false}) {
  final route = leg.route;
  return [
    for (final (i, place) in route.indexed)
      if (full || i == 0 || i == route.length - 1)
        _stop(
          leg.after(lengthOf(route.take(i + 1).toList())),
          full ? showPlace(place) : place.name,
          about: i > 0,
          strong: i == 0 || i == route.length - 1,
        ),
  ];
}

/// Die Strecke aus Sicht von jemandem, der mitfährt.
List<Stop> stopsFor(Fit fit, PluginPlace from, PluginPlace to) {
  final leg = fit.leg;
  final (first, last) = (leg.route.first, leg.route.last);
  bool same(PluginPlace a, PluginPlace b) => a.distanceTo(b) < 3;
  return [
    if (!same(first, from)) _stop(leg.start, first.name),
    _stop(
      same(first, from) ? leg.start : fit.pickup,
      from.name,
      about: !same(first, from),
      strong: true,
      mine: true,
    ),
    _stop(fit.dropoff, to.name, about: true, strong: true, mine: true),
    if (!same(last, to)) _stop(leg.arrival, last.name, about: true),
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
    final off = next.isNotEmpty && value.off.contains(dayOf(next.first));
    final day = search.day;
    final free = fit == null ? null : ride.freeOn(value, leg, day: day);
    // Bei großer Schrift steht der Preis unter der Strecke.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final line = RouteLine(
      fit == null ? stopsOf(leg) : stopsFor(fit, search.from!, search.to!),
    );
    final price = RidePrice(
      ride: ride,
      share: fit?.share ?? 1,
      isTooDear: ride.isTooDear(value),
    );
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
        if (stacked) ...[
          line,
          const SizedBox(height: 8),
          price,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: line),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: price,
              ),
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
                free == null
                    ? ride.seats(value)
                    : free == 1
                    ? '1 Platz frei'
                    : '$free Plätze frei',
                if (fit != null) showDetour(fit, ride),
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
  const RidePrice({
    super.key,
    required this.ride,
    this.share = 1,
    this.isTooDear = false,
  });

  final Ride ride;
  final double share;

  /// Mehr, als ohne Genehmigung erlaubt ist.
  final bool isTooDear;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final cents = partOf(ride.cents, share);
    final notes = [
      if (isTooDear) 'zu hoch',
      if (cents != ride.cents) 'anteilig',
      if (ride.back != null && ride.cents > 0) 'je Richtung',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          ride.cents == 0 ? 'Kostenlos' : showCents(cents),
          style: TextStyle(
            color: isTooDear ? skin.danger : skin.text,
            fontSize: ride.cents == 0 ? 15 : 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        for (final note in notes)
          Text(note, style: TextStyle(color: skin.textMuted, fontSize: 13)),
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
    final length =
        '${ride.km == null ? 'Etwa ' : ''}${ride.length(value).round()} km'
        '${ride.km == null ? '' : ' laut Fahrer'}';
    final start = legs.first.start;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            // Bei großer Schrift rückt der Preis darunter.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  '$length, etwa '
                  '${showDuration(legs.first.arrival - start)}',
                  style: TextStyle(color: skin.textMuted, height: 1.6),
                ),
                RidePrice(
                  ride: ride,
                  share: fit?.share ?? 1,
                  isTooDear: ride.isTooDear(value),
                ),
              ],
            ),
          ),
          for (final leg in legs) ...[
            const SizedBox(height: 12),
            if (legs.length > 1) ...[
              Text(
                leg.isBack
                    ? 'Rückfahrt ${Ride.backDay(start, ride.back!)}'
                    : 'Hinfahrt',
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
            ride.km == null
                ? 'Ankunft und Länge sind auf dem Gerät geschätzt, ohne Verkehr.'
                : 'Die Länge nennt der Fahrer, die Zeiten sind geschätzt, ohne '
                      'Verkehr.',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Warnt vor einer Beteiligung, für die eine Genehmigung nötig wäre.
class TooDear extends StatelessWidget {
  const TooDear({super.key, required this.round});

  final Round round;

  @override
  Widget build(BuildContext context) {
    final ride = Ride.of(round);
    if (ride == null || !ride.isTooDear(round)) return const SizedBox.shrink();
    return Notice(
      key: const Key('ride-too-dear'),
      strong: true,
      icon: Icons.warning_amber_rounded,
      title: 'Diese Beteiligung ist zu hoch',
      text:
          'Verlangt werden ${showCents(ride.cents)} je Person und Richtung. '
          'Ohne Genehmigung sind hier in Deutschland höchstens '
          '${showCents(ride.limit(round))} erlaubt, zusammen $centsPerKm Cent '
          'je Kilometer, gerechnet mit '
          '${ride.km == null ? 'der Luftlinie' : 'der Länge laut Fahrer'}. '
          'Sei vorsichtig und zahl nichts vorab.',
    );
  }
}

/// Wofür man selbst angefragt hat.
class OwnAsk extends StatelessWidget {
  const OwnAsk({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  @override
  Widget build(BuildContext context) {
    final ask = store.asked(round) == null
        ? null
        : RideAsk.of(store.ownAsk(round));
    if (ask == null) return const SizedBox.shrink();
    return Panel(
      key: const Key('ride-own-ask'),
      title: 'Deine Mitfahrt',
      child: Text(
        ask.lines(round.value).join('\n'),
        style: TextStyle(color: context.skin.text, height: 1.4),
      ),
    );
  }
}

/// Wo jemand ein- und aussteigt. Sieht nur der Fahrer.
class Passengers extends StatelessWidget {
  const Passengers({super.key, required this.store, required this.round});

  final RideStore store;
  final Entry<Round> round;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final guests = [
      for (final user in store.guestsOf(round))
        if (store.askOf(round.key, user.id) case (:final note, :final more)
            when note.isNotEmpty || RideAsk.of(more) != null)
          user,
    ];
    if (guests.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Ein- und Ausstieg'),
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

/// Die nächsten Tage einer regelmäßigen Fahrt mit den freien Plätzen. Der
/// Fahrer lässt hier einzelne ausfallen, die anderen sehen es.
class RideDays extends StatelessWidget {
  const RideDays({
    super.key,
    required this.store,
    required this.round,
    required this.asText,
  });

  final RideStore store;
  final Entry<Round> round;

  /// Siehe `RoundArea.asText`.
  final String Function(Round round) asText;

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
    await attempt(
      context,
      () => store.setOff(round, day, off: runs, asText: asText),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ride = Ride.of(round.value);
    final days = Ride.days(round.value, store.now);
    if (ride == null || days.isEmpty) return const SizedBox.shrink();
    final value = round.value;
    final parts = ride.parts(value, Way.both);
    final varies = parts.map((part) => value.freeIn({part})).toSet().length > 1;
    if (!round.isOwn && !varies && !days.any(value.off.contains)) {
      return const SizedBox.shrink();
    }
    String seats(DateTime day) {
      final legs = ride.legs(value);
      final free = [for (final leg in legs) ride.freeOn(value, leg, day: day)];
      return free.toSet().length == 1
          ? '${free.first} frei'
          : 'hin ${free.first}, zurück ${free.last} frei';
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
                if (!value.off.contains(day) case final runs)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            runs
                                ? '${showDay(day, now: store.now)} · '
                                      '${seats(day)}'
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
