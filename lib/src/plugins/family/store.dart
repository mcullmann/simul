import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'things.dart';

class FamilyStore extends CircleStore {
  FamilyStore(super.host);

  static final slot = StoreSlot(FamilyStore.new);
  static FamilyStore of(PluginHost host) => slot.of(host);

  @override
  Set<String> get sharedKinds => const {
    occasionKind,
    listKind,
    itemKind,
    mealKind,
    infoKind,
    photoKind,
  };

  @override
  bool isStale(PluginCard card) => switch (card.kind) {
    itemKind => switch (Item.of(card)?.done) {
      final done? => now.difference(done) > Item.memory,
      null => false,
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
      occasionKind => switch (Occasion.of(card.data)) {
        final o? => '$who hat eingetragen: ${o.title}, ${showDay(o.day)}',
        null => null,
      },
      photoKind when card.images.isNotEmpty => '$who hat Fotos eingestellt',
      itemKind when Item.of(card)?.who == host.me.id =>
        '$who bittet dich: ${Item.of(card)!.title}',
      _ => null,
    };
  }

  @override
  bool concerns(Occasion occasion) =>
      occasion.groups.isEmpty || occasion.groups.contains(host.me.id);

  // Listen.

  /// Kennung und Name: die zwei festen, danach die eigenen, älteste zuerst.
  Map<String, String> get lists => {
    shopList: 'Einkauf',
    todoList: 'Aufgaben',
    for (final list in shared(listKind, listName).reversed)
      list.key: list.value,
  };

  List<Shared<Item>> get _items => shared(itemKind, Item.of);

  /// Offenes in der Reihenfolge, in der es dazukam. Mit Tag zuerst.
  List<Shared<Item>> open(String list) =>
      [
        for (final item in _items.reversed)
          if (item.value.list == list && item.value.done == null) item,
      ]..sort(
        (a, b) => switch ((a.value.due, b.value.due)) {
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
          (final a?, final b?) => a.compareTo(b),
        },
      );

  List<Shared<Item>> done(String list) => [
    for (final item in _items)
      if (item.value.list == list &&
          item.value.done != null &&
          now.difference(item.value.done!) <= Item.memory)
        item,
  ];

  /// Eigene Aufgaben und solche, die heute fällig sind.
  List<Shared<Item>> get dueToday => [
    for (final list in lists.keys)
      if (list != shopList)
        for (final item in open(list))
          if (item.value.who == host.me.id ||
              item.value.due != null && !item.value.due!.isAfter(now))
            item,
  ];

  /// Trägt etwas ein. Steht es schon offen da, geschieht nichts.
  Future<void> add(
    String list,
    String text, {
    String who = '',
    DateTime? due,
  }) async {
    final (amount, title) = list == shopList
        ? Item.split(text)
        : ('', text.trim());
    if (title.isEmpty) return;
    final same = _items
        .where(
          (i) =>
              i.value.list == list &&
              i.value.title.toLowerCase() == title.toLowerCase(),
        )
        .firstOrNull;
    if (same != null && same.value.done == null && amount.isEmpty) return;
    final item = Item(
      list: list,
      title: title,
      amount: amount,
      who: who,
      due: due,
    );
    await saveItem(item, key: list == shopList ? same?.key : null);
  }

  Future<void> saveItem(Item item, {String? key}) => put(
    itemKind,
    item.toData(),
    text:
        '${item.done == null ? '' : 'Erledigt: '}'
        '${[item.amount, item.title].where((t) => t.isNotEmpty).join(' ')}',
    key: key,
  );

  Future<void> tick(Shared<Item> item) => saveItem(
    item.value.ticked(item.value.done == null ? now : null),
    key: item.key,
  );

  Future<String> addList(String name) =>
      put(listKind, {'name': name}, text: 'Neue Liste: $name');

  /// Entfernt eine eigene Liste mit allem, was darauf steht.
  Future<void> dropList(String id) async {
    for (final item in _items.where((i) => i.value.list == id).toList()) {
      await drop(item);
    }
    final list = shared(listKind, listName).where((l) => l.key == id);
    if (list.isNotEmpty) await drop(list.first);
  }

  // Essen.

  Shared<Meal>? meal(DateTime day) => shared(
    mealKind,
    Meal.of,
  ).where((m) => m.key == Meal.keyOf(day)).firstOrNull;

  Future<void> setMeal(DateTime day, String title, List<String> things) async {
    if (title.isEmpty) {
      if (meal(day) case final old?) await drop(old);
      return;
    }
    await put(
      mealKind,
      {'title': title, 'things': things},
      text: '${showDay(day)}: $title',
      key: Meal.keyOf(day),
    );
  }

  // Nachschlagen und Fotos.

  List<Shared<Info>> get infos => shared(infoKind, Info.of)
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
