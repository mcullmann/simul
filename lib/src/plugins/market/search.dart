import '../../plugin/api.dart';
import 'categories.dart';
import 'listing.dart';

enum Sort {
  newest('Neueste zuerst'),
  nearest('Nächste zuerst'),
  cheapest('Günstigste zuerst'),
  dearest('Teuerste zuerst');

  const Sort(this.label);

  final String label;
}

/// Wonach gesucht wird. Gesucht wird nur auf dem Gerät.
class Query {
  const Query({
    this.words = '',
    this.types = const {},
    this.category,
    this.part,
    this.minCents,
    this.maxCents,
    this.radiusKm,
    this.conditions = const {},
    this.shippingOnly = false,
    this.picturesOnly = false,
    this.privateOnly = false,
    this.freeOnly = false,
    this.attributes = const {},
    this.sort = Sort.newest,
  });

  /// Alle Wörter müssen vorkommen, eines mit `-` davor darf es nicht.
  final String words;

  /// Leer: alle.
  final Set<ListingType> types;
  final String? category;
  final String? part;
  final int? minCents;
  final int? maxCents;

  /// Umkreis um den eigenen Ort. Was verschickt wird, zählt immer dazu.
  final int? radiusKm;
  final Set<Condition> conditions;
  final bool shippingOnly;
  final bool picturesOnly;
  final bool privateOnly;

  /// Reserviertes weglassen.
  final bool freeOnly;

  /// Auswahl als Text, Zahlen als `[von, bis]`.
  final Map<String, Object> attributes;
  final Sort sort;

  /// Wie viele Filter gesetzt sind, ohne Suchwörter, Art und Sortierung.
  int get filterCount =>
      (category == null ? 0 : 1) +
      (part == null ? 0 : 1) +
      (minCents == null && maxCents == null ? 0 : 1) +
      (radiusKm == null ? 0 : 1) +
      (conditions.isEmpty ? 0 : 1) +
      (shippingOnly ? 1 : 0) +
      (picturesOnly ? 1 : 0) +
      (privateOnly ? 1 : 0) +
      (freeOnly ? 1 : 0) +
      attributes.length;

  bool get isEmpty => words.trim().isEmpty && types.isEmpty && filterCount == 0;

  Query copyWith({
    String? words,
    Set<ListingType>? types,
    Sort? sort,
    int? Function()? radiusKm,
    String? Function()? category,
  }) => Query(
    words: words ?? this.words,
    types: types ?? this.types,
    category: category == null ? this.category : category(),
    part: category == null ? part : null,
    minCents: minCents,
    maxCents: maxCents,
    radiusKm: radiusKm == null ? this.radiusKm : radiusKm(),
    conditions: conditions,
    shippingOnly: shippingOnly,
    picturesOnly: picturesOnly,
    privateOnly: privateOnly,
    freeOnly: freeOnly,
    attributes: category == null ? attributes : const {},
    sort: sort ?? this.sort,
  );

  Map<String, dynamic> toJson() => {
    'words': words,
    'types': [for (final type in types) type.name],
    'category': ?category,
    'part': ?part,
    'minCents': ?minCents,
    'maxCents': ?maxCents,
    'radiusKm': ?radiusKm,
    'conditions': [for (final condition in conditions) condition.name],
    'shippingOnly': shippingOnly,
    'picturesOnly': picturesOnly,
    'privateOnly': privateOnly,
    'freeOnly': freeOnly,
    'attributes': attributes,
    'sort': sort.name,
  };

  static Query fromJson(Object? json) {
    if (json is! Map) return const Query();
    Set<T> names<T extends Enum>(String key, List<T> values) => {
      for (final value in values)
        if (json[key] case final List given when given.contains(value.name))
          value,
    };
    int? number(String key) => json[key] is int ? json[key] as int : null;
    final words = json['words'], category = json['category'];
    final part = json['part'], attributes = json['attributes'];
    return Query(
      words: words is String ? words : '',
      types: names('types', ListingType.values),
      category: category is String ? category : null,
      part: part is String ? part : null,
      minCents: number('minCents'),
      maxCents: number('maxCents'),
      radiusKm: number('radiusKm'),
      conditions: names('conditions', Condition.values),
      shippingOnly: json['shippingOnly'] == true,
      picturesOnly: json['picturesOnly'] == true,
      privateOnly: json['privateOnly'] == true,
      freeOnly: json['freeOnly'] == true,
      attributes: {
        if (attributes is Map)
          for (final MapEntry(:key, :value) in attributes.entries)
            if (key is String && (value is String || value is List))
              key: value as Object,
      },
      sort: Sort.values.firstWhere(
        (s) => s.name == json['sort'],
        orElse: () => Sort.newest,
      ),
    );
  }

