import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const homeKind = 'home';
const introKind = 'intro';

enum HomeType {
  flat('Wohnung frei', 'Eine ganze Wohnung zur Miete', Icons.home_outlined),
  room(
    'Zimmer frei',
    'Ein Zimmer in einer Wohngemeinschaft',
    Icons.bed_outlined,
  ),
  sublet('Zwischenmiete', 'Auf Zeit, mit Anfang und Ende', Icons.date_range),
  swap('Wohnungstausch', 'Deine Wohnung gegen eine andere', Icons.swap_horiz),
  seekFlat('Wohnung gesucht', 'Du suchst eine Wohnung', Icons.search),
  seek('Zimmer gesucht', 'Du suchst ein Zimmer', Icons.person_search_outlined);

  const HomeType(this.label, this.hint, this.icon);

  final String label;
  final String hint;
  final IconData icon;

  /// Wohnt man dort mit anderen zusammen?
  bool get shared => this == room || this == seek;

  /// Gibt es eine Wohnung oder ein Zimmer zu zeigen?
  bool get hasHome => !isSeek;

  /// Ist es ein Gesuch, ohne eigene Wohnung?
  bool get isSeek => this == seek || this == seekFlat;

  /// Wird etwas gesucht?
  bool get hasWish => isSeek || this == swap;
}

/// Wer eine Wohnung anbietet, nach eigener Angabe.
enum Giver {
  tenant('Ich ziehe aus', 'Der bisherige Mieter'),
  owner('Ich vermiete', 'Der Vermieter'),
  agent('Im Auftrag', 'Jemand im Auftrag des Vermieters');

  const Giver(this.label, this.shown);

  final String label;

  /// Wie es für andere heißt.
  final String shown;
}

enum Heating {
  gas('Erdgas'),
  district('Fernwärme'),
  pump('Wärmepumpe'),
  oil('Heizöl'),
  wood('Holz oder Pellets'),
  electric('Strom'),
  other('Andere');

  const Heating(this.label);

  final String label;
}

enum EnergyProof {
  demand('Bedarfsausweis'),
  usage('Verbrauchsausweis');

  const EnergyProof(this.label);

  final String label;
}

const energyClasses = ['A+', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];

/// Was im Energieausweis steht.
class Energy {
  const Energy({this.proof, this.value, this.grade, this.heating, this.built});

  factory Energy.fromData(Map<dynamic, dynamic> data) {
    final grade = data.text('grade', 2);
    return Energy(
      proof: data.pick('proof', EnergyProof.values),
      value: data.whole('value', min: 1, max: 999),
      grade: energyClasses.contains(grade) ? grade : null,
      heating: data.pick('heating', Heating.values),
      built: data.whole('built', min: 1200, max: 2100),
    );
  }

  final EnergyProof? proof;

  /// Kilowattstunden je Quadratmeter und Jahr.
  final int? value;
  final String? grade;
  final Heating? heating;
  final int? built;

  bool get isEmpty => toData().isEmpty;

  Map<String, dynamic> toData() => {
    'proof': ?proof?.name,
    'value': ?value,
    'grade': ?grade,
    'heating': ?heating?.name,
    'built': ?built,
  };

  List<(String, String?)> get rows => [
    ('Baujahr', built?.toString()),
    ('Heizung', heating?.label),
    ('Energieausweis', proof?.label),
    ('Energiekennwert', value == null ? null : '$value kWh/(m²·a)'),
    ('Effizienzklasse', grade),
  ];
}

enum Feature {
  furnished('Möbliert'),
  balcony('Balkon oder Garten'),
  lift('Aufzug'),
  stepless('Stufenlos'),
  washer('Waschmaschine'),
  cellar('Keller'),
  bikes('Fahrradraum'),
  pets('Tiere erlaubt'),
  internet('Internet dabei');

  const Feature(this.label);

  final String label;
}

