import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const profileKind = 'partner';
const helloKind = 'hello';
const fixKind = 'fix';
const wordKind = 'word';
const starterKind = 'starter';

enum Way {
  text('Schreiben', Icons.chat_bubble_outline),
  call('Telefonieren', Icons.call_outlined),
  video('Video', Icons.videocam_outlined),
  meet('Treffen', Icons.local_cafe_outlined);

  const Way(this.label, this.icon);

  final String label;
  final IconData icon;
}

enum Slot {
  weekMorning('Werktags vormittags', 8, 12),
  weekDay('Werktags nachmittags', 12, 18),
  weekEvening('Werktags abends', 18, 22),
  endMorning('Wochenende vormittags', 8, 12, weekend: true),
  endDay('Wochenende nachmittags', 12, 18, weekend: true),
  endEvening('Wochenende abends', 18, 22, weekend: true);

  const Slot(this.label, this.from, this.to, {this.weekend = false});

  final String label;

  /// Stunden, nach der Uhr der jeweiligen Person.
  final int from;
  final int to;
  final bool weekend;

  static const _week = 7 * 24 * 60;

  /// Beginn und Ende an jedem Tag, in Minuten seit Montag früh.
  Iterable<(int, int)> get _times => [
    for (final day in weekend ? const [5, 6] : const [0, 1, 2, 3, 4])
      ((day * 24 + from) * 60, (day * 24 + to) * 60),
  ];

  /// Ob beide mindestens eine Stunde gemeinsam haben. [shift]: um so viele
  /// Minuten geht die Uhr des anderen vor.
  bool meets(Slot other, int shift) => _times.any(
    (mine) => other._times.any((their) {
      // Montag früh hier kann dort noch Sonntag sein.
      for (final turn in const [-_week, 0, _week]) {
        final (from, to) = (their.$1 - shift + turn, their.$2 - shift + turn);
        final start = from > mine.$1 ? from : mine.$1;
        final end = to < mine.$2 ? to : mine.$2;
        if (end - start >= 60) return true;
      }
      return false;
    }),
  );
}

/// Woran jemand gerade arbeitet.
enum Goal {
  talk('Freies Sprechen'),
  work('Beruf'),
  exam('Prüfung'),
  grammar('Grammatik'),
  travel('Reisen'),
  culture('Kultur und Medien'),
  daily('Alltag und Behörden');

  const Goal(this.label);

  final String label;
}

/// Was jemand kann und lernen will. Kein Bild, kein Alter, kein Geschlecht: Das
/// Tandem ist keine Partnersuche.
class Profile {
  const Profile({
    this.speaks = const {},
    this.learns = const {},
    this.goals = const {},
    this.ways = const {Way.text},
    this.slots = const {},
    this.about = '',
    this.place,
    this.offset,
    this.adult = true,
    required this.until,
  });

  static const maxAbout = 800;
  static const days = 60;

  static Profile? of(PluginCard card) {
    final data = card.data;
    final until = data.time('until');
    final (speaks, learns) = (
      _langs(data.child('speaks')),
      _langs(data.child('learns')),
    );
    if (until == null || speaks.isEmpty || learns.isEmpty) return null;
    final latest = card.at.add(const Duration(days: days + 1));
    return Profile(
      speaks: speaks,
      learns: learns,
      goals: data.picks('goals', Goal.values),
      ways: data.picks('ways', Way.values),
      slots: data.picks('slots', Slot.values),
      about: data.text('about', maxAbout),
      place: placeFrom(data['place']),
      offset: data.whole('offset', min: -12 * 60, max: 14 * 60),
      adult: data.flag('adult'),
      until: until.isAfter(latest) ? latest : until,
    );
  }

  static Map<String, Level> _langs(Map<dynamic, dynamic> data) => {
    for (final key in data.keys.whereType<String>().take(12))
      if (languages.containsKey(key)) key: ?data.pick(key, Level.values),
  };

  final Map<String, Level> speaks;
  final Map<String, Level> learns;
  final Set<Goal> goals;
  final Set<Way> ways;
  final Set<Slot> slots;
  final String about;

  /// Nur, wer sich auch treffen mag.
  final PluginPlace? place;

  /// Abstand zur Weltzeit in Minuten. Nur, wer auch Zeiten nennt.
  final int? offset;

  /// Mindestens 18, nach eigener Angabe. Ohne sie geht kein Profil hinaus, und
  /// fremde ohne sie zeigt Simul nicht.
  final bool adult;
  final DateTime until;

  bool isOpen(DateTime now) => now.isBefore(until);

  /// Was zum Veröffentlichen fehlt.
  String? get missing => speaks.isEmpty
      ? 'Nenne eine Sprache, die du gut kannst.'
      : learns.isEmpty
      ? 'Nenne eine Sprache, die du lernst.'
      : learns.keys.where(speaks.containsKey).firstOrNull != null
      ? '${languages[learns.keys.firstWhere(speaks.containsKey)]} steht bei '
            'Können und bei Lernen. Entscheide dich für eins.'
      : ways.isEmpty
      ? 'Wähle, wie ihr üben könnt.'
      : ways.contains(Way.meet) && place == null
      ? 'Zum Treffen braucht es einen Ort.'
      : !adult
      ? 'Bestätige noch, dass du volljährig bist.'
      : null;