  /// Ein Name für den Suchauftrag.
  String get label {
    final category = this.category == null ? null : categoryOf(this.category);
    return [
      if (words.trim().isNotEmpty) '„${words.trim()}“',
      for (final type in types) type.label,
      if (category != null) category.parts[part] ?? category.label,
      if (radiusKm case final km?) '$km km',
    ].join(' · ').ifEmpty('Alle Anzeigen');
  }

  /// [typos] lässt auch Wörter gelten, die sich in einem Buchstaben
  /// unterscheiden.
  bool matches(Ad ad, {PluginPlace? home, bool typos = false}) {
    final listing = ad.listing;
    if (types.isNotEmpty && !types.contains(listing.type)) return false;
    if (category != null && listing.category != category) return false;
    if (part != null && listing.part != part) return false;
    if (minCents != null || maxCents != null) {
      final cents = effectiveCents(listing);
      if (cents == null) return false;
      if (minCents case final min? when cents < min) return false;
      if (maxCents case final max? when cents > max) return false;
    }
    if (radiusKm case final radius? when home != null && !listing.shipping) {
      final distance = distanceKm(listing, home);
      if (distance == null || distance > radius) return false;
    }
    if (conditions.isNotEmpty && !conditions.contains(listing.condition)) {
      return false;
    }
    if (shippingOnly && !listing.shipping) return false;
    if (picturesOnly && ad.card.images.isEmpty) return false;
    if (privateOnly && listing.isTrader) return false;
    if (freeOnly && listing.state != ListingState.open) return false;
    if (!_attributesMatch(listing)) return false;
    return _wordsMatch(ad, typos: typos);
  }

  bool _attributesMatch(Listing listing) {
    for (final MapEntry(:key, value: wanted) in attributes.entries) {
      final given = listing.attributes[key];
      if (given == null) return false;
      if (wanted is List) {
        final from = wanted.firstOrNull, to = wanted.elementAtOrNull(1);
        if (given is! num) return false;
        if (from is num && given < from) return false;
        if (to is num && given > to) return false;
      } else if (!fold('$given').contains(fold('$wanted'))) {
        return false;
      }
    }
    return true;
  }

  bool _wordsMatch(Ad ad, {required bool typos}) {
    final text = SearchText.of(ad.listing);
    for (final word in _wanted) {
      if (word.startsWith('-')) {
        if (word.length > 1 && text.has(word.substring(1))) return false;
      } else if (!text.has(word) && !(typos && text.nearly(word))) {
        return false;
      }
    }
    return true;
  }

  List<String> get _wanted => _split[this] ??= [
    for (final word in fold(words, keepMinus: true).split(' '))
      if (word.isNotEmpty) word,
  ];
}

final _split = Expando<List<String>>();

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Vergleichbare Form: klein, ohne Satzzeichen, `ä` wie `a` und `ae`. Buchstaben
/// und Ziffern stehen getrennt, damit `iphone13` auch `iPhone 13` findet.
String fold(String text, {bool keepMinus = false}) => text
    .toLowerCase()
    .replaceAllMapped(_umlauts, (m) => _plain[m[0]]!)
    // Ein Minus zählt nur vor einem Wort.
    .replaceAll(keepMinus ? _allButMinus : _allPunctuation, ' ')
    .replaceAll(_seam, ' ')
    .replaceAll(_spaces, ' ')
    .trim();

const _plain = {
  'ä': 'a',
  'ö': 'o',
  'ü': 'u',
  'ae': 'a',
  'oe': 'o',
  'ue': 'u',
  'ß': 'ss',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
};
final _umlauts = RegExp(_plain.keys.join('|'));
final _allButMinus = RegExp(r'(?<=\S)-|[^\p{L}\p{N}\s-]', unicode: true);
final _allPunctuation = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final _seam = RegExp(r'(?<=\p{L})(?=\p{N})|(?<=\p{N})(?=\p{L})', unicode: true);
final _spaces = RegExp(r'\s+');
final _digits = RegExp(r'^\d+$');

