import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'aisles.dart';
import 'amount.dart';
import 'people.dart';
import 'things.dart';

export '../../plugin/kit/circle/circle.dart' show Shared;

class FamilyStore extends CircleStore with ForeignCalendars {
  FamilyStore(super.host);

  static final slot = StoreSlot(FamilyStore.new);
  static FamilyStore of(PluginHost host) => slot.of(host);

  @override
  Set<String> get sharedKinds => const {
    occasionKind,
    listKind,
    itemKind,
    mealKind,
    recipeKind,
    personKind,
    infoKind,
    photoKind,
  };

  @override
  bool isStale(PluginCard card) => switch (card.kind) {
    itemKind => switch (Item.of(card)) {
      Item(:final done?, :final list) =>
        now.difference(done) >
            (isShop(list, card.roomId) ? Item.shopMemory : Item.memory),
      _ => false,
    },
    mealKind => switch (dayFromCode(
      card.data.text('key', 40).replaceFirst('meal-', ''),
    )) {
      final day? => daysBetween(day, now) > 60,
      null => true,
    },
    _ => false,
  };

  @override
  String? announce(PluginCard card) {
    final who = shortName(card.sender);
    return switch (card.kind) {
      occasionKind => occasionNews(card, all: hearsAll),
      photoKind when card.images.isNotEmpty => '$who hat Fotos eingestellt',
      itemKind => switch (Item.of(card)) {
        // Wiederkehrendes meldet sich am Vorabend.
        Item(who: final to, done: null, repeat: Repeat.none, :final title)
            when to == host.me.id =>
          '$who bittet dich: $title',
        _ => null,
      },
      _ => null,
    };
  }

  /// Meldet auch Termine, die nur andere betreffen.
  bool hearsAll = false;

  @override
  Future<void> restore() async {
    await super.restore();
    hearsAll = await host.read('hearsAll') == true;
    hidesHealth = await host.read('hidesHealth') != false;
    _aisles = _orderOf(await host.read('aisles'));
  }

  Future<void> setHearsAll(bool value) {
    hearsAll = value;
    notifyListeners();
    return host.write('hearsAll', value);
  }

  /// Wer eine Aufgabe übernimmt, soll es erfahren.
  @override
  Map<String, dynamic> facts(String kind, Map<String, dynamic> data) =>
      kind == itemKind
      ? {'who': data.text('who', 255)}
      : super.facts(kind, data);

  @override
  Iterable<(String, DateTime, String)> reminders() sync* {
    yield* super.reminders();
    if (!reminds) return;
    for (final item in _items) {
      final Item(:title, :due, :done, :who) = item.value;
      if (done != null || due == null) continue;
      if (who != host.me.id && who.isNotEmpty) continue;
      yield (
        'task ${item.key}',
        timeOn(addDays(dayOf(due), -1), 17 * 60),
        'Morgen: $title',
      );
    }
  }

  /// Nennt Arzttermine in Meldungen nicht beim Namen.
  bool hidesHealth = true;

  Future<void> setHidesHealth(bool value) {
    hidesHealth = value;
    notifyListeners();
    changed();
    return host.write('hidesHealth', value);
  }

  @override
  String? spoken(Occasion occasion, DateTime day) =>
      hidesHealth && occasion.type == 'health'
      ? null
      : super.spoken(occasion, day);

  // Antworten: Für jemanden ohne Konto antwortet, wer gerade daran denkt.

  @override
  String idOf(String userId, String who) => who.isEmpty ? userId : who;

  @override
  List<Askee> expected(Occasion occasion) => [
    for (final one in kin)
      // Gilt es für alle, sind nur die gefragt, die selbst antworten können.
      if (occasion.groups.isEmpty
          ? one.member != null
          : occasion.groups.contains(one.id))
        one.member == null
            ? Askee(host.me.id, one.name, one.id)
            : Askee(one.id, one.name),
  ];

  @override
  String askeeName(PluginUser user, String who) =>
      who.isEmpty ? shortName(user) : person(who)?.name ?? shortName(user);

  /// Um Termine von jemandem ohne Konto, etwa einem Kind, kümmern sich alle.
  @override
  bool concerns(Occasion occasion) =>
      occasion.groups.isEmpty ||
      occasion.groups.any((id) => id == host.me.id || !id.startsWith('@'));

  // Personen.

