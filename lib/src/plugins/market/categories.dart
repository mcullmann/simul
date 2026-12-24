import 'package:material_ui/material_ui.dart';

/// Eine Angabe, die nur in bestimmten Kategorien Sinn ergibt.
class Attribute {
  const Attribute.choice(this.id, this.label, this.options)
    : unit = '',
      isNumber = false;
  const Attribute.number(this.id, this.label, [this.unit = ''])
    : options = const [],
      isNumber = true;
  const Attribute.text(this.id, this.label)
    : options = const [],
      unit = '',
      isNumber = false;

  /// Steht in den Anzeigen und darf sich nicht ändern.
  final String id;
  final String label;
  final List<String> options;
  final String unit;
  final bool isNumber;

  bool get isChoice => options.isNotEmpty;

  /// Wie [value] in einer Anzeige steht.
  String show(Object value) => unit.isEmpty ? '$value' : '$value $unit';
}

/// Eine Kategorie. Unbekannte landen unter [otherCategory].
class Category {
  const Category(
    this.id,
    this.label,
    this.icon,
    this.hue, {
    this.parts = const {},
    this.attributes = const [],
  });

  /// Steht in den Anzeigen und darf sich nicht ändern.
  final String id;
  final String label;
  final IconData icon;

  /// Farbton der Fläche, wenn eine Anzeige kein Bild hat.
  final double hue;

  /// Unterkategorien als Kennung und Name.
  final Map<String, String> parts;
  final List<Attribute> attributes;

  Attribute? attribute(String id) {
    for (final attribute in attributes) {
      if (attribute.id == id) return attribute;
    }
    return null;
  }
}

const _brand = Attribute.text('brand', 'Marke');
const _color = Attribute.text('color', 'Farbe');

const otherCategory = Category(
  'other',
  'Sonstiges',
  Icons.category_outlined,
  220,
);

