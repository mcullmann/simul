import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'aisles.dart';
import 'amount.dart';
import 'people.dart';

const listKind = 'list';
const itemKind = 'item';
const mealKind = 'meal';
const recipeKind = 'recipe';
const infoKind = 'info';
const photoKind = 'photo';

/// Diese beiden Listen gibt es immer.
const shopList = 'shop';
const todoList = 'todo';

/// Etwas auf einer Liste.
class Item {
  const Item({
    required this.list,
    required this.title,
    this.amount = '',
    this.aisle,
    this.who = '',
    this.due,
    this.done,
    this.note = '',
    this.repeat = Repeat.none,
    this.first,
    this.turns = const [],
    this.last,
    this.lastBy = '',
  });

  static const maxTitle = 120;

  /// So lange steht Erledigtes noch da.
  static const memory = Duration(days: 14);

  /// So lange bleibt Gekauftes als Vorschlag erhalten.
  static const shopMemory = Duration(days: 120);

  final String list;
  final String title;
  final String amount;

  /// Von Hand gewählte Abteilung. `null`: aus dem Namen erraten.
  final Aisle? aisle;

  /// Wer es übernimmt, siehe [Kin.id].
  final String who;
  final DateTime? due;

  /// Wann es abgehakt wurde. Wiederkehrendes wird nie fertig, es rückt weiter.
  final DateTime? done;
  final String note;
  final Repeat repeat;

  /// Der erste Tag einer Wiederholung, damit sich der 31. nicht verschiebt.
  final DateTime? first;

  /// Wer reihum dran ist. Leer: immer dieselbe Person.
  final List<String> turns;

  /// Wann eine Wiederholung zuletzt erledigt wurde und von wem.
  final DateTime? last;
  final String lastBy;

  Aisle get shelf => aisle ?? Aisle.of(title);

  static Item? of(PluginCard card) {
    final data = card.data;
    final (list, title) = (data.text('list', 40), data.text('title', maxTitle));
    if (list.isEmpty || title.isEmpty) return null;
    return Item(
      list: list,
      title: title,
      amount: data.text('amount', 60),
      aisle: data.pick('aisle', Aisle.values),
      who: data.text('who', 255),
      due: dayFromCode(data.text('due', 8)),
      done: data.time('done'),
      note: data.text('note', 1000),
      repeat: data.pick('repeat', Repeat.values) ?? Repeat.none,
      first: dayFromCode(data.text('first', 8)),
      turns: data.texts('turns', max: 20, length: 255),
      last: data.time('last'),
      lastBy: data.text('lastBy', 255),
    );
  }

  Map<String, dynamic> toData() => {
    'list': list,
    'title': title,
    if (amount.isNotEmpty) 'amount': amount,
    if (aisle != null) 'aisle': aisle!.name,
    if (who.isNotEmpty) 'who': who,
    if (due != null) 'due': dayCode(due!),
    if (done != null) 'done': done!.millisecondsSinceEpoch,
    if (note.isNotEmpty) 'note': note,
    if (repeat != Repeat.none) 'repeat': repeat.name,
    if (first != null) 'first': dayCode(first!),
    if (turns.isNotEmpty) 'turns': turns,
    if (last != null) 'last': last!.millisecondsSinceEpoch,
    if (lastBy.isNotEmpty) 'lastBy': lastBy,
  };

  Item _with({
    String? amount,
    String? who,
    DateTime? due,
    DateTime? done,
    DateTime? last,
    String? lastBy,
  }) => Item(
    list: list,
    title: title,
    amount: amount ?? this.amount,
    aisle: aisle,
    who: who ?? this.who,
    due: due ?? this.due,
    done: done,
    note: note,
    repeat: repeat,
    first: first,
    turns: turns,
    last: last ?? this.last,
    lastBy: lastBy ?? this.lastBy,
  );

  /// Mit den Konten von Personen, die inzwischen eins haben.
  Item forAccounts(String Function(String id) account) => Item(
    list: list,
    title: title,
    amount: amount,
    aisle: aisle,
    who: account(who),
    due: due,
    done: done,
    note: note,
    repeat: repeat,
    first: first,
    turns: [...turns.map(account)],
    last: last,
    lastBy: account(lastBy),
  );

  /// Wieder offen, mit einer neuen Menge.
  Item reopened([String amount = '']) => _with(amount: amount);

  /// Noch offen, mit mehr davon.
  Item withMore(String amount) =>
      _with(amount: Amount.join(this.amount, amount));

  /// Von [by] erledigt. Eine Wiederholung geht zum nächsten Tag und zur nächsten
  /// Person über. Haken zwei zugleich ab, kommt bei beiden dasselbe heraus.
  Item ticked(DateTime at, String by) {
    if (repeat == Repeat.none) return _with(done: at, last: at, lastBy: by);
    final today = dayOf(at);
    final after = due != null && due!.isAfter(today) ? due! : today;
    final start = first ?? due ?? today;
    final next = Occasion(
      title: title,
      day: start,
      repeat: repeat,
    ).days(addDays(after, 1), addDays(after, 800)).first;
    return _with(
      due: next,
      who: turns.isEmpty ? who : turns[(turns.indexOf(who) + 1) % turns.length],
      last: at,
      lastBy: by,
    );
  }
}