  /// Alle, die dazugehören: erst wer ein Konto hat, dann die anderen.
  List<Kin> get kin => _kin ??= _people();
  List<Kin>? _kin;
  Map<String, String>? _links;
  List<Shared<Occasion>>? _occasions;
  List<Shared<Item>>? _allItems;

  @override
  void forget() {
    _kin = null;
    _links = null;
    _occasions = null;
    _allItems = null;
    super.forget();
  }

  /// Personen, die inzwischen ein Konto haben. Was noch ihre alte Kennung nennt,
  /// gilt für das Konto.
  Map<String, String> get _accounts => _links ??= {
    for (final card in shared(personKind, Person.of))
      if (card.value.name.isNotEmpty && _isMember(card.value.user))
        Kin.idOf(card.key): card.value.user,
  };

  bool _isMember(String user) =>
      members.any((member) => !member.invited && member.user.id == user);

  String _account(String id) => _accounts[id] ?? id;

  @override
  List<Shared<Occasion>> get occasions => _occasions ??= _accounts.isEmpty
      ? super.occasions
      : [
          for (final item in super.occasions)
            if (item.value.groups.any(_accounts.containsKey))
              Shared(
                item.card,
                item.key,
                Occasion.of({
                  ...item.value.toData(),
                  'groups': [...item.value.groups.map(_account)],
                })!,
                item.stamp,
              )
            else
              item,
        ];

  List<Kin> _people() {
    final cards = shared(personKind, Person.of);
    final ofUser = {
      // Das zuletzt Geänderte steht vorn und soll gelten.
      for (final card in cards.reversed)
        if (card.value.user.isNotEmpty) card.value.user: card,
    };
    final joined = [
      for (final member in members)
        if (!member.invited) member,
    ];
    final others =
        [
          for (final card in cards)
            if (card.value.name.isNotEmpty && !_isMember(card.value.user)) card,
        ]..sort(
          (a, b) =>
              a.value.name.toLowerCase().compareTo(b.value.name.toLowerCase()),
        );
    final chosen = {
      for (final member in joined)
        member.user.id: ofUser[member.user.id]?.value.tint,
      for (final card in others) Kin.idOf(card.key): card.value.tint,
    };
    // Nach Kennung, damit ohne Wahl alle Geräte dieselben Farben zeigen.
    final used = {...chosen.values.nonNulls};
    final tints = <String, int>{
      for (final id in chosen.keys.toList()..sort())
        id: chosen[id] ?? _firstFree(used),
    };
    return [
      for (final member in joined)
        Kin(
          id: member.user.id,
          name: shortName(member.user),
          tint: tints[member.user.id]!,
          isOwn: member.isOwn,
          member: member.user,
          card: ofUser[member.user.id],
        ),
      for (final card in others)
        Kin(
          id: Kin.idOf(card.key),
          name: card.value.name,
          tint: tints[Kin.idOf(card.key)]!,
          card: card,
        ),
    ];
  }

  /// Die erste Farbe, die noch niemand hat, und merkt sie sich in [used].
  static int _firstFree(Set<int> used) {
    for (var i = 0; i < personColors.length; i++) {
      if (used.add(i)) return i;
    }
    return used.length % personColors.length;
  }

  int get freeTint => _firstFree({for (final one in kin) one.tint});

  Kin? person(String id) {
    final account = _account(id);
    return kin.where((k) => k.id == account).firstOrNull;
  }

  Future<void> savePerson(Person person, {String? key}) => put(
    personKind,
    person.toData(),
    text: person.name.isEmpty ? 'Farbe geändert' : person.name,
    key: key,
  );

  // Listen.

  /// Die zwei festen, danach die eigenen, älteste zuerst.
  Map<String, ItemList> get lists => {
    shopList: const ItemList('Einkauf', shop: true),
    todoList: const ItemList('Aufgaben'),
    for (final list in shared(listKind, ItemList.of).reversed)
      list.key: list.value,
  };

  /// Ob [list] ein Einkaufszettel ist, im gewählten Kreis oder in [boardId].
  bool isShop(String list, [String? boardId]) {
    if (list == shopList) return true;
    if (boardId == null || boardId == circle?.id) {
      return lists[list]?.shop ?? false;
    }
    return cards.any(
      (c) =>
          c.kind == listKind &&
          c.roomId == boardId &&
          c.data.text('key', 40) == list &&
          c.data.flag('shop'),
    );
  }

