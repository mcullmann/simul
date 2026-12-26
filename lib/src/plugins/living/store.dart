import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'info.dart';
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

  /// Stand je Gespräch zu eigenen Einträgen.
  Map<String, AskerStep> askers = const {};

  /// Gespräche zu einem Tausch zu dritt, je Ring.
  Map<String, String> ringChats = const {};

  /// Die eigene Selbstauskunft. Sie geht nur hinaus, wenn man sie sendet.
  SelfInfo info = const SelfInfo();

  List<SwapRing>? _rings;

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
    info = SelfInfo.fromJson(await host.read('info'));
    if (await host.read('askers') case final Map<dynamic, dynamic> json) {
      askers = {
        for (final id in json.keys.whereType<String>())
          id: ?json.pick(id, AskerStep.values),
      };
    }
    if (await host.read('ringChats') case final Map<dynamic, dynamic> json) {
      ringChats = {
        for (final MapEntry(:key, :value) in json.entries)
          if ((key, value) case (final String key, final String chat))
            key: chat,
      };
    }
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

  /// So viele Einträge einer Person stehen höchstens in der Liste.
  static const maxEach = 20;

  List<Entry<Home>> get open {
    final counts = <String, int>{};
    return [
      for (final home in homes)
        if (home.value.isOpen(now) &&
            (counts[home.sender.id] = (counts[home.sender.id] ?? 0) + 1) <=
                maxEach)
          home,
    ];
  }

  List<Entry<Home>> get shown {
    final homes = [
      for (final home in open)
        if (!home.isOwn && filter.shows(home.value)) home,
    ];
    filter.sort(homes);
    return homes;
  }

  /// Passt zur Auswahl, nennt aber keine Warmmiete.
  List<Entry<Home>> get unclear => [
    for (final home in open)
      if (!home.isOwn && filter.isUnclear(home.value)) home,
  ];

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

  /// Ob wirklich alles da ist. Ohne Netz fehlen Tafeln und Karten, dann ist
  /// nichts verschwunden.
  bool get knowsAll => ready && boards.isNotEmpty && !isLoading && !hasOlder;

  SavedHome? savedHome(String id) => saved.where((s) => s.id == id).firstOrNull;

  List<Entry<Home>> get mine => [
    for (final home in homes)
      if (home.isOwn) home,
  ];

  Entry<Home>? home(String? id) => homes.where((h) => h.id == id).firstOrNull;

  List<Entry<Home>> get mySwaps => [
    for (final home in open)
      if (home.isOwn &&
          home.value.type == HomeType.swap &&
          !home.value.reserved)
        home,
  ];

  /// Gilt bis zur nächsten Änderung, denn Seite, Kachel und Meldung fragen
  /// danach.
  List<SwapRing> get rings {
    if (_rings case final known?) return known;
    final all = open;
    return _rings = [for (final home in mySwaps) ...swapRings(home, all)];
  }

  @override
  void notifyListeners() {
    _rings = null;
    super.notifyListeners();
  }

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

  /// Gilt wieder [Home.days] Tage und steht oben. War der Eintrag abgelaufen,
  /// ist auch die Reservierung vorbei.
  Future<void> extend(Entry<Home> entry) async {
    final fresh = entry.value.copyWith(
      until: now.add(const Duration(days: Home.days)),
      reserved: entry.value.reserved && entry.value.isOpen(now),
    );
    await repost(
      entry,
      fresh.toData(),
      text: fresh.asText,
      images: entry.card.images,
    );
  }

  /// Das Gespräch, in dem man schon über [entry] schreibt.
  PluginChat? chatWith(Entry<Home> entry) =>
      chatsAbout(this, entry).where((c) => _isWith(c, entry)).firstOrNull;

  bool _isWith(PluginChat chat, Entry<Home> entry) =>
      !chat.isGroup && chat.peer == entry.sender.id;

  Future<String> contact(Entry<Home> entry, String text) async {
    final draft = CardDraft(
      kind: introKind,
      data: {
        'v': 1,
        'home': entry.value.asText,
        if (text.isNotEmpty) 'text': text,
      },
      text: [entry.value.asText, if (text.isNotEmpty) text].join('\n'),
    );
    // Nachsehen statt [chats]: In ein vorhandenes Gespräch käme die erste
    // Nachricht nicht hinein, das Geschriebene wäre verloren.
    final known = (await host.chats().first)
        .where((c) => _isWith(c, entry) && entryOf(c, host.me.id) == entry.id)
        .firstOrNull;
    final String chat;
    if (known == null) {
      chat = await host.startChat(
        entry.sender.id,
        about: aboutEntry(entry),
        first: draft,
      );
    } else {
      chat = known.id;
      if (text.isNotEmpty) await host.post(chat, draft);
    }
    if (entry.value.type.hasHome) {
      if (savedHome(entry.id) == null) await toggleSaved(entry);
      if (savedHome(entry.id)!.step == SavedStep.open) {
        await setStep(entry.id, SavedStep.written);
      }
    }
    return chat;
  }

  Future<void> setFilter(HomeFilter value) {
    filter = value;
    notifyListeners();
    return host.write('filter', value.toJson());
  }

  // Wer sich auf eigene Einträge meldet.

  List<PluginChat> askersOf(Entry<Home> entry) => [
    for (final chat in chatsAbout(this, entry))
      if (!chat.isGroup) chat,
  ];

  /// Anfragen, die noch niemand angenommen hat. Zu welchem Eintrag sie gehören,
  /// steht erst danach fest.
  List<PluginChat> get requests => [
    for (final chat in chats)
      if (chat.isRequest) chat,
  ];

  AskerStep stepOf(String chatId) => askers[chatId] ?? AskerStep.fresh;

  Future<void> setAsker(String chatId, AskerStep step) {
    final known = {for (final chat in chats) chat.id};
    askers = {
      for (final MapEntry(:key, :value) in askers.entries)
        // Ohne Netz fehlen Gespräche, dann bleibt alles stehen.
        if (known.isEmpty || known.contains(key)) key: value,
      chatId: step,
    };
    notifyListeners();
    return host.write('askers', {
      for (final MapEntry(:key, :value) in askers.entries) key: value.name,
    });
  }

  /// Wer nach einer Zusage noch auf Antwort wartet.
  List<PluginChat> waitingFor(Entry<Home> entry) {
    final all = askersOf(entry);
    if (!all.any((c) => stepOf(c.id) == AskerStep.yes)) return const [];
    return [
      for (final chat in all)
        if (!chat.isRequest &&
            stepOf(chat.id) != AskerStep.yes &&
            stepOf(chat.id) != AskerStep.no)
          chat,
    ];
  }

  /// Sagt allen in [chats] ab. Wer schon eine Absage hat, bekommt keine zweite,
  /// auch wenn sie von einem anderen eigenen Gerät kam.
  Future<void> decline(List<PluginChat> chats, String text) async {
    for (final chat in chats) {
      if (Answer.latest(await host.cards(chat.id).first, host.me.id) !=
          Answer.no) {
        await answer(chat.id, Answer.no, text);
      } else {
        await setAsker(chat.id, AskerStep.no);
      }
    }
  }

  /// Sagt zu oder ab.
  Future<void> answer(String chatId, Answer answer, String text) async {
    await host.post(chatId, answer.toDraft(text));
    await setAsker(chatId, answer == Answer.yes ? AskerStep.yes : AskerStep.no);
    if (answer == Answer.no) await _remindToClean();
  }

  /// Angaben Abgesagter braucht niemand mehr. Gelöscht wird nichts von selbst.
  Future<void> _remindToClean() async {
    final day = now.add(const Duration(days: 90));
    try {
      await host.remind(
        'clean-${now.year}-${now.month}',
        DateTime(day.year, day.month, day.day, 10),
        'Wohnen: Brauchst du die Gespräche mit Abgesagten noch?',
      );
    } on PluginException {
      // Die Absage ist draußen, darauf kommt es an.
    }
  }

  /// Gespräche mit Abgesagten zu [entry].
  List<PluginChat> declined(Entry<Home> entry) => [
    for (final chat in askersOf(entry))
      if (stepOf(chat.id) == AskerStep.no) chat,
  ];

  // Selbstauskunft.

  /// Ob das eigene Konto in [chat] eine Wohnung mieten will. `null`: Es geht um
  /// einen Tausch, oder der Eintrag ist nicht bekannt.
  bool? seeksIn(PluginChat chat) {
    if (chat.isGroup || chat.isRequest) return null;
    final entry = home(entryOf(chat, host.me.id));
    if (entry == null || entry.value.type == HomeType.swap) return null;
    return entry.isOwn == entry.value.type.isSeek;
  }

  Future<void> setInfo(SelfInfo value) {
    info = value;
    notifyListeners();
    return host.write('info', value.toJson());
  }

  // Tausch zu dritt.

  static String ringKey(SwapRing ring) =>
      [for (final home in ring.homes) home.id].join('|');

  /// Das gemeinsame Gespräch, solange es besteht.
  String? chatOf(SwapRing ring) {
    final id = ringChats[ringKey(ring)];
    return chats.any((c) => c.id == id) ? id : null;
  }

  /// Lädt die beiden anderen ein. Der Name verrät dem Server nichts über sie.
  Future<String> talkTogether(SwapRing ring) async {
    if (chatOf(ring) case final known?) return known;
    final id = await host.createGroup(
      'Wohnungstausch zu dritt',
      invite: [for (final home in ring.homes.skip(1)) home.sender.id],
    );
    ringChats = {...ringChats, ringKey(ring): id};
    notifyListeners();
    await host.write('ringChats', ringChats);
    final homes = ring.homes;
    await host.sendText(
      id,
      [
        'Hallo, bei uns könnte ein Tausch im Kreis passen:',
        for (final (i, from) in homes.indexed)
          if (homes[(i + 1) % homes.length] case final to)
            '${shortName(from.sender)} zieht zu ${shortName(to.sender)}'
                '${to.value.place == null ? '' : ' nach ${to.value.place!.name}'}.',
        'Wollen wir darüber reden?',
      ].join('\n'),
    );
    return id;
  }

  // Nur auf diesem Gerät.

  /// Vergisst Merkliste, Suchaufträge, eigene Orte und den Stand der Anfragen.
  Future<void> forgetLocal() async {
    await setFilter(const HomeFilter());
    await _setAlerts(const []);
    await _setSaved(const []);
    await setSpots(const []);
    await setInfo(const SelfInfo());
    askers = const {};
    await host.write('askers', null);
    notifyListeners();
  }

  bool hasAlert(HomeFilter filter) =>
      alerts.any((alert) => alert.filter.label == filter.label);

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
            place: entry.value.place?.name ?? '',
            warm: entry.value.warm,
            currency: entry.value.currency,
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
        if (_told.add(ringKey(ring))) ring,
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
            ? 'Ein neuer Eintrag passt zu deiner Suche'
            : '${fresh.length} neue Einträge passen zu deiner Suche',
      );
    }
  }
}