/// Wie man gern wohnt. Jede Frage hat Antworten von einem Ende zum anderen,
/// damit sich Nachbarantworten noch vertragen.
enum Habit {
  tidy('Ordnung', ['Entspannt', 'Normal', 'Sehr ordentlich']),
  quiet('Lautstärke', ['Lebhaft', 'Mal so, mal so', 'Ruhig']),
  guests('Besuch', ['Oft und gern', 'Ab und zu', 'Selten']),
  together('Miteinander', ['Wie Freunde', 'Freundlich', 'Jeder für sich']),
  cooking('Kochen', ['Gemeinsam', 'Gelegentlich', 'Getrennt']),
  rhythm('Tagesablauf', ['Früh wach', 'Unterschiedlich', 'Spät wach']),
  smoking('Rauchen', ['In der Wohnung', 'Nur draußen', 'Gar nicht']),
  chores('Putzen', ['Wer gerade mag', 'Mit Plan', 'Putzhilfe teilen']);

  const Habit(this.label, this.answers);

  final String label;
  final List<String> answers;
}

/// Wo zwei Haushalte gleich ticken und worüber sie reden sollten.
class HabitFit {
  const HabitFit(this.agreed, this.talk);

  final List<Habit> agreed;

  /// Antworten von entgegengesetzten Enden.
  final List<Habit> talk;

  static HabitFit of(Map<Habit, int> mine, Map<Habit, int> theirs) {
    final (agreed, talk) = (<Habit>[], <Habit>[]);
    for (final habit in Habit.values) {
      final (a, b) = (mine[habit], theirs[habit]);
      if (a == null || b == null) continue;
      if (a == b) agreed.add(habit);
      if ((a - b).abs() > 1) talk.add(habit);
    }
    return HabitFit(agreed, talk);
  }
}

/// Was jemand sucht. Was fehlt, ist egal.
class Wish {
  const Wish({
    this.place,
    this.km = 15,
    this.maxRent,
    this.rooms,
    this.size,
    this.needs = const {},
  });

  factory Wish.fromData(Map<dynamic, dynamic> data) => Wish(
    place: placeFrom(data['place']),
    km: data.whole('km', min: 1, max: 500) ?? 15,
    maxRent: data.whole('maxRent', max: 10000000),
    rooms: data.whole('rooms', min: 1, max: 40),
    size: data.whole('size', min: 1, max: 2000),
    needs: data.picks('needs', Feature.values),
  );

  final PluginPlace? place;
  final int km;

  /// Warmmiete in Cent.
  final int? maxRent;

  /// Halbe Zimmer, damit 2,5 eine ganze Zahl ist.
  final int? rooms;
  final int? size;

  /// Was die Wohnung haben muss.
  final Set<Feature> needs;

  Map<String, dynamic> toData() => {
    if (place != null) 'place': placeToData(place!),
    'km': km,
    'maxRent': ?maxRent,
    'rooms': ?rooms,
    'size': ?size,
    if (needs.isNotEmpty) 'needs': [for (final need in needs) need.name],
  };

  /// Ob [home] alles erfüllt. Was dort nicht angegeben ist, zählt als nein,
  /// sonst entstünden Tauschketten auf Verdacht.
  bool accepts(Home home) {
    final (from, to) = (place, home.place);
    if (from != null && (to == null || from.distanceTo(to) > km)) return false;
    bool most(int? limit, int? value) =>
        limit == null || value != null && value <= limit;
    bool least(int? limit, int? value) =>
        limit == null || value != null && value >= limit;
    return most(maxRent, home.warm) &&
        least(rooms, home.rooms) &&
        least(size, home.size) &&
        home.features.containsAll(needs);
  }

  List<String> get facts => [
    if (place != null) '${place!.name} und $km km',
    if (maxRent != null) 'bis ${showMoney(maxRent!)} warm',
    if (rooms != null) 'ab ${showRooms(rooms!)}',
    if (size != null) 'ab $size m²',
    for (final need in needs) need.label,
  ];
}

