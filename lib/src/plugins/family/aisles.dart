import 'dart:math' show max;

/// Wo etwas im Laden steht, in der Reihenfolge eines üblichen Rundgangs.
enum Aisle {
  produce('Obst und Gemüse'),
  bakery('Brot und Gebäck'),
  meat('Fleisch und Fisch'),
  chilled('Kühlregal'),
  frozen('Tiefkühl'),
  pantry('Vorrat'),
  baking('Backen und Gewürze'),
  sweets('Süßes und Knabbern'),
  drinks('Getränke'),
  care('Drogerie'),
  baby('Baby'),
  household('Haushalt'),
  pets('Tiere'),
  other('Sonstiges');

  const Aisle(this.label);

  final String label;

  /// Rät die Abteilung aus dem Namen, ohne Netz. Im Deutschen steht am Ende
  /// eines Worts, worum es geht: „Apfelsaft“ ist Saft.
  static Aisle of(String title) {
    final words = [
      for (final word in title.toLowerCase().split(RegExp(r'[^a-zäöüß0-9]+')))
        if (word.isNotEmpty) word,
    ];
    if (words.any((w) => w == 'tk' || w.startsWith('tiefkühl'))) return frozen;
    (int, Aisle)? best;
    for (final word in words) {
      // Bei gleich langen Treffern zählt das spätere Wort.
      if (_match(word) case final found?
          when best == null || found.$1 >= best.$1) {
        best = found;
      }
    }
    // „Passierte Tomaten“ stehen nicht beim Gemüse.
    if (best?.$2 == produce && words.any(_kept.contains)) return pantry;
    return best?.$2 ?? other;
  }

  static final _kept = {
    for (final word in [
      'passiert',
      'gehackt',
      'geschält',
      'getrocknet',
      'eingelegt',
      'stückig',
      'sauer',
      'saur',
    ]) ...['${word}e', '${word}er', '${word}es', '${word}en'],
  };

  static const _endings = ['', 'n', 'en', 'e', 'er', 's'];

  /// Der längste Stamm samt der längsten Endung.
  static final _reach = _stems.keys.fold(0, (n, s) => max(n, s.length)) + 2;

  /// Der längste bekannte Stamm am Ende von [word]. Kurze Stämme gelten nur als
  /// ganzes Wort, sonst wäre „Brei“ ein Ei; ein Strich davor hebt das auf.
  static (int, Aisle)? _match(String word) {
    // Weiter vorn kann kein Stamm mehr beginnen. Sonst hielte ein sehr langes
    // Wort Simul auf.
    final first = word.length > _reach ? word.length - _reach : 0;
    for (var from = first; from < word.length; from++) {
      final rest = word.substring(from);
      for (final ending in _endings) {
        if (!rest.endsWith(ending)) continue;
        final stem = rest.substring(0, rest.length - ending.length);
        final aisle =
            _stems['-$stem'] ??
            (from == 0 || stem.length >= 4 ? _stems[stem] : null);
        if (aisle != null) return (stem.length, aisle);
      }
    }
    return null;
  }

  /// Bekannte Waren, für Vorschläge beim Tippen.
  static final goods = [
    for (final MapEntry(:key, :value) in _goods.entries)
      for (final name in value.split(' '))
        if (!name.startsWith('-') && name[0] != name[0].toLowerCase())
          (name, key),
  ];

  static final _stems = {
    for (final MapEntry(:key, :value) in _goods.entries)
      for (final name in value.split(' ')) name.toLowerCase(): key,
  };

