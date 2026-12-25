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

  bool matches(Ad ad, {PluginPlace? home}) {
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
    return _wordsMatch(ad);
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

  bool _wordsMatch(Ad ad) {
    final wanted = fold(words, keepMinus: true).split(' ');
    if (wanted.every((w) => w.isEmpty)) return true;
    final text = searchText(ad.listing);
    for (final word in wanted) {
      if (word.startsWith('-')) {
        if (word.length > 1 && text.contains(word.substring(1))) return false;
      } else if (!text.contains(word)) {
        return false;
      }
    }
    return true;
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Vergleichbare Form: klein, ohne Satzzeichen, `ä` wie `ae`.
String fold(String text, {bool keepMinus = false}) => text
    .toLowerCase()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp('[éèê]'), 'e')
    // Ein Minus zählt nur vor einem Wort.
    .replaceAll(
      keepMinus
          ? RegExp(r'(?<=\S)-|[^\p{L}\p{N}\s-]', unicode: true)
          : RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
      ' ',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _texts = Expando<String>();

/// Alles, worin gesucht wird. Einmal je Anzeige, denn gesucht wird bei jedem
/// Buchstaben.
String searchText(Listing listing) => _texts[listing] ??= _searchText(listing);

String _searchText(Listing listing) {
  final category = categoryOf(listing.category);
  return fold(
    [
      listing.title,
      listing.text,
      category.label,
      category.parts[listing.part] ?? '',
      listing.swapFor,
      listing.place?.name ?? '',
      listing.place?.postcode ?? '',
      ...listing.attributes.values,
    ].join(' '),
  );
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

List<Ad> search(Iterable<Ad> ads, Query query, {PluginPlace? home}) {
  final found = [
    for (final ad in ads)
      if (query.matches(ad, home: home)) ad,
  ];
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
  'fuer',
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