class Home {
  const Home({
    required this.type,
    required this.title,
    this.text = '',
    this.place,
    this.cold,
    this.extra,
    this.deposit,
    this.size,
    this.rooms,
    this.people,
    this.from,
    this.to,
    this.features = const {},
    this.habits = const {},
    this.wish = const Wish(),
    this.landlordKnows = false,
    this.heatingExtra = false,
    this.takeover,
    this.floor,
    this.wbs = false,
    this.giver,
    this.energy = const Energy(),
    required this.until,
    this.reserved = false,
  });

  static const maxTitle = 100;
  static const maxText = 4000;

  /// So lange steht ein Eintrag ohne Verlängern.
  static const days = 30;

  static Home? of(PluginCard card) {
    final data = card.data;
    final type = data.pick('type', HomeType.values);
    final title = data.text('title', maxTitle);
    final until = data.time('until');
    if (type == null || title.isEmpty || until == null) return null;
    final latest = card.at.add(const Duration(days: days + 5));
    final habits = data.child('habits');
    return Home(
      type: type,
      title: title,
      text: data.text('text', maxText),
      place: placeFrom(data['place']),
      cold: data.whole('cold', max: 10000000),
      extra: data.whole('extra', max: 10000000),
      deposit: data.whole('deposit', max: 100000000),
      size: data.whole('size', min: 1, max: 2000),
      rooms: data.whole('rooms', min: 1, max: 40),
      people: data.whole('people', min: 1, max: 30),
      from: data.time('from'),
      to: data.time('to'),
      features: data.picks('features', Feature.values),
      habits: {
        for (final habit in Habit.values)
          habit: ?habits.whole(habit.name, max: habit.answers.length - 1),
      },
      wish: Wish.fromData(data.child('wish')),
      landlordKnows: data.flag('landlord'),
      heatingExtra: data.flag('heatingExtra'),
      takeover: data.whole('takeover', max: 100000000),
      floor: data.whole('floor', min: -2, max: 200),
      wbs: data.flag('wbs'),
      giver: data.pick('giver', Giver.values),
      energy: Energy.fromData(data.child('energy')),
      until: until.isAfter(latest) ? latest : until,
      reserved: data.flag('reserved'),
    );
  }

  final HomeType type;
  final String title;
  final String text;
  final PluginPlace? place;

  /// Beträge in Cent.
  final int? cold;
  final int? extra;
  final int? deposit;
  final int? size;

  /// Halbe Zimmer der ganzen Wohnung.
  final int? rooms;

  /// So viele wohnen dort, ohne die neue Person. Bei einem Wohnungsgesuch: so
  /// viele ziehen ein.
  final int? people;
  final DateTime? from;
  final DateTime? to;
  final Set<Feature> features;
  final Map<Habit, int> habits;
  final Wish wish;

  /// Beim Tausch: Der Vermieter weiß Bescheid.
  final bool landlordKnows;

  /// Die Heizung ist in [extra] nicht enthalten.
  final bool heatingExtra;

  /// Ablöse für Küche oder Möbel in Cent.
  final int? takeover;

  /// 0 ist das Erdgeschoss.
  final int? floor;

  /// Bei einer Wohnung: nur mit Wohnberechtigungsschein. Bei einem Gesuch: Es
  /// gibt einen.
  final bool wbs;
  final Giver? giver;
  final Energy energy;
  final DateTime until;
  final bool reserved;

  int? get warm => cold == null ? null : cold! + (extra ?? 0);

  /// Kaltmiete je Quadratmeter in Cent. Bei einem Zimmer sagt das nichts, weil
  /// Küche und Bad fehlen.
  int? get perMeter => cold == null || size == null || type == HomeType.room
      ? null
      : (cold! / size!).round();

  bool isOpen(DateTime now) => now.isBefore(until);

