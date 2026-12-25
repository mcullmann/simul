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
          types: json.picks('types', HomeType.values),
          place: placeFrom(json['place']),
          km: json.whole('km', min: 1, max: 500) ?? 25,
          rent: json.whole('rent'),
          rooms: json.whole('rooms', min: 1, max: 40),
          size: json.whole('size', min: 1, max: 2000),
          by: json.time('by'),
          features: json.picks('features', Feature.values),
          noWbs: json.flag('noWbs'),
          order: json.pick('order', HomeOrder.values) ?? HomeOrder.newest,
        );

  /// Leer heißt alle.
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

  HomeFilter copyWith({Set<HomeType>? types, HomeOrder? order}) => HomeFilter(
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
  bool shows(Home home) {
    if (types.isNotEmpty && !types.contains(home.type)) return false;
    final near = home.place ?? home.wish.place;
    if (place case final place?) {
      if (near == null || place.distanceTo(near) > km) return false;
    }
    if (home.type.isSeek) return true;
    if (rent case final rent?) {
      if (home.warm == null || home.warm! > rent) return false;
    }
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
        key = (home) => home.warm;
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
    if (rent != null) 'bis ${showMoney(rent!)}',
    if (rooms != null) 'ab ${showRooms(rooms!)}',
    if (size != null) 'ab $size m²',
    if (by != null) 'frei bis ${showDay(by!)}',
    for (final feature in features) feature.label,
    if (noWbs) 'ohne Wohnberechtigungsschein',
  ];

  bool get isEmpty => types.isEmpty && facts.isEmpty;

  String get label =>
      [for (final type in types) type.label, ...facts].join(' · ');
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
    this.warm,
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
      warm: json.whole('warm'),
      note: json.text('note', maxNote),
      step: json.pick('step', SavedStep.values) ?? SavedStep.open,
    );
  }

  /// Kennung des Eintrags.
  final String id;
  final String title;

  /// Die Miete beim Merken, in Cent.
  final int? warm;
  final String note;
  final SavedStep step;

  SavedHome copyWith({String? note, SavedStep? step}) => SavedHome(
    id: id,
    title: title,
    warm: warm,
    note: note ?? this.note,
    step: step ?? this.step,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'warm': ?warm,
    'note': note,
    'step': step.name,
  };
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
  if (offer.reserved || offer.wbs && !seek.wbs) return false;
  final (from, to) = (seek.from, seek.to);
  if (from != null && offer.from != null) {
    // Ein Monat Spiel, so lange laufen alte Verträge oft noch.
    if (offer.from!.isAfter(from.add(const Duration(days: 31)))) return false;
  }
  if (offer.to != null && (to == null || offer.to!.isBefore(to))) return false;
  return seek.wish.accepts(offer);
}

/// Ob die Miete auffällig weit unter der von mindestens fünf vergleichbaren
/// Wohnungen in der Nähe liegt. Das ist oft ein Lockangebot.
bool isSuspiciouslyCheap(Entry<Home> entry, Iterable<Entry<Home>> all) {
  final home = entry.value;
  final (mine, place) = (home.perMeter, home.place);
  if (mine == null || place == null) return false;
  final others = [
    for (final other in all)
      if (other.sender.id != entry.sender.id)
        if ((other.value.perMeter, other.value.place)
            case (final price?, final near?) when place.distanceTo(near) <= 15)
          price,
  ]..sort();
  return others.length >= 5 && mine < others[others.length ~/ 2] * .55;
}
