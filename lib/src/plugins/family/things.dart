import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';

const listKind = 'list';
const itemKind = 'item';
const mealKind = 'meal';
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
    this.who = '',
    this.due,
    this.done,
  });

  static const maxTitle = 120;

  /// So lange steht Erledigtes noch da, um es wieder zu brauchen.
  static const memory = Duration(days: 14);

  final String list;
  final String title;
  final String amount;

  /// Wer es übernimmt, als Matrix-ID.
  final String who;
  final DateTime? due;

  /// Wann es abgehakt wurde.
  final DateTime? done;

  static Item? of(PluginCard card) {
    final data = card.data;
    final (list, title) = (data.text('list', 40), data.text('title', maxTitle));
    if (list.isEmpty || title.isEmpty) return null;
    return Item(
      list: list,
      title: title,
      amount: data.text('amount', 30),
      who: data.text('who', 255),
      due: dayFromCode(data.text('due', 8)),
      done: data.time('done'),
    );
  }

  Map<String, dynamic> toData() => {
    'list': list,
    'title': title,
    if (amount.isNotEmpty) 'amount': amount,
    if (who.isNotEmpty) 'who': who,
    if (due != null) 'due': dayCode(due!),
    if (done != null) 'done': done!.millisecondsSinceEpoch,
  };

  Item ticked(DateTime? at) => Item(
    list: list,
    title: title,
    amount: amount,
    who: who,
    due: due,
    done: at,
  );

  /// Trennt eine Menge vom Rest: „2 kg Mehl“, „3x Milch“, „500g Hack“.
  static (String, String) split(String text) {
    final match = RegExp(
      r'^(\d+(?:[.,]\d+)?\s*(?:x|kg|g|l|ml|Stück|Packungen|Packung|Pck\.?|Dosen|Dose|Flaschen|Flasche|Bund|Kisten|Kiste)?)\s+(\S.*)$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    return match == null ? ('', text.trim()) : (match[1]!.trim(), match[2]!);
  }
}

String? listName(PluginCard card) {
  final name = card.data.text('name', 40);
  return name.isEmpty ? null : name;
}

/// Was es an einem Tag gibt. Die Kennung ist der Tag, deshalb gibt es je Tag nur
/// eins, egal wer es einträgt.
class Meal {
  const Meal(this.title, this.things);

  final String title;

  /// Was dafür einzukaufen ist.
  final List<String> things;

  static String keyOf(DateTime day) => 'meal-${dayCode(day)}';

  static Meal? of(PluginCard card) {
    final title = card.data.text('title', 80);
    return title.isEmpty ? null : Meal(title, card.data.texts('things'));
  }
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