  /// Groß Geschriebenes taugt als Vorschlag, klein Geschriebenes hilft nur beim
  /// Zuordnen.
  static const _goods = {
    produce:
        'Äpfel apfel Bananen Birnen Trauben Beeren Erdbeeren Himbeeren '
        'Heidelbeeren Zitronen Limetten Orangen Mandarinen Kiwis Ananas Mango '
        'Melone Pfirsiche Nektarinen Pflaumen Kirschen Aprikosen Avocado Obst '
        'Gemüse Tomaten Gurke Paprika Salat Kopfsalat Feldsalat Rucola Möhren '
        'Karotten Kartoffeln Zwiebeln Knoblauch Lauch Porree Brokkoli '
        'Blumenkohl kohl kohlrabi Spinat Zucchini Auberginen Kürbis Sellerie '
        'Radieschen Champignons pilz Spargel Fenchel Ingwer Kräuter Petersilie '
        'Schnittlauch Basilikum Minze Dill Koriander Sprossen Süßkartoffeln '
        'Chicorée Mangold Rosenkohl Wirsing Bete',
    bakery:
        'Brot Brötchen Toast Baguette Croissants Brezeln Kuchen Knäckebrot '
        'Zwieback Semmeln Wraps Fladenbrot gebäck torte',
    meat:
        'Hackfleisch hack Hähnchen Hühnchen huhn Rindfleisch rind schwein '
        'Schweinefleisch fleisch Schnitzel Steak Bratwurst wurst Würstchen '
        'Wiener Salami Schinken Speck Aufschnitt Lachs Fisch Forelle Garnelen '
        'Thunfisch Pute lamm Gulasch braten Leberwurst Hähnchenbrust brust '
        'filet',
    chilled:
        'Milch Hafermilch Sojamilch Butter Margarine Käse Frischkäse Quark '
        'Joghurt Sahne Schmand creme crème Mozzarella Feta Parmesan Eier ei '
        'Tofu Hefe Pudding Kefir Skyr Buttermilch gouda emmentaler Halloumi '
        'Hummus Blätterteig Pizzateig teig joghurtdrink',
    frozen:
        'Pizza Pommes Eis -eis eiswürfel '
        'Fischstäbchen',
    pantry:
        'Nudeln Spaghetti Reis Milchreis Linsen Bohnen Kichererbsen Erbsen '
        'Mais Tomatenmark dosentomaten Müsli Haferflocken flocken Cornflakes '
        'Marmelade Honig Nutella aufstrich Erdnussbutter Ketchup Senf '
        'Mayonnaise Essig -öl Olivenöl Brühe Suppe soße sauce Sojasoße Pesto '
        'Couscous Bulgur Quinoa Lasagneplatten Gnocchi Oliven Sauerkraut '
        'konserve Passata Kokosmilch Apfelmus mus Gewürzgurken essiggurken '
        'Cornichons',
    baking:
        'Mehl Zucker Vanillezucker Puderzucker Backpulver Salz Pfeffer '
        'Gewürze Zimt Curry Oregano Paprikapulver pulver Speisestärke stärke '
        'Kakao Mandeln Rosinen Natron Gelatine Sirup Kuvertüre Haselnüsse '
        'nuss nüsse Walnüsse Leinsamen Sonnenblumenkerne kern',
    sweets:
        'Schokolade Kekse Chips Gummibärchen Bonbons Lakritz Kaugummi '
        'Salzstangen Popcorn Erdnüsse Cracker Riegel praline Lebkuchen '
        'Reiswaffeln waffel',
    drinks:
        'Wasser Mineralwasser Sprudel Saft Apfelsaft Orangensaft Schorle Cola '
        'Limonade limo Bier Wein Sekt Kaffee espresso -tee kaffeebohnen '
        'getränk Eistee drink',
    care:
        'Zahnpasta Zahnbürste bürste Shampoo Duschgel Seife Deo Creme '
        'Sonnencreme Handcreme Taschentücher Toilettenpapier Klopapier '
        'Wattestäbchen watte Rasierer Tampons Binden Pflaster Spülung Lotion '
        'Haargummis Kondome Make-up Lippenpflege Ohrstäbchen Hustensaft '
        'hustenbonbon tablette salbe Haarspray nasenspray deospray',
    baby: 'Windeln Feuchttücher Babybrei brei Babynahrung Schnuller',
    household:
        'Spülmittel Waschmittel Weichspüler Geschirrspültabs tabs '
        'Müllbeutel Gefrierbeutel Küchenrolle Alufolie Frischhaltefolie folie '
        'Backpapier Schwämme schwamm Putzmittel reiniger Glasreiniger '
        'Batterien Glühbirnen Kerzen Servietten Streichhölzer Kaffeefilter '
        'spray Staubsaugerbeutel tücher papier Klebeband Entkalker Klarspüler',
    pets:
        'Katzenfutter Hundefutter futter Katzenstreu streu Leckerlis '
        'hundekotbeutel',
  };
}