/// Der Wortstamm, grob: `Rennräder` und `Rennrad` werden gleich.
String stem(String word) {
  for (final end in const ['ern', 'en', 'er', 'es', 'e', 'n', 's']) {
    if (word.length - end.length >= 4 && word.endsWith(end)) {
      return word.substring(0, word.length - end.length);
    }
  }
  return word;
}

/// Verschiedene Wörter für dasselbe, in der Form von [stem].
final _same = () {
  final all = <String, Set<String>>{};
  for (final group in const [
    'sofa couch',
    'handy smartphone mobiltelefon',
    'fernseher tv',
    'fahrrad rad bike velo',
    'laptop notebook',
    'computer pc rechner',
    'monitor bildschirm',
    'lampe leuchte',
    'spulmaschine geschirrspuler',
    'kopfhorer headset',
    'ticket eintrittskarte',
    'auto pkw wagen',
    'wohnung apartment',
    'kinderwagen buggy',
    'kommode sideboard',
    'grill bbq',
    'geschenk verschenken',
  ]) {
    final words = {for (final word in group.split(' ')) stem(word)};
    for (final word in words) {
      (all[word] ??= {}).addAll(words);
    }
  }
  return all;
}();

/// Alles, worin bei einer Anzeige gesucht wird. Einmal je Anzeige zerlegt, denn
/// gesucht wird bei jedem Buchstaben.
class SearchText {
  SearchText._(this._text, String important)
    : _stems = {for (final word in _text.split(' ')) stem(word)},
      _important = {
        for (final word in important.split(' '))
          if (word.length > 3) stem(word),
      };

  static final _all = Expando<SearchText>();

  static SearchText of(Listing listing) => _all[listing] ??= () {
    final category = categoryOf(listing.category);
    final important = fold(
      [
        listing.title,
        category.label,
        category.parts[listing.part] ?? '',
        listing.place?.name ?? '',
        ...listing.attributes.values,
      ].join(' '),
    );
    final rest = fold(
      [listing.text, listing.swapFor, listing.place?.postcode ?? ''].join(' '),
    );
    return SearchText._('$important $rest', important);
  }();

  final String _text;
  final Set<String> _stems;

  /// Wörter aus Titel, Kategorie, Ort und Angaben. Nur hier zählen Tippfehler.
  final Set<String> _important;

  /// Ob [word] vorkommt, auch als Teil, in anderer Form oder als anderes Wort
  /// für dasselbe.
  bool has(String word) {
    if (_digits.hasMatch(word)) {
      // `13` meint nicht `130`, `317` aber schon `31785`.
      return word.length > 2
          ? ' $_text'.contains(' $word')
          : _stems.contains(word);
    }
    if (_text.contains(word)) return true;
    final base = stem(word);
    if (base.length > 3 && _text.contains(base)) return true;
    return _same[base]?.any(
          (other) => _stems.any(
            (s) => s == other || (other.length > 3 && s.endsWith(other)),
          ),
        ) ??
        false;
  }

  /// Ob ein ähnliches Wort vorkommt, mit einem Buchstaben Unterschied.
  bool nearly(String word) {
    final base = stem(word);
    return base.length > 4 && _important.any((other) => _oneOff(base, other));
  }
}

/// Ob ein Buchstabe fehlt, zu viel ist, falsch ist oder zwei vertauscht sind.
bool _oneOff(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var x = a.length, y = b.length;
  while (x > start && y > start && a[x - 1] == b[y - 1]) {
    x--;
    y--;
  }
  final left = a.substring(start, x), right = b.substring(start, y);
  if (left.length <= 1 && right.length <= 1) return true;
  return left.length == 2 &&
      right.length == 2 &&
      left[0] == right[1] &&
      left[1] == right[0];
}

/// Was es kostet; Geschenktes und kostenlos Verliehenes 0. `null`: unbekannt.
int? effectiveCents(Listing listing) => switch (listing.type) {
  ListingType.give => 0,
  ListingType.lend || ListingType.help
      when listing.cents == null && listing.priceKind != PriceKind.onRequest =>
    0,
  _ => listing.priceKind == PriceKind.onRequest ? null : listing.cents,
};

double? distanceKm(Listing listing, PluginPlace? home) =>
    home == null ? null : listing.place?.distanceTo(home);

/// Darunter gilt ein Ort als derselbe; genauer als eine Postleitzahl geht es
/// ohnehin nicht.
const nearKm = 1.5;

/// `4 km`, ganz nah ohne falsche Genauigkeit.
String showDistance(double km) =>
    km < nearKm ? 'in der Nähe' : '${km.round()} km';

