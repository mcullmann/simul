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
  weekMorning('Werktags vormittags'),
  weekDay('Werktags nachmittags'),
  weekEvening('Werktags abends'),
  endMorning('Wochenende vormittags'),
  endDay('Wochenende nachmittags'),
  endEvening('Wochenende abends');

  const Slot(this.label);

  final String label;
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
  final DateTime until;

  bool isOpen(DateTime now) => now.isBefore(until);

  /// Was zum Veröffentlichen fehlt.
  String? get missing => speaks.isEmpty
      ? 'Nenne eine Sprache, die du gut kannst.'
      : learns.isEmpty
      ? 'Nenne eine Sprache, die du lernst.'
      : ways.isEmpty
      ? 'Wähle, wie ihr üben könnt.'
      : ways.contains(Way.meet) && place == null
      ? 'Zum Treffen braucht es einen Ort.'
      : null;

  Map<String, dynamic> toData() => {
    'speaks': {for (final e in speaks.entries) e.key: e.value.name},
    'learns': {for (final e in learns.entries) e.key: e.value.name},
    if (goals.isNotEmpty) 'goals': [for (final goal in goals) goal.name],
    'ways': [for (final way in ways) way.name],
    if (slots.isNotEmpty) 'slots': [for (final slot in slots) slot.name],
    if (about.isNotEmpty) 'about': about,
    if (place != null && ways.contains(Way.meet)) 'place': placeToData(place!),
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
    DateTime? until,
  }) => Profile(
    speaks: speaks ?? this.speaks,
    learns: learns ?? this.learns,
    goals: goals ?? this.goals,
    ways: ways ?? this.ways,
    slots: slots ?? this.slots,
    about: about ?? this.about,
    place: place == null ? this.place : place(),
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
  });

  /// Was die andere Person mir beibringen kann.
  final List<String> iLearn;

  /// Was ich ihr beibringen kann.
  final List<String> theyLearn;
  final Set<Way> ways;
  final Set<Slot> slots;
  final Set<Goal> goals;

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
    return Match(
      iLearn: iLearn,
      theyLearn: theyLearn,
      ways: ways,
      slots: me.slots.intersection(other.slots),
      goals: me.goals.intersection(other.goals),
    );
  }
}
