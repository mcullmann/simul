import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show visibleText;
import 'categories.dart';
import 'days.dart';
import 'money.dart';

/// Was jemand mit einer Anzeige will.
enum ListingType {
  sell('Verkaufen', 'Zu verkaufen'),
  give('Verschenken', 'Zu verschenken'),
  swap('Tauschen', 'Zum Tausch'),
  lend('Verleihen', 'Zu leihen'),
  want('Suchen', 'Gesucht'),
  help('Hilfe anbieten', 'Hilfe und Dienste');

  const ListingType(this.verb, this.label);

  final String verb;
  final String label;

  /// Gesucht statt angeboten.
  bool get isWanted => this == want;
}

enum PriceKind {
  fixed('Festpreis'),
  negotiable('Verhandelbar'),
  onRequest('Auf Anfrage');

  const PriceKind(this.label);

  final String label;
}

enum PriceUnit {
  once('einmalig', ''),
  hour('je Stunde', ' / Std.'),
  day('je Tag', ' / Tag'),
  month('je Monat', ' / Monat');

  const PriceUnit(this.label, this.suffix);

  final String label;
  final String suffix;
}

enum Condition {
  sealed('Neu und unbenutzt'),
  likeNew('Wie neu'),
  good('Gut'),
  used('Mit Gebrauchsspuren'),
  broken('Defekt, für Bastler');

  const Condition(this.label);

  final String label;
}

enum ListingState {
  open('Frei'),
  reserved('Reserviert'),
  paused('Pausiert'),
  done('Vergeben');

  const ListingState(this.label);

  final String label;
}

const maxTitle = 80;
const maxText = 4000;
const maxPictures = 12;
const maxBookings = 60;
const maxImprint = 600;

/// So lange steht eine Anzeige, danach verschwindet sie für andere.
const listingDays = 60;

/// So weit darf die Uhr eines anderen Servers vorgehen.
const clockSkew = Duration(minutes: 5);

/// Name der Karte auf der Tafel.
const listingKind = 'listing';

/// Titel eines Entwurfs, der noch keinen hat.
const untitled = '…';

/// Der Inhalt einer Anzeige.
class Listing {
  const Listing({
    required this.key,
    required this.type,
    required this.title,
    required this.until,
    this.text = '',
    this.category = 'other',
    this.part,
    this.cents,
    this.priceKind = PriceKind.fixed,
    this.unit = PriceUnit.once,
    this.oldCents,
    this.deposit,
    this.swapFor = '',
    this.condition,
    this.pickup = true,
    this.shipping = false,
    this.shippingCents,
    this.place,
    this.attributes = const {},
    this.state = ListingState.open,
    this.booked = const [],
    this.isTrader = false,
    this.imprint = '',
  });

  /// Eigene Kennung. Bleibt auch beim erneuten Einstellen gleich, damit
  /// Gespräche ihre Anzeige wiederfinden. Gilt nur zusammen mit dem Absender.
  final String key;
  final ListingType type;
  final String title;
  final String text;
  final String category;
  final String? part;

  /// Preis, bei Gesuchen das Höchstgebot.
  final int? cents;
  final PriceKind priceKind;
  final PriceUnit unit;

  /// Preis vor der letzten Senkung.
  final int? oldCents;

  /// Kaution beim Verleihen.
  final int? deposit;
  final String swapFor;
  final Condition? condition;
  final bool pickup;
  final bool shipping;
  final int? shippingCents;
  final PluginPlace? place;

  /// Angaben der Kategorie: Text oder Zahl.
  final Map<String, Object> attributes;
  final ListingState state;

  /// Vergebene Leihtage.
  final List<DaySpan> booked;

  /// Gewerblich. Wer handelt, muss das in Deutschland angeben.
  final bool isTrader;

  /// Name, Anschrift und Kontakt eines gewerblichen Anbieters.
  final String imprint;

  /// Letzter Tag, an dem die Anzeige zu sehen ist.
  final DateTime until;