/// Was passt, in der gewählten Reihenfolge. Mit [typos] folgen danach Treffer
/// mit einem Tippfehler.
List<Ad> search(
  Iterable<Ad> ads,
  Query query, {
  PluginPlace? home,
  bool typos = false,
}) {
  final exact = <Ad>[], close = <Ad>[];
  for (final ad in ads) {
    if (query.matches(ad, home: home)) {
      exact.add(ad);
    } else if (typos && query.matches(ad, home: home, typos: true)) {
      close.add(ad);
    }
  }
  return [..._sorted(exact, query, home), ..._sorted(close, query, home)];
}

List<Ad> _sorted(List<Ad> found, Query query, PluginPlace? home) {
  int newest(Ad a, Ad b) => b.at.compareTo(a.at);

  /// Unbekanntes ans Ende, Gleiches nach Alter.
  int by(num? a, num? b, Ad x, Ad y, {bool down = false}) {
    if (a == null || b == null) {
      return a == b ? newest(x, y) : (a == null ? 1 : -1);
    }
    final order = down ? b.compareTo(a) : a.compareTo(b);
    return order == 0 ? newest(x, y) : order;
  }

  found.sort(
    (a, b) => switch (query.sort) {
      Sort.newest => newest(a, b),
      Sort.nearest => by(
        distanceKm(a.listing, home),
        distanceKm(b.listing, home),
        a,
        b,
      ),
      Sort.cheapest => by(
        effectiveCents(a.listing),
        effectiveCents(b.listing),
        a,
        b,
      ),
      Sort.dearest => by(
        effectiveCents(a.listing),
        effectiveCents(b.listing),
        a,
        b,
        down: true,
      ),
    },
  );
  return found;
}

const _fillers = {
  'aber',
  'alles',
  'auch',
  'biete',
  'dem',
  'den',
  'der',
  'des',
  'die',
  'das',
  'ein',
  'eine',
  'einen',
  'einer',
  'eines',
  'fur',
  'gebraucht',
  'gebrauchte',
  'gebrauchtes',
  'gern',
  'gesucht',
  'gut',
  'gute',
  'guter',
  'gutes',
  'ich',
  'mit',
  'neu',
  'neue',
  'neues',
  'oder',
  'ohne',
  'sehr',
  'suche',
  'und',
  'verkaufe',
  'von',
  'zum',
  'zur',
};

Set<String> _keywords(Listing listing) => {
  for (final word in fold(listing.title).split(' '))
    if (word.length > 2 && !_fillers.contains(word)) word,
};

/// Was aus der jeweils anderen Richtung passt: Angebote zu einem Gesuch und
/// Gesuche zu einem Angebot, das Beste zuerst.
List<Ad> counterparts(
  Listing own,
  Iterable<Ad> ads, {
  required String me,
  int max = 6,
}) {
  final words = _keywords(own);
  final scored = <(double, Ad)>[];
  for (final ad in ads) {
    final other = ad.listing;
    if (ad.card.sender.id == me ||
        other.state != ListingState.open ||
        other.type.isWanted == own.type.isWanted) {
      continue;
    }
    final shared = _keywords(other)
        .where((w) => words.any((own) => own == w || _related(own, w)));
    if (shared.isEmpty) continue;
    final wanted = own.type.isWanted ? own : other;
    final offered = own.type.isWanted ? other : own;
    final price = effectiveCents(offered);
    if (wanted.cents case final limit? when price != null) {
      // Etwas Verhandlungsspielraum.
      if (price > limit * 1.25) continue;
    }
    var score = shared.length.toDouble();
    if (other.category == own.category) score += 0.5;
    final here = own.place, there = other.place;
    if (here != null && there != null && !offered.shipping) {
      final distance = here.distanceTo(there);
      if (distance > 100) continue;
      score -= distance / 200;
    }
    scored.add((score, ad));
  }
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, ad) in scored.take(max)) ad];
}

/// `Kinderrad` und `Rad`, `Regal` und `Regale`.
bool _related(String a, String b) {
  final (short, long) = a.length < b.length ? (a, b) : (b, a);
  if (short.length < 3) return false;
  return long.endsWith(short) || (short.length > 3 && long.startsWith(short));
}

