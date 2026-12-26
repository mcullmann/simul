import 'dart:async';
import 'dart:math' as math;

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

  /// Worum es in einem Gespräch ging. Bleibt, wenn der Eintrag schon entfernt
  /// ist, denn dann kommen oft erst die Absagen und die Nachweise.
  Map<String, HomeType> _topics = const {};

  /// Was bis dahin dastand, gilt als gemeldet, auch wenn [_told] gelöscht ist.
  DateTime? _quiet;

  /// So viele Gespräche merkt sich der Bereich höchstens.
  static const maxChats = 1000;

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
    if (await host.read('topics') case final Map<dynamic, dynamic> json) {
      _topics = {
        for (final id in json.keys.whereType<String>())
          id: ?json.pick(id, HomeType.values),
      };
    }
    if (await host.read('quiet') case final int millis) {
      _quiet = DateTime.fromMillisecondsSinceEpoch(millis);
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

  Future<void> setAsker(String chatId, AskerStep step) =>
      _setAskers(_adding(askers, {chatId: step}));

  Future<void> _setAskers(Map<String, AskerStep> value) {
    askers = value;
    notifyListeners();
    return host.write('askers', _names(askers));
  }

  /// Das Neue steht hinten, vorn fällt weg, was über [maxChats] hinausgeht. An
  /// der Liste der Gespräche lässt sich nichts ablesen: Sie kann unvollständig
  /// sein.
  static Map<String, T> _adding<T>(Map<String, T> old, Map<String, T> added) {
    final all = {
      for (final MapEntry(:key, :value) in old.entries)
        if (!added.containsKey(key)) key: value,
      ...added,
    };
    return Map.fromEntries(
      all.entries.skip(math.max(0, all.length - maxChats)),
    );
  }

  static Map<String, String> _names(Map<String, Enum> values) => {
    for (final MapEntry(:key, :value) in values.entries) key: value.name,
  };

  /// Wer nach einer Zusage noch auf Antwort wartet.
  List<PluginChat> waitingFor(Entry<Home> entry) {
    return askersOf(entry).any((c) => stepOf(c.id) == AskerStep.yes)
        ? undecided(entry)
        : const [];
  }

  /// Wer weder Zusage noch Absage hat.
  List<PluginChat> undecided(Entry<Home> entry) => [
    for (final chat in askersOf(entry))
      if (!chat.isRequest &&
          stepOf(chat.id) != AskerStep.yes &&
          stepOf(chat.id) != AskerStep.no)
        chat,
  ];

  /// Sagt allen in [chats] ab, die noch keine Antwort haben. Es zählt, was im
  /// Gespräch steht: Eine Zusage oder Absage kann von einem anderen eigenen
  /// Gerät stammen.
  Future<void> decline(List<PluginChat> chats, String text) async {
    for (final chat in chats) {
      switch (await _answerIn(chat.id, pages: 20)) {
        case null:
          await answer(chat.id, Answer.no, text);
        case final given:
          await setAsker(chat.id, given.step);
      }
    }
  }

  /// Die jüngste eigene Antwort in einem Gespräch. Steht sie nicht in dem, was
  /// geladen ist, wird bis zu [pages] Mal Älteres geholt.
  Future<Answer?> _answerIn(String chatId, {required int pages}) async {
    for (var page = 0; ; page++) {
      final cards = await host.cards(chatId).first;
      final answer = Answer.latest(cards, host.me.id);
      if (answer != null || page >= pages) return answer;
      if (await host.loadOlder(chatId)) {
        return Answer.latest(await host.cards(chatId).first, host.me.id);
      }
    }
  }

  /// Übernimmt Zusagen und Absagen, die ein anderes eigenes Gerät gesendet hat.
  Future<void> syncAnswers(List<PluginChat> chats) async {
    final found = <String, AskerStep>{};
    for (final chat in chats) {
      if (chat.isRequest) continue;
      try {
        final step = (await _answerIn(chat.id, pages: 1))?.step;
        if (step != null && step != stepOf(chat.id)) found[chat.id] = step;
      } on PluginException {
        // Ohne Netz bleibt der bekannte Stand.
      }
    }
    if (found.isNotEmpty) await _setAskers(_adding(askers, found));
  }

  /// Sagt zu oder ab.
  Future<void> answer(String chatId, Answer answer, String text) async {
    await host.post(chatId, answer.toDraft(text));
    await setAsker(chatId, answer.step);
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

  /// Gespräche mit Abgesagten, deren Eintrag es nicht mehr gibt.
  List<PluginChat> get leftovers => [
    if (knowsAll)
      for (final chat in chats)
        if (!chat.isGroup &&
            stepOf(chat.id) == AskerStep.no &&
            home(entryOf(chat, host.me.id)) == null)
          chat,
  ];

  /// Verlässt [chats] und vergisst ihren Stand.
  Future<void> leave(List<PluginChat> chats) async {
    for (final chat in chats) {
      await host.leaveChat(chat.id);
      await _setAskers({...askers}..remove(chat.id));
      await _setTopics({..._topics}..remove(chat.id));
    }
  }

  // Selbstauskunft.

  /// Ob das eigene Konto in [chat] eine Wohnung mieten will. `null`: Es geht um
  /// einen Tausch oder um keinen Eintrag. Ist er entfernt, zählt, was darüber
  /// bekannt war, sonst gilt er als Angebot.
  bool? seeksIn(PluginChat chat) {
    if (chat.isGroup || chat.isRequest) return null;
    final id = entryOf(chat, host.me.id);
    if (id == null) return null;
    final type = home(id)?.value.type ?? _topics[chat.id];
    if (type == HomeType.swap) return null;
    final isOwn = chat.about.text('owner', 255) == host.me.id;
    return isOwn == (type?.isSeek ?? false);
  }

  Future<void> _setTopics(Map<String, HomeType> value) {
    _topics = value;
    return host.write('topics', _names(value));
  }

  void _noteTopics() {
    final types = {for (final home in homes) home.id: home.value.type};
    final found = {
      for (final chat in chats)
        if (types[entryOf(chat, host.me.id)] case final type?
            when _topics[chat.id] != type)
          chat.id: type,
    };
    if (found.isEmpty) return;
    unawaited(_setTopics(_adding(_topics, found)).catchError((Object _) {}));
  }

  Future<void> setInfo(SelfInfo value) {
    info = value;
    notifyListeners();
    return host.write('info', value.toJson());
  }

  // Tausch zu dritt.

  static String ringKey(SwapRing ring) =>
      [for (final home in ring.homes) home.id].join('|');

  /// Die Kennungen der drei Einträge, damit alle dasselbe Gespräch finden. Der
  /// Server kann sie lesen, sie sind zufällig.
  static List<String> _ringAbout(SwapRing ring) =>
      {for (final home in ring.homes) home.key}.toList()..sort();

  /// Das gemeinsame Gespräch, egal wer von den dreien es begonnen hat.
  String? chatOf(SwapRing ring) {
    final people = {for (final home in ring.homes) home.sender.id};
    final keys = _ringAbout(ring).join('|');
    return chats
        .where(
          (c) =>
              c.isGroup &&
              !c.isRequest &&
              people.contains(c.founder) &&
              c.about.texts('ring', max: 3, length: 40).join('|') == keys,
        )
        .firstOrNull
        ?.id;
  }

  /// Offene Einladungen von jemandem aus [ring]. Worum es geht, steht erst nach
  /// dem Annehmen fest.
  List<PluginChat> invitesFrom(SwapRing ring) {
    final people = {for (final home in ring.homes.skip(1)) home.sender.id};
    return [
      for (final chat in chats)
        if (chat.isGroup && chat.isRequest && people.contains(chat.peer)) chat,
    ];
  }

  /// Lädt die beiden anderen ein. Der Name verrät dem Server nichts über sie.
  Future<String> talkTogether(SwapRing ring) async {
    if (chatOf(ring) case final known?) return known;
    final id = await host.createGroup(
      'Wohnungstausch zu dritt',
      about: {'v': 1, 'ring': _ringAbout(ring)},
      invite: [for (final home in ring.homes.skip(1)) home.sender.id],
    );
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

  /// Vergisst Merkliste, Suchaufträge, eigene Orte, den Stand der Anfragen und
  /// was schon gemeldet wurde. Statt der Kennungen bleibt dafür ein Zeitpunkt,
  /// sonst käme alles noch einmal.
  Future<void> forgetLocal() async {
    await setFilter(const HomeFilter());
    await _setAlerts(const []);
    await _setSaved(const []);
    await setSpots(const []);
    await setInfo(const SelfInfo());
    askers = const {};
    await host.write('askers', null);
    _topics = const {};
    await host.write('topics', null);
    final quiet = [
      now,
      for (final home in homes) home.since,
    ].reduce((a, b) => a.isAfter(b) ? a : b);
    _quiet = quiet;
    await host.write('quiet', quiet.millisecondsSinceEpoch);
    _told.clear();
    await host.write('told', null);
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

  bool _isQuiet(Entry<Home> home) =>
      _quiet != null &&
      home.since.millisecondsSinceEpoch <= _quiet!.millisecondsSinceEpoch;

  @override
  void changed() {
    if (!restored || !ready || isLoading) return;
    _noteTopics();
    final swaps = [
      for (final ring in rings)
        if (!ring.homes.every(_isQuiet) && _told.add(ringKey(ring))) ring,
    ];
    final found = {
      for (final alert in alerts)
        for (final home in news(alert)) home.id: home,
      for (final entry in mine)
        if (entry.value.type.isSeek && entry.value.isOpen(now))
          for (final home in matches(entry))
            if (!_isQuiet(entry) || !_isQuiet(home)) home.id: home,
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
