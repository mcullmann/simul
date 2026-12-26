import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'edit_page.dart';
import 'ride.dart';

class RideArea extends RoundArea {
  const RideArea();

  static final _slot = StoreSlot<RoundStore>(
    (host) => RoundStore(host, fits: rideFits, maxAsk: 4),
  );

  @override
  StoreSlot<RoundStore> get slot => _slot;

  @override
  BoardWords get boards => const BoardWords(
    one: 'Tafel',
    many: 'Tafeln',
    newOne: 'Tafel eröffnen',
    icon: Icons.directions_car_outlined,
    headline: 'Gemeinsam fahren',
    intro:
        'Eine Tafel für ein Fest, einen Verein, einen Betrieb oder deine '
        'Gegend. Darauf stehen freie Plätze und wer noch einen braucht.',
    searchLabel: 'Fest, Verein, Betrieb oder Gegend',
    nameHint: 'Sommerfest 2027',
    options: [closedBoard, sealedBoard],
  );

  @override
  String get one => 'Fahrt';
  @override
  String get offerLabel => 'Fahrt anbieten';
  @override
  String get askLabel => 'Mitfahren';
  @override
  String get askHint => 'Wo du zusteigen kannst und was du dabeihast';
  @override
  String get wishes => 'Andere suchen einen Platz';
  @override
  String get wishLabel => 'Platz suchen';
  @override
  String get empty => 'Hier stehen die nächsten Fahrten';
  @override
  String get emptyWishes =>
      'Hier steht, wer einen Platz braucht. Wer in deine Richtung fährt, kann '
      'dich einladen.';
  @override
  String get placeLabel => 'Start';
  @override
  String get spotLabel => 'Abfahrtsort';
  @override
  bool get severalSeats => true;
  @override
  IconData get icon => Icons.directions_car_outlined;

  @override
  Map<String, (String, IconData)> get topics => const {
    'event': ('Zu einer Veranstaltung', Icons.celebration_outlined),
    'commute': ('Zur Arbeit oder Schule', Icons.work_outline),
    'trip': ('Reise', Icons.luggage_outlined),
    'errand': ('Besorgung', Icons.shopping_bag_outlined),
  };

  @override
  List<String?> facts(Round round) {
    final ride = Ride.of(round);
    return [
      if (ride != null && ride.cents > 0) '${showCents(ride.cents)} je Person',
      if (ride?.back != null) 'mit Rückfahrt',
    ];
  }

  @override
  List<(String, String?)> details(Round round) {
    final ride = Ride.of(round);
    if (ride == null) return const [];
    final km = lengthOf(ride.route(round));
    return [
      ('Ziel', 'Gebiet ${showPlace(ride.to)}'),
      ('Über', ride.via.map(showPlace).join(', ')),
      ('Strecke', 'etwa ${km.round()} km'),
      ('Umweg', 'bis ${ride.detour} km'),
      (
        'Rückfahrt',
        ride.back == null ? null : 'am selben Tag, ${showMinutes(ride.back!)}',
      ),
      (
        'Beteiligung',
        ride.cents == 0 ? 'Keine' : '${showCents(ride.cents)} je Person',
      ),
      ('Gepäck', ride.luggage.label),
      ('Tiere', ride.pets ? 'Nach Absprache' : null),
    ];
  }

  @override
  String wishTitle(Wish wish) {
    final wanted = RideWish.of(wish);
    return wanted == null
        ? super.wishTitle(wish)
        : '${wish.place!.name} nach ${wanted.to.name}';
  }

  @override
  List<String?> wishFacts(Wish wish) => [RideWish.of(wish)?.when];

  @override
  List<Widget> advice(BuildContext context, RoundStore store, Round round) => [
    const Notice(
      icon: Icons.shield_outlined,
      text:
          'Bezahlt wird bei der Fahrt, nie vorab. Sag jemandem, mit wem du '
          'fährst.',
    ),
  ];

  @override
  Widget editRound(RoundStore store, {Entry<Round>? entry, Round? template}) =>
      EditRide(area: this, store: store, entry: entry, template: template);

  @override
  Widget editWish(RoundStore store, {Entry<Wish>? entry}) =>
      EditRideWish(area: this, store: store, entry: entry);
}