const categories = <Category>[
  Category(
    'home',
    'Haus und Garten',
    Icons.chair_outlined,
    28,
    parts: {
      'furniture': 'Möbel',
      'kitchen': 'Küche und Geschirr',
      'appliance': 'Haushaltsgeräte',
      'lamp': 'Lampen und Deko',
      'garden': 'Garten und Pflanzen',
      'tools': 'Werkzeug und Baustoffe',
    },
    attributes: [
      Attribute.number('width', 'Breite', 'cm'),
      Attribute.number('height', 'Höhe', 'cm'),
      Attribute.number('depth', 'Tiefe', 'cm'),
      Attribute.text('material', 'Material'),
      _color,
    ],
  ),
  Category(
    'tech',
    'Elektronik',
    Icons.devices_outlined,
    205,
    parts: {
      'phone': 'Handys und Tablets',
      'computer': 'Computer und Zubehör',
      'audio': 'Audio und Hi-Fi',
      'tv': 'Fernseher und Video',
      'camera': 'Foto',
      'console': 'Konsolen und Spiele',
    },
    attributes: [
      _brand,
      Attribute.text('model', 'Modell'),
      Attribute.number('storage', 'Speicher', 'GB'),
      Attribute.choice('box', 'Originalverpackung', ['Ja', 'Nein']),
      Attribute.choice('invoice', 'Rechnung', ['Vorhanden', 'Fehlt']),
    ],
  ),
  Category(
    'clothes',
    'Kleidung',
    Icons.checkroom_outlined,
    330,
    parts: {
      'women': 'Damen',
      'men': 'Herren',
      'unisex': 'Für alle',
      'shoes': 'Schuhe',
      'bags': 'Taschen und Schmuck',
    },
    attributes: [Attribute.text('size', 'Größe'), _brand, _color],
  ),
  Category(
    'kids',
    'Baby und Kind',
    Icons.child_friendly_outlined,
    48,
    parts: {
      'clothes': 'Kinderkleidung',
      'toys': 'Spielzeug',
      'stroller': 'Kinderwagen und Sitze',
      'furniture': 'Kindermöbel',
      'school': 'Schule',
    },
    attributes: [
      Attribute.text('size', 'Größe'),
      Attribute.number('age', 'Ab Alter', 'Jahre'),
      _brand,
    ],
  ),
  Category(
    'bike',
    'Fahrrad',
    Icons.pedal_bike_outlined,
    145,
    parts: {
      'city': 'Stadt und Trekking',
      'ebike': 'E-Bike',
      'mtb': 'Mountainbike',
      'road': 'Rennrad',
      'kids': 'Kinderrad',
      'parts': 'Teile und Zubehör',
    },
    attributes: [
      Attribute.number('frame', 'Rahmenhöhe', 'cm'),
      Attribute.number('wheel', 'Reifengröße', 'Zoll'),
      _brand,
      Attribute.number('gears', 'Gänge'),
    ],
  ),
  Category(
    'car',
    'Auto und Motorrad',
    Icons.directions_car_outlined,
    0,
    parts: {
      'car': 'Autos',
      'motorbike': 'Motorräder und Roller',
      'camper': 'Wohnmobile und Anhänger',
      'parts': 'Teile und Reifen',
    },
    attributes: [
      _brand,
      Attribute.text('model', 'Modell'),
      Attribute.number('year', 'Erstzulassung'),
      Attribute.number('mileage', 'Kilometerstand', 'km'),
      Attribute.number('power', 'Leistung', 'PS'),
      Attribute.choice('fuel', 'Antrieb', [
        'Benzin',
        'Diesel',
        'Elektro',
        'Hybrid',
        'Gas',
      ]),
      Attribute.choice('gearbox', 'Getriebe', ['Schaltung', 'Automatik']),
      Attribute.text('inspection', 'HU bis'),
    ],
  ),
  Category(
    'flat',
    'Wohnen und Mieten',
    Icons.home_work_outlined,
    265,
    parts: {
      'rent': 'Mietwohnung',
      'share': 'WG-Zimmer',
      'sale': 'Kauf',
      'holiday': 'Ferienwohnung',
      'garage': 'Garage und Stellplatz',
      'swap': 'Wohnungstausch',
    },
    attributes: [
      Attribute.number('area', 'Fläche', 'm²'),
      Attribute.number('rooms', 'Zimmer'),
      Attribute.number('extra', 'Nebenkosten', '€'),
      Attribute.text('from', 'Frei ab'),
      Attribute.choice('pets', 'Haustiere', [
        'Erlaubt',
        'Nach Absprache',
        'Nicht erlaubt',
      ]),
      Attribute.choice('barrier', 'Barrierefrei', ['Ja', 'Teilweise', 'Nein']),
    ],
  ),
  Category(
    'fun',
    'Freizeit und Sport',
    Icons.sports_soccer_outlined,
    95,
    parts: {
      'sport': 'Sportgeräte',
      'camping': 'Camping und Wandern',
      'music': 'Musikinstrumente',
      'collect': 'Sammeln',
      'craft': 'Basteln und Handarbeit',
      'party': 'Feiern',
    },
    attributes: [_brand, Attribute.text('size', 'Größe')],
  ),
  Category(
    'media',
    'Bücher, Filme, Spiele',
    Icons.menu_book_outlined,
    15,
    parts: {
      'books': 'Bücher',
      'school': 'Fachbücher',
      'comics': 'Comics',
      'film': 'Filme und Serien',
      'music': 'Schallplatten und CDs',
      'games': 'Brettspiele',
    },
    attributes: [
      Attribute.text('author', 'Autor oder Interpret'),
      Attribute.text('language', 'Sprache'),
    ],
  ),
  Category(
    'pets',
    'Tiere',
    Icons.pets_outlined,
    38,
    parts: {
      'supplies': 'Zubehör',
      'sitting': 'Betreuung',
      'adopt': 'Zuhause gesucht',
      'lost': 'Vermisst und gefunden',
    },
    attributes: [
      Attribute.text('species', 'Tierart'),
      Attribute.text('age', 'Alter'),
      Attribute.choice('chip', 'Gechippt', ['Ja', 'Nein']),
    ],
  ),
  Category(
    'service',
    'Hilfe und Dienste',
    Icons.handyman_outlined,
    185,
    parts: {
      'neighbour': 'Nachbarschaftshilfe',
      'lesson': 'Nachhilfe und Kurse',
      'craft': 'Handwerk',
      'move': 'Umzug und Transport',
      'care': 'Betreuung',
      'computer': 'Computerhilfe',
      'ride': 'Mitfahren',
    },
    attributes: [Attribute.text('when', 'Wann')],
  ),
  Category(
    'jobs',
    'Jobs',
    Icons.work_outline,
    235,
    parts: {
      'full': 'Vollzeit',
      'part': 'Teilzeit',
      'mini': 'Minijob',
      'training': 'Ausbildung und Praktikum',
      'honorary': 'Ehrenamt',
    },
    attributes: [
      Attribute.number('hours', 'Stunden je Woche'),
      Attribute.text('start', 'Beginn'),
      Attribute.choice('remote', 'Von zu Hause', ['Ja', 'Teilweise', 'Nein']),
    ],
  ),
  Category(
    'tickets',
    'Karten und Gutscheine',
    Icons.confirmation_number_outlined,
    300,
    attributes: [
      Attribute.text('date', 'Datum'),
      Attribute.text('venue', 'Ort'),
    ],
  ),
  otherCategory,
];

Category categoryOf(String? id) =>
    categories.firstWhere((c) => c.id == id, orElse: () => otherCategory);
