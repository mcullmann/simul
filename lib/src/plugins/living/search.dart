import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';

enum HomeOrder {
  newest('Neueste zuerst'),
  rent('Miete'),
  size('Größe'),
  near('Entfernung');

  const HomeOrder(this.label);

  final String label;
}

/// Was man sehen möchte. Bleibt auf dem Gerät.
class HomeFilter {
  const HomeFilter({
    this.seeks = false,
    this.types = const {},
    this.place,
    this.km = 25,
    this.rent,
    this.rooms,
    this.size,
    this.by,
    this.features = const {},
    this.noWbs = false,
    this.order = HomeOrder.newest,
  });

  factory HomeFilter.fromJson(Object? json) => json is! Map
      ? const HomeFilter()
      : HomeFilter(
          seeks: json.flag('seeks'),
          types: {
            for (final type in json.picks('types', HomeType.values))
              if (type.isSeek == json.flag('seeks')) type,
          },
          place: placeFrom(json['place']),
          km: json.whole('km', min: 1, max: 500) ?? 25,
          rent: json.whole('rent', max: Home.maxRent),
          rooms: json.whole('rooms', min: 1, max: Home.maxRooms),
          size: json.whole('size', min: 1, max: Home.maxSize),
          by: json.time('by'),
          features: json.picks('features', Feature.values),
          noWbs: json.flag('noWbs'),
          order: json.pick('order', HomeOrder.values) ?? HomeOrder.newest,
        );

  /// Gesuche statt Angebote.
  final bool seeks;

  /// Leer heißt alle auf dieser Seite.
  final Set<HomeType> types;
  final PluginPlace? place;
  final int km;

  /// Höchste Warmmiete in Cent.
  final int? rent;

  /// Halbe Zimmer.
  final int? rooms;
  final int? size;

  /// Spätestens dann soll man einziehen können.
  final DateTime? by;
  final Set<Feature> features;

  /// Wohnungen weglassen, für die man einen Wohnberechtigungsschein braucht.
  final bool noWbs;
  final HomeOrder order;

  Map<String, dynamic> toJson() => {
    'seeks': seeks,
    'types': [for (final type in types) type.name],
    if (place != null) 'place': placeToData(place!),
    'km': km,
    'rent': ?rent,
    'rooms': ?rooms,
    'size': ?size,
    'by': ?by?.millisecondsSinceEpoch,
    'features': [for (final feature in features) feature.name],
    'noWbs': noWbs,
    'order': order.name,
  };

  HomeFilter copyWith({bool? seeks, Set<HomeType>? types, HomeOrder? order}) =>
      HomeFilter(
        seeks: seeks ?? this.seeks,
        types: types ?? this.types,
        place: place,
        km: km,
        rent: rent,
        rooms: rooms,
        size: size,
        by: by,
        features: features,
        noWbs: noWbs,
        order: order ?? this.order,
      );

  /// Bei Gesuchen zählen nur Art und Ort. Was bei einer Wohnung nicht dasteht,
  /// gilt als nicht erfüllt.
  bool shows(Home home) => _fits(home) && !_rentUnknown(home) && _cheap(home);

  /// Passt sonst, nennt aber keine Warmmiete in der Währung der Suche.
  bool isUnclear(Home home) => _fits(home) && _rentUnknown(home);

  String get currency => currencyOf(place);

  bool _rentUnknown(Home home) =>
      rent != null &&
      !home.type.isSeek &&
      (home.warm == null || home.currency != currency);

  bool _cheap(Home home) =>
      rent == null || home.type.isSeek || home.warm! <= rent!;

  bool _fits(Home home) {
    if (home.type.isSeek != seeks) return false;
    if (types.isNotEmpty && !types.contains(home.type)) return false;
    final near = home.place ?? home.wish.place;
    if (place case final place?) {
      if (near == null || place.distanceTo(near) > km) return false;
    }
    if (home.type.isSeek) return true;
    if (rooms case final rooms? when home.type != HomeType.room) {
      if (home.rooms == null || home.rooms! < rooms) return false;
    }
    if (size case final size?) {
      if (home.size == null || home.size! < size) return false;
    }
    if (by case final by?) {
      if (home.from != null && home.from!.isAfter(by)) return false;
    }
    if (noWbs && home.wbs) return false;
    return home.features.containsAll(features);
  }