  /// Die Abteilungen in der Reihenfolge des eigenen Ladens, nur auf diesem
  /// Gerät.
  List<Aisle> get aisles => _aisles;
  List<Aisle> _aisles = Aisle.values;

  static List<Aisle> _orderOf(Object? names) => {
    if (names is List<dynamic>)
      for (final name in names) ?Aisle.values.asNameMap()[name],
    ...Aisle.values,
  }.toList();

  Future<void> setAisles(List<Aisle> order) {
    _aisles = _orderOf([for (final aisle in order) aisle.name]);
    notifyListeners();
    return host.write('aisles', [for (final aisle in _aisles) aisle.name]);
  }

  List<Shared<Item>> get _items => _allItems ??= [
    for (final item in shared(itemKind, Item.of))
      Shared(item.card, item.key, item.value.forAccounts(_account), item.stamp),
  ];

  Shared<Item>? item(String key) =>
      _items.where((i) => i.key == key).firstOrNull;

  /// Offenes: beim Einkauf nach Abteilung, sonst mit Tag zuerst, danach in der
  /// Reihenfolge, in der es dazukam.
  List<Shared<Item>> open(String list) {
    final shop = isShop(list);
    int rank(Item item) => shop
        ? _aisles.indexOf(item.shelf)
        : item.due?.millisecondsSinceEpoch ?? 1 << 52;
    final open = [
      for (final item in _items.reversed)
        if (item.value.list == list && item.value.done == null) item,
    ];
    // List.sort hält gleiche Ränge nicht in ihrer Reihenfolge.
    final order = {for (final (i, item) in open.indexed) item.key: i};
    return open..sort((a, b) {
      final byRank = rank(a.value).compareTo(rank(b.value));
      return byRank != 0 ? byRank : order[a.key]!.compareTo(order[b.key]!);
    });
  }

  List<Shared<Item>> done(String list) => [
    for (final item in _items)
      if (item.value.list == list &&
          item.value.done != null &&
          now.difference(item.value.done!) <= Item.memory)
        item,
  ];

  /// Eigene Aufgaben ohne Tag und alles, was bis [day] fällig ist.
  List<Shared<Item>> dueBy(DateTime day) => [
    for (final MapEntry(:key, :value) in lists.entries)
      if (!value.shop)
        for (final item in open(key))
          if (switch (item.value.due) {
            final due? => !due.isAfter(day),
            null => item.value.who == host.me.id,
          })
            item,
  ];

  /// Vorschläge beim Tippen: was es schon einmal gab, danach Bekanntes.
  List<String> suggest(String list, String text, {int max = 6}) {
    final wanted = Amount.split(text).$2.toLowerCase();
    if (wanted.length < 2) return const [];
    final open = {
      for (final item in this.open(list)) item.value.title.toLowerCase(),
    };
    final seen = <String>{wanted, ...open};
    return [
          for (final item in _items)
            if (item.value.list == list && item.value.done != null)
              item.value.title,
          if (isShop(list))
            for (final (name, _) in Aisle.goods) name,
        ]
        .where(
          (name) =>
              name.toLowerCase().startsWith(wanted) &&
              seen.add(name.toLowerCase()),
        )
        .take(max)
        .toList();
  }

  /// Trägt etwas ein. Beim Einkauf sind mehrere Dinge mit Komma erlaubt, und
  /// was schon dasteht, bekommt nur eine größere Menge.
  Future<void> add(
    String list,
    String text, {
    String who = '',
    DateTime? due,
  }) async {
    if (!isShop(list)) {
      final title = text.trim();
      if (title.isEmpty) return;
      await saveItem(Item(list: list, title: title, who: who, due: due));
      return;
    }
    // Ein Komma ohne Leerzeichen gehört zur Zahl: „1,5 l Milch“.
    for (final part in text.split(RegExp(r',\s+|[;\n]'))) {
      final (amount, title) = Amount.split(part);
      if (title.isEmpty) continue;
      final same = _items
          .where(
            (i) =>
                i.value.list == list &&
                i.value.title.toLowerCase() == title.toLowerCase(),
          )
          .firstOrNull;
      switch (same?.value) {
        case null:
          await saveItem(Item(list: list, title: title, amount: amount));
        case Item(done: null) && final item:
          if (amount.isEmpty) continue;
          await saveItem(item.withMore(amount), key: same!.key);
        case final item:
          await saveItem(item.reopened(amount), key: same!.key);
      }
    }
  }