  /// Liest die Angaben von Fremden. `null`: ohne Titel, Kennung oder Art ist es
  /// keine Anzeige. Alles andere fällt einzeln weg.
  static Listing? parse(Map<String, dynamic> data) {
    final type = _byName(ListingType.values, data['type']);
    final key = data['key'];
    final title = _line(data['title'], maxTitle);
    final until = parseDay(data['until']);
    if (data['v'] != 1 ||
        type == null ||
        key is! String ||
        !RegExp(r'^[a-z0-9]{8,40}$').hasMatch(key) ||
        title.isEmpty ||
        until == null) {
      return null;
    }
    final category = categoryOf(_line(data['category'], 40));
    final part = data['part'];
    final cents = _cents(data['cents']);
    final oldCents = _cents(data['oldCents']);
    final booked = data['booked'];
    return Listing(
      key: key,
      type: type,
      title: title,
      text: _text(data['text']),
      category: category.id,
      part: part is String && category.parts.containsKey(part) ? part : null,
      cents: cents,
      priceKind:
          _byName(PriceKind.values, data['priceKind']) ?? PriceKind.fixed,
      unit: _byName(PriceUnit.values, data['unit']) ?? PriceUnit.once,
      oldCents: oldCents != null && cents != null && oldCents > cents
          ? oldCents
          : null,
      deposit: _cents(data['deposit']),
      swapFor: _line(data['swapFor'], 200),
      condition: _byName(Condition.values, data['condition']),
      pickup: data['pickup'] != false,
      shipping: data['shipping'] == true,
      shippingCents: _cents(data['shippingCents']),
      place: placeFrom(data['place']),
      attributes: _attributes(category, data['attributes']),
      state: _byName(ListingState.values, data['state']) ?? ListingState.open,
      booked: [
        if (booked is List)
          for (final span in booked.take(maxBookings)) ?DaySpan.parse(span),
      ],
      isTrader: data['trader'] == true,
      imprint: data['trader'] == true ? _text(data['imprint'], maxImprint) : '',
      until: until,
    );
  }

  Map<String, dynamic> toData() => {
    'v': 1,
    'key': key,
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'category': category,
    'part': ?part,
    'cents': ?cents,
    'priceKind': priceKind.name,
    if (unit != PriceUnit.once) 'unit': unit.name,
    'oldCents': ?oldCents,
    'deposit': ?deposit,
    if (swapFor.isNotEmpty) 'swapFor': swapFor,
    'condition': ?condition?.name,
    'pickup': pickup,
    'shipping': shipping,
    'shippingCents': ?shippingCents,
    if (place case final place?) 'place': placeToData(place),
    if (attributes.isNotEmpty) 'attributes': attributes,
    'state': state.name,
    if (booked.isNotEmpty) 'booked': [for (final span in booked) span.toJson()],
    if (isTrader) 'trader': true,
    if (isTrader && imprint.isNotEmpty) 'imprint': imprint,
    'until': dayKey(until),
  };

  /// Die Karte für die Tafel. Der Text ist für Clients ohne dieses Plugin.
  CardDraft toDraft(List<CardImage> images) => CardDraft(
    kind: listingKind,
    data: toData(),
    images: images,
    text: [
      '${type.label}: $title',
      if (state != ListingState.open) state.label,
      priceLabel,
      if (place case final place?) '${place.postcode} ${place.name}',
      if (text.isNotEmpty) '\n$text',
      if (isTrader && imprint.isNotEmpty) '\nAnbieter:\n$imprint',
    ].join('\n'),
  );

  /// Der Preis in Kurzform, nie leer.
  String get priceLabel {
    final amount = cents;
    return switch (type) {
      ListingType.give => 'Geschenkt',
      ListingType.swap when amount == null => 'Tausch',
      ListingType.want when amount == null => 'Gesucht',
      ListingType.want => 'bis ${euros(amount!)}',
      ListingType.lend || ListingType.help when amount == null =>
        priceKind == PriceKind.onRequest ? 'Auf Anfrage' : 'Kostenlos',
      _ when amount == null || priceKind == PriceKind.onRequest =>
        'Auf Anfrage',
      _ =>
        '${euros(amount)}${unit.suffix}'
            '${priceKind == PriceKind.negotiable ? ' VB' : ''}',
    };
  }

  bool isFree(DaySpan span) => !booked.any(span.overlaps);

  Listing copyWith({
    ListingState? state,
    List<DaySpan>? booked,
    DateTime? until,
    int? oldCents,
  }) => Listing(
    key: key,
    type: type,
    title: title,
    text: text,
    category: category,
    part: part,
    cents: cents,
    priceKind: priceKind,
    unit: unit,
    oldCents: oldCents ?? this.oldCents,
    deposit: deposit,
    swapFor: swapFor,
    condition: condition,
    pickup: pickup,
    shipping: shipping,
    shippingCents: shippingCents,
    place: place,
    attributes: attributes,
    state: state ?? this.state,
    booked: booked ?? this.booked,
    isTrader: isTrader,
    imprint: imprint,
    until: until ?? this.until,
  );
}