  /// Ordnet, was [shows] übrig lässt. Fehlt die Angabe, steht es am Ende.
  void sort(List<Entry<Home>> homes) {
    final num? Function(Home home) key;
    switch (order) {
      case HomeOrder.newest:
        return;
      case HomeOrder.rent:
        key = (home) => home.warm ?? home.wish.maxRent;
      case HomeOrder.size:
        key = (home) => home.size == null ? null : -home.size!;
      case HomeOrder.near:
        if (place == null) return;
        key = (home) => switch (home.place ?? home.wish.place) {
          final near? => place!.distanceTo(near),
          null => null,
        };
    }
    homes.sort((a, b) {
      final (x, y) = (key(a.value), key(b.value));
      if (x != null && y != null && x != y) return x.compareTo(y);
      if ((x == null) != (y == null)) return x == null ? 1 : -1;
      return b.since.compareTo(a.since);
    });
  }

  /// Was außer der Art gewählt ist, in Worten.
  List<String> get facts => [
    if (place != null) '${place!.name}, $km km',
    if (!seeks) ..._homeFacts,
  ];

  List<String> get _homeFacts => [
    if (rent != null) 'bis ${showMoney(rent!, currency)} warm',
    if (rooms != null) 'ab ${showRooms(rooms!)}',
    if (size != null) 'ab $size m²',
    if (by != null) 'frei bis ${showDay(by!)}',
    for (final feature in features) feature.label,
    if (noWbs) 'ohne Wohnberechtigungsschein',
  ];

  bool get isEmpty => types.isEmpty && facts.isEmpty;

  String get label => [
    if (types.isEmpty) seeks ? 'Gesuche' : 'Angebote',
    for (final type in types) type.label,
    ...facts,
  ].join(' · ');
}

/// Ein Suchauftrag. Neu ist, was nicht in [seen] steht.
class HomeAlert {
  const HomeAlert(this.filter, this.seen);

  static HomeAlert? fromJson(Object? json) => json is! Map
      ? null
      : HomeAlert(
          HomeFilter.fromJson(json['filter']),
          json.texts('seen', max: maxSeen, length: 300).toSet(),
        );

  static const maxSeen = 1000;

  final HomeFilter filter;
  final Set<String> seen;

  Map<String, dynamic> toJson() => {
    'filter': filter.toJson(),
    'seen': lastOf(seen, maxSeen),
  };
}

/// Die jüngsten [max] einer Menge, die in der Reihenfolge des Einfügens steht.
List<String> lastOf(Set<String> all, int max) =>
    all.skip(all.length > max ? all.length - max : 0).toList();

/// Wie weit man mit einer Wohnung ist.
enum SavedStep {
  open('Gemerkt'),
  written('Angeschrieben'),
  visit('Besichtigung'),
  yes('Zusage'),
  no('Absage');

  const SavedStep(this.label);

  final String label;
}

/// Eine gemerkte Wohnung mit eigener Notiz. Bleibt auf dem Gerät.
class SavedHome {
  const SavedHome({
    required this.id,
    required this.title,
    this.place = '',
    this.warm,
    this.currency = '€',
    this.note = '',
    this.step = SavedStep.open,
  });

  static const maxNote = 1000;