  Future<void> saveItem(Item item, {String? key}) => put(
    itemKind,
    item.toData(),
    text:
        '${item.done == null ? '' : 'Erledigt: '}'
        '${[item.amount, item.title].where((t) => t.isNotEmpty).join(' ')}',
    key: key,
  );

  /// Hakt ab oder holt zurück.
  Future<void> tick(Shared<Item> item) => saveItem(
    item.value.done == null
        ? item.value.ticked(now, host.me.id)
        : item.value.reopened(),
    key: item.key,
  );

  Future<String> addList(ItemList list) => put(listKind, {
    'name': list.name,
    if (list.shop) 'shop': true,
  }, text: 'Neue Liste: ${list.name}');

  /// Entfernt eine eigene Liste mit allem, was darauf steht.
  Future<void> dropList(String id) async {
    for (final item in _items.where((i) => i.value.list == id).toList()) {
      await drop(item);
    }
    final list = shared(listKind, ItemList.of).where((l) => l.key == id);
    if (list.isNotEmpty) await drop(list.first);
  }

  // Essen.

  Shared<Meal>? meal(DateTime day) => shared(
    mealKind,
    Meal.of,
  ).where((m) => m.key == Meal.keyOf(day)).firstOrNull;

  /// `null` oder ein leerer Titel nimmt den Eintrag heraus.
  Future<void> setMeal(DateTime day, Meal? meal) async {
    if (meal == null || meal.title.isEmpty) {
      if (this.meal(day) case final old?) await drop(old);
      return;
    }
    await put(
      mealKind,
      meal.toData(),
      text: '${showDay(day)}: ${meal.title}',
      key: Meal.keyOf(day),
    );
  }

  /// Was für diese Tage noch einzukaufen ist, Gleiches zusammengezählt.
  List<String> toShop(Iterable<DateTime> days) {
    final sums = <String, (String, String)>{};
    for (final day in days) {
      final meal = this.meal(day)?.value;
      if (meal == null || meal.shopped) continue;
      for (final thing in meal.things) {
        final (amount, title) = Amount.split(thing);
        final known = sums[title.toLowerCase()];
        sums[title.toLowerCase()] = (
          Amount.join(known?.$1 ?? '', amount),
          known?.$2 ?? title,
        );
      }
    }
    return [
      for (final (amount, title) in sums.values)
        amount.isEmpty ? title : '$amount $title',
    ];
  }

  /// Setzt [things] auf den Zettel und merkt sich, dass diese Tage besorgt sind.
  Future<void> shopFor(Iterable<DateTime> days, List<String> things) async {
    for (final thing in things) {
      await add(shopList, thing);
    }
    for (final day in days) {
      final meal = this.meal(day)?.value;
      if (meal == null || meal.shopped || meal.things.isEmpty) continue;
      await setMeal(
        day,
        Meal(
          meal.title,
          meal.things,
          recipe: meal.recipe,
          cook: meal.cook,
          shopped: true,
        ),
      );
    }
  }

  List<Shared<Recipe>> get recipes => [...shared(recipeKind, Recipe.of)]
    ..sort(
      (a, b) =>
          a.value.title.toLowerCase().compareTo(b.value.title.toLowerCase()),
    );

  Shared<Recipe>? recipe(String key) =>
      shared(recipeKind, Recipe.of).where((r) => r.key == key).firstOrNull;

  Future<String> saveRecipe(Recipe recipe, {String? key}) => put(
    recipeKind,
    recipe.toData(),
    text: [recipe.title, ...recipe.things, recipe.steps].join('\n').trim(),
    key: key,
  );

  // Nachschlagen und Fotos.

  List<Shared<Info>> get infos => [...shared(infoKind, Info.of)]
    ..sort(
      (a, b) =>
          a.value.title.toLowerCase().compareTo(b.value.title.toLowerCase()),
    );

  Future<void> saveInfo(Info info, {String? key}) => put(
    infoKind,
    {'type': info.type.name, 'title': info.title, 'text': info.text},
    text: '${info.title}\n${info.text}',
    key: key,
  );

  List<Shared<Album>> get albums => shared(photoKind, Album.of);

  Future<void> addPhotos(String title, List<NewImage> images) => put(
    photoKind,
    {'title': title},
    text: title.isEmpty ? 'Fotos' : 'Fotos: $title',
    images: images,
  );
}
