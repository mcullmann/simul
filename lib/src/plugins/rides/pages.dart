import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'ride.dart';

/// Fahrten suchen: von, nach und Tag. Gezeigt wird, was mit einem Umweg geht,
/// den der Fahrer erlaubt.
class RidesPage extends StatefulWidget {
  const RidesPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<RidesPage> createState() => _RidesPageState();
}

class _RidesPageState extends State<RidesPage> {
  static const _area = RideArea();
  late final _store = _area.storeOf(widget.host);
  PluginPlace? _from;
  PluginPlace? _to;
  DateTime? _day;

  double? _detour(Round round) {
    final ride = Ride.of(round);
    if (ride == null || _from == null || _to == null) return null;
    return detourFor(ride.route(round), _from!, _to!);
  }

  bool _shown(Entry<Round> round) {
    final ride = Ride.of(round.value);
    if (ride == null) return false;
    if (_day case final day?) {
      if (!RideWish(to: ride.to, day: day).sameDay(round.value)) return false;
    }
    if (_detour(round.value) case final km?) return km <= ride.detour;
    // Nur eins von beiden angegeben: grob in der Nähe der Strecke.
    if (_from ?? _to case final place?) {
      return ride
          .route(round.value)
          .any((stop) => stop.distanceTo(place) <= ride.detour + 5);
    }
    return true;
  }

  String? _extra(Entry<Round> round) => switch (_detour(round.value)) {
    final km? when km < 3 => 'liegt auf dem Weg',
    final km? => 'etwa ${km.round()} km Umweg',
    null => null,
  };

  @override
  Widget build(BuildContext context) => RoundStart(
    area: _area,
    store: _store,
    builder: (context) {
      final rounds = _store.rounds;
      final shown = rounds.where(_shown).toList();
      final invited = _store.invitedTo;
      return WithAction(
        actionKey: const Key('round-new'),
        label: _area.offerLabel,
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, _area.editRound(_store)),
        child: PageList(
          children: [
            BoardBar(
              key: const Key('round-boards'),
              store: _store,
              words: _area.boards,
            ),
            const SizedBox(height: 10),
            PlaceField(
              host: widget.host,
              value: _from,
              label: 'Von',
              fieldKey: const Key('ride-from'),
              onChanged: (place) => setState(() => _from = place),
            ),
            const SizedBox(height: 10),
            PlaceField(
              host: widget.host,
              value: _to,
              label: 'Nach',
              fieldKey: const Key('ride-to'),
              onChanged: (place) => setState(() => _to = place),
            ),
            const SizedBox(height: 10),
            PickField(
              key: const Key('ride-day'),
              label: 'Tag',
              value: _day == null ? null : showDay(_day!),
              icon: Icons.event_outlined,
              onClear: () => setState(() => _day = null),
              onTap: () async {
                final day = await pickDay(
                  context,
                  now: _store.now,
                  initial: _day,
                  first: _store.now,
                );
                if (day != null) setState(() => _day = day);
              },
            ),
            if (invited.isNotEmpty) ...[
              const Heading('Einladungen'),
              for (final round in invited)
                RoundTile(area: _area, store: _store, round: round),
            ],
            ...roundsByDay(_area, _store, shown, extra: _extra),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: EmptyHint(
                  icon: Icons.directions_car_outlined,
                  text: rounds.isEmpty
                      ? _area.empty
                      : 'Dazu gibt es gerade keine Fahrt. Unter „Gesuche“ '
                            'kannst du einen Platz suchen.',
                ),
              )
            else
              const ListEnd(),
          ],
        ),
      );
    },
  );
}