  Map<String, dynamic> toData() => {
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    if (place != null) 'place': placeToData(place!),
    'cold': ?cold,
    'extra': ?extra,
    'deposit': ?deposit,
    'size': ?size,
    'rooms': ?rooms,
    'people': ?people,
    if (from != null) 'from': from!.millisecondsSinceEpoch,
    if (to != null) 'to': to!.millisecondsSinceEpoch,
    if (features.isNotEmpty) 'features': [for (final f in features) f.name],
    if (habits.isNotEmpty)
      'habits': {
        for (final MapEntry(:key, :value) in habits.entries) key.name: value,
      },
    if (type.hasWish) 'wish': wish.toData(),
    if (landlordKnows) 'landlord': true,
    if (heatingExtra) 'heatingExtra': true,
    'takeover': ?takeover,
    'floor': ?floor,
    if (wbs) 'wbs': true,
    'giver': ?giver?.name,
    if (!energy.isEmpty) 'energy': energy.toData(),
    'until': until.millisecondsSinceEpoch,
    if (reserved) 'reserved': true,
  };

  String get asText => '${type.label}: $title';

  Home copyWith({DateTime? until, bool? reserved}) => Home(
    type: type,
    title: title,
    text: text,
    place: place,
    cold: cold,
    extra: extra,
    deposit: deposit,
    size: size,
    rooms: rooms,
    people: people,
    from: from,
    to: to,
    features: features,
    habits: habits,
    wish: wish,
    landlordKnows: landlordKnows,
    heatingExtra: heatingExtra,
    takeover: takeover,
    floor: floor,
    wbs: wbs,
    giver: giver,
    energy: energy,
    until: until ?? this.until,
    reserved: reserved ?? this.reserved,
  );

  /// Ob [warm] wirklich alles enthält.
  bool get isWarm => extra != null && !heatingExtra;

  /// Die Miete mit dem, was sie enthält.
  String? get showRent => switch (warm) {
    null => null,
    final warm when isWarm => '${showMoney(warm)} warm',
    final warm when extra != null => '${showMoney(warm)} ohne Heizung',
    final warm => '${showMoney(warm)} kalt',
  };

  /// Die wichtigsten Angaben in einer Zeile.
  List<String> get facts => [
    if (type.isSeek) ...wish.facts,
    if (type.hasHome) ...[
      ?showRent,
      if (size != null) '$size m²',
      if (rooms != null) showRooms(rooms!),
    ],
    if (from != null)
      to == null
          ? 'ab ${showDay(from!)}'
          : '${showDay(from!)} bis ${showDay(to!)}',
  ];
}

String showRooms(int halves) {
  final text = halves.isEven ? '${halves ~/ 2}' : '${halves ~/ 2},5';
  return '$text Zimmer';
}

/// „1.250 €“, Cent nur, wenn es welche gibt.
String showMoney(int cents) {
  final whole = '${cents ~/ 100}'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => '.',
  );
  final rest = cents % 100;
  return rest == 0 ? '$whole €' : '$whole,${'$rest'.padLeft(2, '0')} €';
}

/// Liest „1.250“, „480,50“ oder „480 €“. `null`: keine Zahl.
int? readMoney(String text) {
  final clean = text
      .replaceAll(RegExp(r'[\s€]'), '')
      .replaceAll(RegExp(r'\.(?=\d{3}(\D|$))'), '');
  final match = RegExp(r'^(\d{1,6})(?:[.,](\d{1,2}))?$').firstMatch(clean);
  if (match == null) return null;
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '0').padRight(2, '0'));
}

/// Liest „2“ oder „2,5“ als halbe Zimmer.
int? readRooms(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  if (value == null || value < .5 || value > 20) return null;
  return (value * 2).round();
}

String showFloor(int floor) => switch (floor) {
  < 0 => 'Untergeschoss',
  0 => 'Erdgeschoss',
  _ => '$floor. Stock',
};