  static SavedHome? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json.text('id', 300);
    if (id.isEmpty) return null;
    return SavedHome(
      id: id,
      title: json.text('title', Home.maxTitle),
      place: json.text('place', 80),
      warm: json.whole('warm'),
      currency: json.text('currency', 3),
      note: json.text('note', maxNote),
      step: json.pick('step', SavedStep.values) ?? SavedStep.open,
    );
  }

  /// Kennung des Eintrags.
  final String id;
  final String title;

  /// Der Ort beim Merken.
  final String place;

  /// Die Miete beim Merken, in Cent.
  final int? warm;
  final String currency;
  final String note;
  final SavedStep step;

  /// Was sich seit dem Merken geändert hat. Ein Eintrag lässt sich bearbeiten,
  /// auch nachdem man sich dafür entschieden hat.
  List<String> changes(Home home) => [
    if (warm != home.warm && warm != null)
      home.warm == null
          ? 'Die Warmmiete steht nicht mehr dabei, vorher '
                '${showMoney(warm!, currency)}'
          : 'Miete geändert, vorher ${showMoney(warm!, currency)} warm',
    if (place.isNotEmpty && home.place != null && place != home.place!.name)
      'Ort geändert, vorher $place',
  ];

  SavedHome copyWith({String? note, SavedStep? step}) => SavedHome(
    id: id,
    title: title,
    place: place,
    warm: warm,
    currency: currency,
    note: note ?? this.note,
    step: step ?? this.step,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'place': place,
    'warm': ?warm,
    'currency': currency,
    'note': note,
    'step': step.name,
  };
}

/// Wie weit man mit jemandem ist, der sich auf den eigenen Eintrag gemeldet hat.
/// Bleibt auf dem Gerät.
enum AskerStep {
  fresh('Neu'),
  maybe('Engere Wahl'),
  visit('Eingeladen'),
  yes('Zugesagt'),
  no('Abgesagt');

  const AskerStep(this.label);

  final String label;
}

/// Ein eigener Ort, etwa die Arbeit, zu dem Entfernungen gezeigt werden. Bleibt
/// auf dem Gerät.
class Spot {
  const Spot(this.name, this.place);

  static const max = 4;

  static Spot? fromJson(Object? json) {
    if (json is! Map) return null;
    final (name, place) = (json.text('name', 30), placeFrom(json['place']));
    return name.isEmpty || place == null ? null : Spot(name, place);
  }

  final String name;
  final PluginPlace place;

  Map<String, dynamic> toJson() => {'name': name, 'place': placeToData(place)};

  /// „Arbeit 12 km“
  String to(PluginPlace other) => '$name ${showDistance(place, other)}';
}

/// Passt ein Angebot zu einem Gesuch? Fehlende Angaben zählen als nein, sonst
/// gäbe es Treffer auf Verdacht.
bool fits(Home seek, Home offer) {
  final sameKind = switch (seek.type) {
    HomeType.seek => offer.type == HomeType.room,
    HomeType.seekFlat => offer.type == HomeType.flat,
    _ => false,
  };
  final forTime = offer.type == HomeType.sublet;
  if (!seek.type.isSeek || !(sameKind || forTime)) return false;
  if (seek.reserved || offer.reserved || offer.wbs && !seek.wbs) return false;
  final (from, to) = (seek.from, seek.to);
  if (from != null && offer.from != null) {
    // Ein Monat Spiel, so lange laufen alte Verträge oft noch.
    if (offer.from!.isAfter(from.add(const Duration(days: 31)))) return false;
  }
  if (offer.to != null && (to == null || offer.to!.isBefore(to))) return false;
  return seek.wish.accepts(offer);
}

/// Ob die Miete auffällig weit unter der von mindestens fünf vergleichbaren
/// Wohnungen in der Nähe liegt. Das ist oft ein Lockangebot. Je Person zählt nur
/// ein Wert, der mittlere, sonst könnte eine allein den Maßstab setzen.
bool isSuspiciouslyCheap(Entry<Home> entry, Iterable<Entry<Home>> all) {
  final home = entry.value;
  final (mine, place) = (home.perMeter, home.place);
  if (mine == null || place == null) return false;
  int middle(List<int> prices) => (prices..sort())[prices.length ~/ 2];
  final each = <String, List<int>>{};
  for (final other in all) {
    if (other.sender.id == entry.sender.id ||
        other.value.currency != home.currency) {
      continue;
    }
    if ((other.value.perMeter, other.value.place)
        case (final price?, final near?) when place.distanceTo(near) <= 15) {
      (each[other.sender.id] ??= []).add(price);
    }
  }
  return each.length >= 5 &&
      mine < middle([for (final prices in each.values) middle(prices)]) * .55;
}
