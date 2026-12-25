import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'search.dart';
import 'swap.dart';

class LivingStore extends AreaStore {
  LivingStore(super.host);

  static final slot = StoreSlot(LivingStore.new);
  static LivingStore of(PluginHost host) => slot.of(host);

  HomeFilter filter = const HomeFilter();

  /// Suchaufträge, der jüngste zuerst.
  List<HomeAlert> alerts = const [];

  /// Gemerktes, das Jüngste zuerst.
  List<SavedHome> saved = const [];
  List<Spot> spots = const [];

  /// Tauschmöglichkeiten und Treffer, zu denen es schon eine Meldung gab.
  final _told = <String>{};

  @override
  Duration get life => const Duration(days: 45);

  @override
  Future<void> restore() async {
    filter = HomeFilter.fromJson(await host.read('filter'));
    if (await host.read('told') case final List<dynamic> told) {
      _told.addAll(told.whereType<String>());
    }
    alerts = await _list('alerts', HomeAlert.fromJson);
    saved = await _list('saved', SavedHome.fromJson);
    spots = await _list('spots', Spot.fromJson);
  }

  Future<List<T>> _list<T extends Object>(
    String key,
    T? Function(Object? json) parse,
  ) async => switch (await host.read(key)) {
    final List<dynamic> list => [for (final json in list) ?parse(json)],
    _ => <T>[],
  };

  @override
  bool keepsAlive(PluginCard card) =>
      card.kind == homeKind && (Home.of(card)?.isOpen(now) ?? false);

  List<Entry<Home>> get homes => entries(homeKind, Home.of);

  List<Entry<Home>> get open => [
    for (final home in homes)
      if (home.value.isOpen(now)) home,
  ];

  List<Entry<Home>> get shown {
    final homes = [
      for (final home in open)
        if (!home.isOwn && filter.shows(home.value)) home,
    ];
    filter.sort(homes);
    return homes;
  }

  /// Was zu einem eigenen Eintrag passt: Wohnungen zu einem Gesuch, Gesuche zu
  /// einer Wohnung.
  List<Entry<Home>> matches(Entry<Home> mine) => [
    for (final other in open)
      if (!other.isOwn &&
          (mine.value.type.isSeek
              ? fits(mine.value, other.value)
              : fits(other.value, mine.value)))
        other,
  ];

  /// Neue Treffer eines Suchauftrags.
  List<Entry<Home>> news(HomeAlert alert) => [
    for (final home in open)
      if (!home.isOwn &&
          !alert.seen.contains(home.id) &&
          alert.filter.shows(home.value))
        home,
  ];

  SavedHome? savedHome(String id) => saved.where((s) => s.id == id).firstOrNull;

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
    await repost(
      entry,
      fresh.toData(),
      text: fresh.asText,
      images: entry.card.images,
    );
  }

  Future<String> contact(Entry<Home> entry, String text) async {
    final chat = await host.startChat(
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
    final known = savedHome(entry.id);
    if (known?.step == SavedStep.open) {
      await _keep(known!.copyWith(step: SavedStep.written));
    }
    return chat;
  }

  Future<void> setFilter(HomeFilter value) {
    filter = value;
    notifyListeners();
    return host.write('filter', value.toJson());
  }

  // Nur auf diesem Gerät.

  Future<void> addAlert(HomeFilter filter) {
    final alert = HomeAlert(filter, {
      for (final home in open)
        if (filter.shows(home.value)) home.id,
    });
    return _setAlerts([alert, ...alerts]);
  }

  Future<void> removeAlert(HomeAlert alert) =>
      _setAlerts([...alerts]..remove(alert));

  /// Zeigt die Treffer eines Suchauftrags und zählt sie als gesehen.
  Future<void> openAlert(HomeAlert alert) async {
    await setFilter(alert.filter);
    await _setAlerts([
      for (final other in alerts)
        other == alert
            ? HomeAlert(alert.filter, {
                ...alert.seen,
                for (final home in news(alert)) home.id,
              })
            : other,
    ]);
  }

  Future<void> _setAlerts(List<HomeAlert> value) {
    alerts = value;
    notifyListeners();
    return host.write('alerts', [for (final alert in value) alert.toJson()]);
  }

  /// Merkt sich einen Eintrag oder vergisst ihn samt Notiz.
  Future<void> toggleSaved(Entry<Home> entry) => savedHome(entry.id) == null
      ? _setSaved([
          SavedHome(
            id: entry.id,
            title: entry.value.title,
            warm: entry.value.warm,
          ),
          ...saved,
        ])
      : forget(entry.id);

  Future<void> forget(String id) => _setSaved([
    for (final home in saved)
      if (home.id != id) home,
  ]);

  Future<void> setStep(String id, SavedStep step) async {
    if (savedHome(id) case final home?) await _keep(home.copyWith(step: step));
  }

  Future<void> setNote(String id, String note) async {
    if (savedHome(id) case final home?) await _keep(home.copyWith(note: note));
  }

  Future<void> _keep(SavedHome changed) => _setSaved([
    for (final home in saved) home.id == changed.id ? changed : home,
  ]);

  Future<void> _setSaved(List<SavedHome> value) {
    saved = value;
    notifyListeners();
    return host.write('saved', [for (final home in value) home.toJson()]);
  }

  Future<void> setSpots(List<Spot> value) {
    spots = value;
    notifyListeners();
    return host.write('spots', [for (final spot in value) spot.toJson()]);
  }

  @override
  void changed() {
    if (!restored || !ready || isLoading) return;
    final swaps = [
      for (final ring in rings)
        if (_told.add([for (final h in ring.homes) h.id].join('|'))) ring,
    ];
    final found = {
      for (final alert in alerts)
        for (final home in news(alert)) home.id: home,
      for (final entry in mine)
        if (entry.value.type.isSeek && entry.value.isOpen(now))
          for (final home in matches(entry)) home.id: home,
    };
    final fresh = [
      for (final home in found.values)
        if (_told.add(home.id)) home,
    ];
    if (swaps.isEmpty && fresh.isEmpty) return;
    unawaited(
      host
          .write('told', lastOf(_told, HomeAlert.maxSeen))
          .catchError((Object _) {}),
    );
    if (swaps.isNotEmpty) {
      host.notify('Es gibt eine neue Möglichkeit für deinen Wohnungstausch');
    }
    if (fresh.isNotEmpty) {
      host.notify(
        fresh.length == 1
            ? 'Passt zu deiner Suche: ${fresh.single.value.title}'
            : '${fresh.length} neue Einträge passen zu deiner Suche',
      );
    }
  }
}