/// Eine Anzeige mit dem, was die Karte darum weiß.
class Ad {
  const Ad(this.card, this.listing);

  static Ad? of(PluginCard card) {
    if (card.kind != listingKind) return null;
    final listing = Listing.parse(card.data);
    return listing == null ? null : Ad(card, listing);
  }

  final PluginCard card;
  final Listing listing;

  /// Eindeutig über alle Tafeln, auch nach erneutem Einstellen. Der Absender
  /// gehört dazu, sonst könnte jemand eine fremde Anzeige unterschieben.
  String get id => adId(card.sender.id, listing.key);

  /// Seit wann es sie gibt. Auf verschlüsselten Märkten sendet Simul Anzeigen
  /// für neue Mitglieder noch einmal, das zählt nicht als neu. Der Absender
  /// nennt den Beginn selbst; nach der Karte liegt er nie.
  DateTime get at => switch (card.data['since']) {
    final int ms when ms >= 0 && ms < card.at.millisecondsSinceEpoch =>
      DateTime.fromMillisecondsSinceEpoch(ms),
    _ => card.at,
  };

  /// Letzter Tag, an dem sie zu sehen ist. Länger als [listingDays] steht keine,
  /// egal was sie selbst angibt.
  DateTime get until {
    final last = dayOf(at).add(const Duration(days: listingDays));
    return listing.until.isAfter(last) ? last : listing.until;
  }

  bool isExpired(DateTime now) => dayOf(now).isAfter(until);

  /// Für andere zu sehen. Die Zeit stammt vom Server des Absenders: Mit einer
  /// aus der Zukunft stünde eine Anzeige sonst dauerhaft oben.
  bool isVisible(DateTime now) =>
      !isExpired(now) &&
      !card.at.isAfter(now.add(clockSkew)) &&
      (listing.state == ListingState.open ||
          listing.state == ListingState.reserved);
}

String adId(String sender, String key) => '$sender $key';

T? _byName<T extends Enum>(List<T> values, Object? name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

String _line(Object? value, int max) {
  if (value is! String) return '';
  final line = visibleText(value).replaceAll(RegExp(r'\s+'), ' ').trim();
  return String.fromCharCodes(line.runes.take(max));
}

String _text(Object? value, [int max = maxText]) => value is! String
    ? ''
    : String.fromCharCodes(visibleText(value).trim().runes.take(max));

int? _cents(Object? value) =>
    value is int && value >= 0 && value <= maxCents ? value : null;

Map<String, Object> _attributes(Category category, Object? value) {
  if (value is! Map) return const {};
  final kept = <String, Object>{};
  for (final attribute in category.attributes) {
    final given = value[attribute.id];
    if (attribute.isNumber) {
      if (given is num && given.isFinite && given >= 0 && given < 1e9) {
        kept[attribute.id] = given;
      }
      continue;
    }
    final text = _line(given, 80);
    if (text.isEmpty) continue;
    if (attribute.isChoice && !attribute.options.contains(text)) continue;
    kept[attribute.id] = text;
  }
  return kept;
}

PluginPlace? placeFrom(Object? value) {
  if (value is! Map) return null;
  final name = _line(value['name'], 80);
  final postcode = _line(value['postcode'], 10);
  final country = _line(value['country'], 2);
  final region = _line(value['region'], 60);
  final lat = value['lat'], lon = value['lon'];
  if (name.isEmpty ||
      lat is! num ||
      lon is! num ||
      !(lat.abs() <= 90) ||
      !(lon.abs() <= 180)) {
    return null;
  }
  return PluginPlace(
    postcode: postcode,
    name: name,
    country: country,
    region: region.isEmpty ? null : region,
    lat: lat.toDouble(),
    lon: lon.toDouble(),
  );
}

/// Derselbe Ort ohne Postleitzahl und auf einige Kilometer gerundet, für alle,
/// die nicht verraten möchten, in welchem Viertel sie wohnen.
PluginPlace roughPlace(PluginPlace place) => PluginPlace(
  postcode: '',
  name: place.name,
  region: place.region,
  country: place.country,
  lat: (place.lat * 10).round() / 10,
  lon: (place.lon * 10).round() / 10,
);

/// Nur die Mitte des Postleitzahlgebiets, nie eine Adresse.
Map<String, dynamic> placeToData(PluginPlace place) => {
  'postcode': place.postcode,
  'name': place.name,
  'country': place.country,
  'region': ?place.region,
  'lat': place.lat,
  'lon': place.lon,
};