final _hints = {
  for (final (place, words) in const [
    (
      'home/furniture',
      'sofa tisch schreibtisch regal schrank stuhl bett kommode sessel matratze',
    ),
    ('home/lamp', 'lampe teppich vorhang spiegel vase'),
    ('home/kitchen', 'geschirr topf pfanne besteck'),
    (
      'home/appliance',
      'waschmaschine kühlschrank staubsauger mikrowelle trockner herd spülmaschine',
    ),
    ('home/garden', 'rasenmäher pflanze gartenstuhl grill sonnenschirm'),
    (
      'home/tools',
      'bohrmaschine akkuschrauber säge leiter hammer werkzeug fliesen',
    ),
    ('tech/phone', 'handy smartphone iphone tablet ipad'),
    ('tech/computer', 'laptop notebook monitor drucker computer tastatur'),
    ('tech/audio', 'kopfhörer lautsprecher verstärker plattenspieler'),
    ('tech/tv', 'fernseher beamer'),
    ('tech/camera', 'kamera objektiv stativ'),
    ('tech/console', 'konsole playstation xbox nintendo'),
    ('clothes/', 'jacke hose kleid pullover mantel hemd'),
    ('clothes/shoes', 'schuhe stiefel sneaker'),
    ('clothes/bags', 'handtasche rucksack koffer'),
    ('kids/stroller', 'kinderwagen kindersitz buggy'),
    ('kids/toys', 'lego puppe spielzeug holzeisenbahn'),
    ('kids/furniture', 'wickelkommode hochstuhl kinderbett'),
    ('bike/', 'fahrrad'),
    ('bike/road', 'rennrad'),
    ('bike/mtb', 'mountainbike'),
    ('bike/ebike', 'ebike pedelec'),
    ('bike/kids', 'kinderrad kinderfahrrad laufrad'),
    ('car/car', 'auto pkw kombi'),
    ('car/motorbike', 'motorrad motorroller'),
    ('media/books', 'buch bücher roman'),
    ('media/games', 'brettspiel gesellschaftsspiel'),
    ('media/music', 'schallplatte vinyl'),
    ('fun/camping', 'zelt schlafsack isomatte'),
    ('fun/music', 'gitarre klavier keyboard trompete geige'),
    ('fun/sport', 'hantel ski tischtennisplatte'),
    ('pets/supplies', 'aquarium katzenbaum hundekorb käfig'),
    ('tickets/', 'eintrittskarte konzertkarte gutschein'),
  ])
    for (final word in words.split(' ')) stem(fold(word)): place,
};

/// Eine Kategorie, die zu [title] passt, aus ähnlichen Anzeigen und bekannten
/// Wörtern. Entsteht nur auf dem Gerät.
({Category category, String? part})? suggestCategory(
  String title,
  Iterable<Ad> ads,
) {
  final words = {
    for (final word in fold(title).split(' '))
      if (word.length > 2 && !_fillers.contains(word)) stem(word),
  };
  if (words.isEmpty) return null;
  final votes = <String, int>{};
  for (final ad in ads) {
    final other = {for (final w in fold(ad.listing.title).split(' ')) stem(w)};
    final shared = words.intersection(other).length;
    if (shared == 0 || ad.listing.category == otherCategory.id) continue;
    final place = '${ad.listing.category}/${ad.listing.part ?? ''}';
    votes[place] = (votes[place] ?? 0) + shared;
  }
  for (final word in words) {
    if (_hints[word] case final place?) votes[place] = (votes[place] ?? 0) + 3;
  }
  // Eine einzelne fremde Anzeige kann falsch eingeordnet sein.
  votes.removeWhere((_, count) => count < 2);
  if (votes.isEmpty) return null;
  final best = votes.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  final [id, part] = best.split('/');
  final category = categoryOf(id);
  return (
    category: category,
    part: category.parts.containsKey(part) ? part : null,
  );
}

/// Was Ähnliches gerade kostet, ohne die billigsten und teuersten. `null` bei
/// weniger als vier Vergleichen.
({int from, int to, int count})? usualPrice(Listing own, Iterable<Ad> ads) {
  final words = _keywords(own);
  final prices = [
    for (final ad in ads)
      if (!ad.card.isOwn &&
          ad.listing.type == own.type &&
          ad.listing.category == own.category &&
          ad.listing.unit == own.unit &&
          (ad.listing.cents ?? 0) > 0 &&
          _keywords(ad.listing).any(words.contains))
        ad.listing.cents!,
  ]..sort();
  if (prices.length < 4) return null;
  return (
    from: prices[prices.length ~/ 4],
    to: prices[prices.length * 3 ~/ 4],
    count: prices.length,
  );
}