  Map<String, dynamic> toData() => {
    'speaks': {for (final e in speaks.entries) e.key: e.value.name},
    'learns': {for (final e in learns.entries) e.key: e.value.name},
    if (goals.isNotEmpty) 'goals': [for (final goal in goals) goal.name],
    'ways': [for (final way in ways) way.name],
    if (slots.isNotEmpty) 'slots': [for (final slot in slots) slot.name],
    if (about.isNotEmpty) 'about': about,
    if (place != null && ways.contains(Way.meet)) 'place': placeToData(place!),
    if (slots.isNotEmpty) 'offset': ?offset,
    if (adult) 'adult': true,
    'until': until.millisecondsSinceEpoch,
  };

  String get asText =>
      'Spricht ${names(speaks.keys)}, lernt ${names(learns.keys)}';

  static String names(Iterable<String> codes) =>
      codes.map((code) => languages[code]!).join(', ');

  Profile copyWith({
    Map<String, Level>? speaks,
    Map<String, Level>? learns,
    Set<Goal>? goals,
    Set<Way>? ways,
    Set<Slot>? slots,
    String? about,
    PluginPlace? Function()? place,
    int? offset,
    bool? adult,
    DateTime? until,
  }) => Profile(
    speaks: speaks ?? this.speaks,
    learns: learns ?? this.learns,
    goals: goals ?? this.goals,
    ways: ways ?? this.ways,
    slots: slots ?? this.slots,
    about: about ?? this.about,
    place: place == null ? this.place : place(),
    offset: offset ?? this.offset,
    adult: adult ?? this.adult,
    until: until ?? this.until,
  );
}

/// Wie zwei zusammenpassen, in nachprüfbaren Gründen.
class Match {
  const Match({
    required this.iLearn,
    required this.theyLearn,
    required this.ways,
    required this.slots,
    required this.goals,
    this.shift,
  });

  /// Was die andere Person mir beibringen kann.
  final List<String> iLearn;

  /// Was ich ihr beibringen kann.
  final List<String> theyLearn;
  final Set<Way> ways;

  /// Nach meiner Uhr.
  final Set<Slot> slots;
  final Set<Goal> goals;

  /// Um so viele Minuten geht die Uhr des anderen vor. `null`: unbekannt.
  final int? shift;

  /// Beide lernen vom anderen. Nur das ist ein Tandem.
  bool get isMutual => iLearn.isNotEmpty && theyLearn.isNotEmpty;

  /// Nur zum Sortieren, wird nie gezeigt.
  int get _weight =>
      (isMutual ? 100 : 0) + slots.length * 4 + goals.length * 3 + ways.length;

  static int compare(Match a, Match b) => b._weight.compareTo(a._weight);

  /// `null`: Keiner kann dem anderen helfen, oder es gibt keinen gemeinsamen
  /// Weg.
  static Match? of(Profile me, Profile other, {int km = 30}) {
    List<String> taught(Profile teacher, Profile learner) => [
      for (final MapEntry(key: code, value: level) in learner.learns.entries)
        if (teacher.speaks[code]?.canTeach(level) ?? false) code,
    ];
    final (iLearn, theyLearn) = (taught(other, me), taught(me, other));
    if (iLearn.isEmpty && theyLearn.isEmpty) return null;
    final ways = me.ways.intersection(other.ways);
    final (from, to) = (me.place, other.place);
    if (from == null || to == null || from.distanceTo(to) > km) {
      ways.remove(Way.meet);
    }
    if (ways.isEmpty) return null;
    final shift = switch ((me.offset, other.offset)) {
      (final mine?, final their?) => their - mine,
      _ => null,
    };
    return Match(
      iLearn: iLearn,
      theyLearn: theyLearn,
      ways: ways,
      slots: {
        if (shift != null)
          for (final slot in me.slots)
            if (other.slots.any((their) => slot.meets(their, shift))) slot,
      },
      goals: me.goals.intersection(other.goals),
      shift: shift,
    );
  }
}

/// Womit sich die Liste eingrenzen lässt.
class Narrowing {
  const Narrowing({
    this.languages = const {},
    this.ways = const {},
    this.sharedTime = false,
  });

  final Set<String> languages;
  final Set<Way> ways;
  final bool sharedTime;

  bool get isEmpty => languages.isEmpty && ways.isEmpty && !sharedTime;

  /// Innerhalb einer Gruppe genügt eins, zwischen den Gruppen zählt alles.
  bool fits(Match match) =>
      (languages.isEmpty ||
          match.iLearn.any(languages.contains) ||
          match.theyLearn.any(languages.contains)) &&
      (ways.isEmpty || match.ways.any(ways.contains)) &&
      (!sharedTime || match.slots.isNotEmpty);

  Narrowing withLanguage(String code) => Narrowing(
    languages: _toggled(languages, code),
    ways: ways,
    sharedTime: sharedTime,
  );

  Narrowing withWay(Way way) => Narrowing(
    languages: languages,
    ways: _toggled(ways, way),
    sharedTime: sharedTime,
  );

  Narrowing withTime() =>
      Narrowing(languages: languages, ways: ways, sharedTime: !sharedTime);

  static Set<T> _toggled<T>(Set<T> all, T value) =>
      all.contains(value) ? ({...all}..remove(value)) : {...all, value};
}

/// „dort 6 Std. später“. `null` bei gleicher Uhrzeit.
String? showShift(int minutes) {
  if (minutes == 0) return null;
  final hours = (minutes.abs() / 60)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceFirst('.', ',');
  return 'dort $hours Std. ${minutes > 0 ? 'später' : 'früher'}';
}
