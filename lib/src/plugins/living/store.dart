import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'swap.dart';

/// Was man sehen möchte. Bleibt auf dem Gerät.
class HomeFilter {
  const HomeFilter({
    this.types = const {},
    this.place,
    this.km = 25,
    this.rent,
  });

  factory HomeFilter.fromJson(Object? json) => json is! Map
      ? const HomeFilter()
      : HomeFilter(
          types: json.picks('types', HomeType.values),
          place: placeFrom(json['place']),
          km: json.whole('km', min: 1, max: 500) ?? 25,
          rent: json.whole('rent'),
        );

  /// Leer heißt alle.
  final Set<HomeType> types;
  final PluginPlace? place;
  final int km;

  /// Höchste Warmmiete in Cent.
  final int? rent;

  Map<String, dynamic> toJson() => {
    'types': [for (final type in types) type.name],
    if (place != null) 'place': placeToData(place!),
    'km': km,
    'rent': ?rent,
  };

  HomeFilter copyWith({
    Set<HomeType>? types,
    PluginPlace? Function()? place,
    int? km,
    int? Function()? rent,
  }) => HomeFilter(
    types: types ?? this.types,
    place: place == null ? this.place : place(),
    km: km ?? this.km,
    rent: rent == null ? this.rent : rent(),
  );

  bool shows(Home home) {
    if (types.isNotEmpty && !types.contains(home.type)) return false;
    final near = home.place ?? home.wish.place;
    if (place case final place?) {
      if (near == null || place.distanceTo(near) > km) return false;
    }
    if (rent case final rent? when home.type.hasHome) {
      if (home.warm == null || home.warm! > rent) return false;
    }
    return true;
  }

  int get count => (place == null ? 0 : 1) + (rent == null ? 0 : 1);
}

class LivingStore extends AreaStore {
  LivingStore(super.host);

  static final slot = StoreSlot(LivingStore.new);
  static LivingStore of(PluginHost host) => slot.of(host);

  HomeFilter filter = const HomeFilter();

  /// Tauschmöglichkeiten, zu denen es schon eine Meldung gab.
  final _told = <String>{};

  @override
  Duration get life => const Duration(days: 45);

  @override
  Future<void> restore() async {
    filter = HomeFilter.fromJson(await host.read('filter'));
    if (await host.read('told') case final List<dynamic> told) {
      _told.addAll(told.whereType<String>());
    }
  }

  @override
  bool keepsAlive(PluginCard card) =>
      card.kind == homeKind && (Home.of(card)?.isOpen(now) ?? false);

  List<Entry<Home>> get homes => entries(homeKind, Home.of);

  List<Entry<Home>> get open => [
    for (final home in homes)
      if (home.value.isOpen(now)) home,
  ];

  List<Entry<Home>> get shown => [
    for (final home in open)
      if (!home.isOwn && filter.shows(home.value)) home,
  ];

  List<Entry<Home>> get mine => [
    for (final home in homes)
      if (home.isOwn) home,
  ];

  Entry<Home>? home(String? id) => homes.where((h) => h.id == id).firstOrNull;

  List<Entry<Home>> get mySwaps => [
    for (final home in open)
      if (home.isOwn && home.value.type == HomeType.swap) home,
  ];

  List<SwapRing> get rings => [
    for (final home in mySwaps) ...swapRings(home, open),
  ];

  /// Die eigenen Wohngewohnheiten, aus dem jüngsten eigenen Eintrag mit welchen.
  Map<Habit, int> get myHabits =>
      mine.map((h) => h.value.habits).where((h) => h.isNotEmpty).firstOrNull ??
      const {};

  Future<void> add(String boardId, Home home, List<CardImage> images) =>
      publish(
        boardId,
        homeKind,
        home.toData(),
        text: home.asText,
        images: images,
      );

  Future<void> update(
    Entry<Home> entry,
    Home home, [
    List<CardImage>? images,
  ]) => revise(entry, home.toData(), text: home.asText, images: images);

  /// Gilt wieder [Home.days] Tage und steht oben.
  Future<void> extend(Entry<Home> entry) async {
    final fresh = entry.value.copyWith(
      until: now.add(const Duration(days: Home.days)),
      reserved: false,
    );
    await publish(
      entry.boardId,
      homeKind,
      fresh.toData(),
      text: fresh.asText,
      images: entry.card.images,
      key: entry.key,
    );
    await removeEntry(entry);
  }

  Future<String> contact(Entry<Home> entry, String text) => host.startChat(
    entry.sender.id,
    about: aboutEntry(entry),
    first: CardDraft(
      kind: introKind,
      data: {
        'v': 1,
        'home': entry.value.asText,
        if (text.isNotEmpty) 'text': text,
      },
      text: [entry.value.asText, if (text.isNotEmpty) text].join('\n'),
    ),
  );

  Future<void> setFilter(HomeFilter value) {
    filter = value;
    notifyListeners();
    return host.write('filter', value.toJson());
  }

  @override
  void changed() {
    if (!restored || !ready || isLoading) return;
    final fresh = [
      for (final ring in rings)
        if (_told.add([for (final h in ring.homes) h.id].join('|'))) ring,
    ];
    if (fresh.isEmpty) return;
    unawaited(
      host
          .write('told', _told.toList().reversed.take(200).toList())
          .catchError((Object _) {}),
    );
    host.notify('Es gibt eine neue Möglichkeit für deinen Wohnungstausch');
  }
}