/// Eine eigene Liste, zum Einkaufen oder zum Abarbeiten.
class ItemList {
  const ItemList(this.name, {this.shop = false});

  final String name;

  /// Mit Mengen und Abteilungen.
  final bool shop;

  static ItemList? of(PluginCard card) {
    final name = card.data.text('name', 40);
    return name.isEmpty ? null : ItemList(name, shop: card.data.flag('shop'));
  }
}

/// Was es an einem Tag gibt. Die Kennung ist der Tag, deshalb gibt es je Tag nur
/// eins, egal wer es einträgt.
class Meal {
  const Meal(
    this.title,
    this.things, {
    this.recipe = '',
    this.cook = '',
    this.shopped = false,
  });

  final String title;

  /// Was dafür einzukaufen ist.
  final List<String> things;

  /// Kennung des Rezepts, falls es eins gibt.
  final String recipe;

  /// Wer kocht, siehe [Kin.id].
  final String cook;

  /// Ob die Zutaten schon auf dem Einkaufszettel standen.
  final bool shopped;

  static String keyOf(DateTime day) => 'meal-${dayCode(day)}';

  static Meal? of(PluginCard card) {
    final data = card.data;
    final title = data.text('title', 80);
    if (title.isEmpty) return null;
    return Meal(
      title,
      data.texts('things', max: Recipe.maxThings, length: 120),
      recipe: data.text('recipe', 40),
      cook: data.text('cook', 255),
      shopped: data.flag('shopped'),
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    'things': things,
    if (recipe.isNotEmpty) 'recipe': recipe,
    if (cook.isNotEmpty) 'cook': cook,
    if (shopped) 'shopped': true,
  };
}

/// Ein Rezept der Familie.
class Recipe {
  const Recipe({
    required this.title,
    this.things = const [],
    this.steps = '',
    this.portions = 4,
    this.minutes,
    this.link = '',
  });

  static const maxThings = 60;

  final String title;

  /// Je Zutat eine Zeile, etwa „500 g Mehl“.
  final List<String> things;
  final String steps;

  /// Für wie viele Personen [things] reicht.
  final int portions;
  final int? minutes;
  final String link;

  static Recipe? of(PluginCard card) {
    final data = card.data;
    final title = data.text('title', 80);
    if (title.isEmpty) return null;
    return Recipe(
      title: title,
      things: data.texts('things', max: maxThings, length: 120),
      steps: data.text('steps', 8000),
      portions: data.whole('portions', min: 1, max: 50) ?? 4,
      minutes: data.whole('minutes', min: 1, max: 6000),
      link: data.text('link', 500),
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    'things': things,
    if (steps.isNotEmpty) 'steps': steps,
    'portions': portions,
    if (minutes != null) 'minutes': minutes,
    if (link.isNotEmpty) 'link': link,
  };

  List<String> thingsFor(int people) => [
    for (final thing in things) Amount.scale(thing, people / portions),
  ];

  /// Zutaten aus einem Textfeld, je Zeile eine. Aufzählungszeichen fallen weg.
  static List<String> lines(String text) => {
    for (final line in text.split('\n'))
      if (line.trim().replaceFirst(RegExp(r'^[-*•]\s*'), '') case final thing
          when thing.isNotEmpty)
        thing,
  }.take(maxThings).toList();
}

enum InfoType {
  house('Haus und Technik'),
  health('Gesundheit'),
  school('Schule und Kita'),
  sizes('Größen'),
  contact('Kontakte'),
  other('Sonstiges');

  const InfoType(this.label);

  final String label;
}

/// Etwas zum Nachschlagen.
class Info {
  const Info(this.type, this.title, this.text);

  final InfoType type;
  final String title;
  final String text;

  static Info? of(PluginCard card) {
    final title = card.data.text('title', 80);
    if (title.isEmpty) return null;
    return Info(
      card.data.pick('type', InfoType.values) ?? InfoType.other,
      title,
      card.data.text('text', 2000),
    );
  }

  /// Passwörter gehören nicht auf eine Tafel, die alle lesen.
  static bool looksSecret(String text) => RegExp(
    r'passwor[dt]|kennwort|\bpin\b|\btan\b|\bpuk\b',
    caseSensitive: false,
  ).hasMatch(text);
}

/// Bilder zu einem Anlass.
class Album {
  const Album(this.title, this.images);

  final String title;
  final List<PluginImage> images;

  static Album? of(PluginCard card) => card.images.isEmpty
      ? null
      : Album(card.data.text('title', 80), card.images);
}
