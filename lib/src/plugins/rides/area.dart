import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'edit_page.dart';
import 'parts.dart';
import 'ride.dart';
import 'store.dart';

class RideArea extends RoundArea {
  const RideArea();

  static final _slot = StoreSlot<RideStore>(RideStore.new);

  @override
  StoreSlot<RoundStore> get slot => _slot;
  RideStore ridesOf(PluginHost host) => _slot.of(host);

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
  String get askHint => 'Wo genau du einsteigst und was du dabeihast';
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
  String? get placeLabel => null;
  @override
  String get spotLabel => 'Abfahrtsort';
  @override
  String get noteLabel => 'Auto und Kennzeichen';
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
      if (ride != null && ride.cents > 0)
        '${showCents(ride.cents)} je Person'
            '${ride.back == null ? '' : ' und Richtung'}',
      if (ride?.back case final back?)
        'zurück ${showMinutes(back)} ${Ride.backDay(_start(round), back)}',
    ];
  }

  static int _start(Round round) => round.start.hour * 60 + round.start.minute;

  @override
  String seatsLabel(Round round) => Ride.of(round)?.seats(round) ?? '';

  @override
  List<(String, String?)> details(Round round) {
    final ride = Ride.of(round);
    if (ride == null) return const [];
    return [
      ('Umweg', 'bis ${ride.detour} km'),
      (
        'Beteiligung',
        ride.cents == 0
            ? 'Keine'
            : '${showCents(ride.cents)} je Person und Richtung',
      ),
      ('Gepäck', ride.luggage.label),
      ('Tiere', ride.pets ? 'Nach Absprache' : null),
      ('Gut zu wissen', ride.extras.map((e) => e.label).join(', ')),
    ];
  }

  @override
  Widget tileBody(BuildContext context, RoundStore store, Entry<Round> round) =>
      RideBody(store: ridesOf(store.host), round: round);

  @override
  Widget head(BuildContext context, RoundStore store, Entry<Round> round) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!round.isOwn) TooDear(round: round.value),
          RideRoute(store: ridesOf(store.host), round: round),
        ],
      );

  @override
  List<Widget> extras(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
  ) => [
    if (!round.isOwn) OwnAsk(store: ridesOf(store.host), round: round),
    if (round.value.isRegular)
      RideDays(
        store: ridesOf(store.host),
        round: round,
        asText: (value) => asText(value, store.now),
      ),
    if (round.isOwn) Passengers(store: ridesOf(store.host), round: round),
  ];

  @override
  List<(IconData, String, VoidCallback)> ownMenu(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
  ) => [
    if (Ride.of(round.value) case final ride? when ride.back == null)
      (
        Icons.keyboard_return,
        'Rückfahrt anbieten',
        () => openPage<bool>(
          context,
          EditRide(
            area: this,
            store: ridesOf(store.host),
            template: _wayBack(round.value, ride),
            isWayBack: true,
          ),
        ),
      ),
  ];

  static Round _wayBack(Round round, Ride ride) => Round(
    title: round.title,
    topic: round.topic,
    text: round.text,
    start: round.start,
    days: round.days,
    until: round.until,
    seats: round.seats,
    place: ride.to,
    more: Ride(
      to: round.place!,
      via: ride.via.reversed.toList(),
      detour: ride.detour,
      luggage: ride.luggage,
      cents: ride.cents,
      pets: ride.pets,
      extras: ride.extras,
      km: ride.km,
      minutes: ride.minutes,
    ).toData(),
  );

  // Anfragen.

  @override
  Map<String, dynamic> askStart(RoundStore store, Entry<Round> round) {
    final ride = Ride.of(round.value);
    if (ride == null) return const {};
    final search = ridesOf(store.host).search;
    final fit = search.match(round.value, store.now).fit;
    return RideAsk(
      from: fit == null ? round.value.place! : search.from!,
      to: fit == null ? ride.to : search.to!,
      way: fit?.leg.isBack ?? false ? Way.back : Way.out,
      days: round.value.days,
    ).toData();
  }

  @override
  List<Widget> askFields(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
    Map<String, dynamic> more,
    VoidCallback changed,
  ) => [
    AskFields(
      host: store.host,
      round: round.value,
      more: more,
      onChanged: changed,
    ),
  ];

  @override
  String? askMissing(Entry<Round> round, Map<String, dynamic> more) =>
      switch ((placeFrom(more['from']), placeFrom(more['to']))) {
        (null, _) => 'Wähle, wo du einsteigst.',
        (_, null) => 'Wähle, wo du aussteigst.',
        (final from?, final to?) when samePlace(from, to) =>
          'Einstieg und Ausstieg sind gleich.',
        _ when round.value.isRegular && weekdaysFrom(more).isEmpty =>
          'Wähle die Wochentage.',
        _ => null,
      };

  @override
  List<String> askFacts(Round round, Map<dynamic, dynamic> more) =>
      RideAsk.of(more)?.lines(round) ?? const [];

  @override
  String wishTitle(Wish wish) {
    final wanted = RideWish.of(wish);
    return wanted == null
        ? super.wishTitle(wish)
        : '${wish.place!.name} nach ${wanted.to.name}';
  }

  @override
  List<String?> wishFacts(Wish wish) {
    final wanted = RideWish.of(wish);
    return [
      wanted?.when,
      if (wanted != null && wanted.seats > 1) '${wanted.seats} Personen',
    ];
  }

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
      EditRide(
        area: this,
        store: ridesOf(store.host),
        entry: entry,
        template: template,
      );

  @override
  Widget editWish(RoundStore store, {Entry<Wish>? entry}) =>
      EditRideWish(area: this, store: ridesOf(store.host), entry: entry);
}
