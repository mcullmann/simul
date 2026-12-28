/// Profile, wie sie auf dem Gerät liegen und wie andere sie sehen.
library;

import 'dart:math';

import 'catalog.dart';

/// Unter diesem Alter gibt es kein Profil, weder ein eigenes noch ein fremdes.
const minAge = 18;
const maxAge = 120;
const maxPhotos = 6;
const maxAbout = 1000;
const maxAnswer = 300;
const maxOwnText = 60;

/// So lange gilt ein Profil, wenn es niemand erneuert.
const profileLife = Duration(days: 30);

/// Eine Gegend von rund fünf mal fünf Kilometern. Etwas Genaueres verlässt das
/// Gerät nie, auch nicht als Entfernung.
class Area {
  const Area._(this.lat, this.lon);

  factory Area.around(double lat, double lon) =>
      Area._(_snap(lat, _latStep), _snap(lon, _lonStep));

  final double lat;
  final double lon;

  static const _latStep = 0.05;
  static const _lonStep = 0.08;

  static double _snap(double value, double step) =>
      double.parse(((value / step).round() * step).toStringAsFixed(2));

  static Area? parse(Object? json) {
    if (json case [final num lat, final num lon]
        when lat.abs() <= 90 && lon.abs() <= 180) {
      // Auch fremde Angaben: genauer als nötig merkt sich Simul nichts.
      return Area.around(lat.toDouble(), lon.toDouble());
    }
    return null;
  }

  List<double> toJson() => [lat, lon];

  double kmTo(Area other) {
    double rad(double deg) => deg * pi / 180;
    final dLat = rad(other.lat - lat);
    final dLon = rad(other.lon - lon);
    final a =
        pow(sin(dLat / 2), 2) +
        cos(rad(lat)) * cos(rad(other.lat)) * pow(sin(dLon / 2), 2);
    return 2 * 6371 * asin(min(1, sqrt(a)));
  }

  @override
  bool operator ==(Object other) =>
      other is Area && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);
}

/// Entfernung nur als Stufe.
String distanceLabel(double km) => switch (km) {
  < 10 => 'In deiner Nähe',
  < 25 => 'Unter 25 km',
  < 50 => 'Unter 50 km',
  < 100 => 'Unter 100 km',
  _ => 'Weiter weg',
};

/// Wann andere die eigenen Bilder sehen.
enum PhotoRule {
  open('Sofort', 'Alle am Treffpunkt sehen deine Bilder.'),
  match(
    'Bei gegenseitigem Interesse',
    'Deine Bilder gehen automatisch ins Gespräch, sobald ihr euch beide '
        'gemeldet habt.',
  ),
  ask('Nur wenn ich sie freigebe', 'Du entscheidest in jedem Gespräch selbst.');

  const PhotoRule(this.label, this.detail);

  final String label;
  final String detail;
}

/// Was man an einem Interesse sucht oder anbietet.
enum Wish {
  none(''),
  company('sucht Mitmachende'),
  learn('möchte es lernen'),
  teach('zeigt es gern');

  const Wish(this.label);

  final String label;
}

class Interest {
  const Interest(
    this.name, {
    this.level = 1,
    this.wish = Wish.none,
    this.note = '',
  });

  final String name;

  /// Stelle in [interestLevels].
  final int level;
  final Wish wish;

  /// Was genau, etwa „Gaia Project, Mittwochsrunde“.
  final String note;

  String get key => name.toLowerCase();

  Interest copyWith({int? level, Wish? wish, String? note}) => Interest(
    name,
    level: level ?? this.level,
    wish: wish ?? this.wish,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'level': level,
    if (wish != Wish.none) 'wish': wish.name,
    if (note.isNotEmpty) 'note': note,
  };

  static Interest? parse(Object? json) {
    if (json is! Map) return null;
    final name = _line(json['name'], maxOwnText);
    if (name == null) return null;
    return Interest(
      name,
      level: _int(json['level'], 0, interestLevels.length - 1) ?? 1,
      wish: Wish.values.asNameMap()[json['wish']] ?? Wish.none,
      note: _line(json['note'], 120) ?? '',
    );
  }
}

/// Die Antwort auf eine [Question].
class Answer {
  const Answer(this.own, this.accepted, {this.weight = 1});

  /// Eine fremde Antwort. Was dem anderen recht wäre, erfährt niemand.
  const Answer.theirs(this.own) : accepted = const {}, weight = 1;

  /// Nummer der eigenen Antwort.
  final int own;

  /// Welche Antworten beim anderen in Ordnung sind.
  final Set<int> accepted;

  /// 1 schön, 2 wichtig, 3 Bedingung.
  final int weight;

  Map<String, dynamic> toJson() => {
    'own': own,
    'ok': accepted.toList()..sort(),
    'weight': weight,
  };

  static Answer? parse(Object? json, Question question) {
    if (json is! Map) return null;
    final last = question.options.length - 1;
    final own = _int(json['own'], 0, last);
    if (own == null) return null;
    final accepted = {for (final a in _list(json['ok'], 20)) ?_int(a, 0, last)};
    return Answer(
      own,
      accepted.isEmpty ? {own} : accepted,
      weight: _int(json['weight'], 1, 3) ?? 1,
    );
  }
}

/// Ein Profil für eine Art der Suche. Das eigene enthält mehr als das, was
/// andere sehen; hinaus geht nur [toCard].
class Profile {
  const Profile({
    required this.mode,
    this.name = '',
    this.age = 0,
    this.gender,
    this.seeks = const {},
    this.ageFrom = minAge,
    this.ageTo = 99,
    this.area,
    this.maxKm = 50,
    this.intents = const [],
    this.limits = const [],
    this.about = '',
    this.prompts = const {},
    this.facts = const {},
    this.wants = const {},
    this.answers = const {},
    this.interests = const [],
    this.times = const {},
    this.photoRule = PhotoRule.open,
    this.photoCount = 0,
    this.veil = const [],
    this.until,
    this.place = '',
    this.later = '',
    this.invisible = false,
  });

  final Mode mode;
  final String name;
  final int age;
  final String? gender;

  /// Leer heißt: alle.
  final Set<String> seeks;
  final int ageFrom;
  final int ageTo;
  final Area? area;
  final int maxKm;

  /// Was genau jemand sucht, auch in eigenen Worten.
  final List<String> intents;
  final List<String> limits;
  final String about;

  /// Leitfrage zu Antwort.
  final Map<String, String> prompts;
  final Map<String, String> facts;

  /// Bedingungen: Nur diese Angaben kommen beim anderen infrage. Sie bleiben
  /// auf dem Gerät, ebenso was an fremden Antworten recht wäre.
  final Map<String, Set<String>> wants;
  final Map<String, Answer> answers;
  final List<Interest> interests;
  final Set<int> times;
  final PhotoRule photoRule;

  /// So viele Bilder gibt es, auch wenn sie noch nicht zu sehen sind.
  final int photoCount;

  /// Grobe Farbflächen verdeckter Bilder, je Bild 48 Werte.
  final List<List<int>> veil;

  /// Bis dahin gilt „heute“.
  final DateTime? until;

  /// Der gewählte Ort. Bleibt auf dem Gerät.
  final String place;

  /// Was man erst im Gespräch erzählt. Geht nur hinaus, wenn man es dort sendet.
  final String later;

  /// Das Profil steht an keinem Treffpunkt. Nur wen man anschreibt, bekommt es.
  final bool invisible;

  /// Bei One-Nights gehören Bilder dazu, und in ein Zeichen passen keine.
  bool get isInvisible => invisible && mode != Mode.tonight;

  /// Bei One-Nights sind Bilder immer sichtbar. Wer unsichtbar sucht, kann sie
  /// frühestens im Gespräch zeigen.
  PhotoRule get effectiveRule => mode == Mode.tonight
      ? PhotoRule.open
      : invisible && photoRule == PhotoRule.open
      ? PhotoRule.match
      : photoRule;

  /// Länger als bis zum nächsten Morgen gilt „heute Abend“ nie, auch wenn ein
  /// fremdes Profil es behauptet.
  bool isAvailableNow(DateTime now) =>
      until != null &&
      until!.isAfter(now) &&
      until!.difference(now) <= const Duration(hours: 36);

  /// Was noch fehlt, bevor das Profil andere erreicht. Leer: vollständig.
  List<String> get missing => [
    if (name.trim().isEmpty) 'Dein Name',
    if (age < minAge) 'Dein Alter',
    if (area == null) 'Deine Gegend',
    if (mode != Mode.friends && gender == null) 'Dein Geschlecht',
    if (mode == Mode.tonight && photoCount == 0) 'Mindestens ein Bild',
    if (mode == Mode.tonight && intents.isEmpty) 'Was du suchst',
    if (mode == Mode.serious && intents.isEmpty) 'Was du suchst',
    if (mode == Mode.serious && prompts.length < 2) 'Zwei beantwortete Fragen',
    if (mode == Mode.friends && interests.length < 3) 'Drei Interessen',
  ];

  Profile copyWith({
    String? name,
    int? age,
    String? gender,
    Set<String>? seeks,
    int? ageFrom,
    int? ageTo,
    Area? area,
    int? maxKm,
    List<String>? intents,
    List<String>? limits,
    String? about,
    Map<String, String>? prompts,
    Map<String, String>? facts,
    Map<String, Set<String>>? wants,
    Map<String, Answer>? answers,
    List<Interest>? interests,
    Set<int>? times,
    PhotoRule? photoRule,
    int? photoCount,
    List<List<int>>? veil,
    DateTime? Function()? until,
    String? place,
    String? later,
    bool? invisible,
  }) => Profile(
    mode: mode,
    name: name ?? this.name,
    age: age ?? this.age,
    gender: switch (gender) {
      null => this.gender,
      '' => null,
      final chosen => chosen,
    },
    seeks: seeks ?? this.seeks,
    ageFrom: ageFrom ?? this.ageFrom,
    ageTo: ageTo ?? this.ageTo,
    area: area ?? this.area,
    maxKm: maxKm ?? this.maxKm,
    intents: intents ?? this.intents,
    limits: limits ?? this.limits,
    about: about ?? this.about,
    prompts: prompts ?? this.prompts,
    facts: facts ?? this.facts,
    wants: wants ?? this.wants,
    answers: answers ?? this.answers,
    interests: interests ?? this.interests,
    times: times ?? this.times,
    photoRule: photoRule ?? this.photoRule,
    photoCount: photoCount ?? this.photoCount,
    veil: veil ?? this.veil,
    until: until == null ? this.until : until(),
    place: place ?? this.place,
    later: later ?? this.later,
    invisible: invisible ?? this.invisible,
  );

  /// Was andere am Treffpunkt lesen. Nur Felder, die zur Art der Suche
  /// gehören: In einem Freundschaftsprofil steht nie, wen jemand liebt.
  Map<String, dynamic> toCard() => {
    'v': 1,
    'mode': mode.name,
    'name': name.trim(),
    'age': age,
    if (gender != null) 'gender': gender,
    if (seeks.isNotEmpty) 'seeks': seeks.toList()..sort(),
    'ages': [ageFrom, ageTo],
    if (area != null) 'area': area!.toJson(),
    'km': maxKm,
    if (intents.isNotEmpty) 'intents': intents,
    if (limits.isNotEmpty && mode != Mode.friends) 'limits': limits,
    if (about.trim().isNotEmpty) 'about': about.trim(),
    if (prompts.isNotEmpty)
      'prompts': [
        for (final MapEntry(:key, :value) in prompts.entries) [key, value],
      ],
    'facts': {
      for (final MapEntry(:key, :value) in facts.entries)
        if (factById(key) case final fact?
            when fact.modes.contains(mode) && !fact.inChat)
          key: value,
    },
    if (mode == Mode.serious && answers.isNotEmpty)
      'answers': {
        for (final MapEntry(:key, :value) in answers.entries)
          key: {'own': value.own},
      },
    if (interests.isNotEmpty)
      'interests': [for (final i in interests) i.toJson()],
    if (times.isNotEmpty) 'times': times.toList()..sort(),
    'photos': effectiveRule.name,
    'photoCount': photoCount,
    if (effectiveRule != PhotoRule.open && veil.isNotEmpty) 'veil': veil,
    if (until != null && mode == Mode.tonight)
      'until': until!.millisecondsSinceEpoch,
  };

  /// Alles, für die Ablage auf dem Gerät.
  Map<String, dynamic> toJson() => {
    ...toCard(),
    'rule': photoRule.name,
    'veil': veil,
    'place': place,
    'later': later,
    'invisible': invisible,
    'ownFacts': facts,
    'wants': {
      for (final MapEntry(:key, :value) in wants.entries) key: value.toList(),
    },
    'answers': {
      for (final MapEntry(:key, :value) in answers.entries) key: value.toJson(),
    },
  };

  static Profile fromJson(Map<dynamic, dynamic> json, Mode mode) {
    final read = _read(json, mode);
    return read.copyWith(
      photoRule: PhotoRule.values.asNameMap()[json['rule']],
      place: _line(json['place'], 100),
      later: _text(json['later'], maxAbout),
      invisible: json['invisible'] == true,
      wants: {
        for (final MapEntry(:key, :value) in _map(json['wants']).entries)
          if (factById('$key') case final fact?
              when fact.modes.contains(mode) && !fact.inChat)
            fact.id: {
              for (final v in _list(value, 20))
                if (fact.options.containsKey(v)) v as String,
            },
      }..removeWhere((_, options) => options.isEmpty),
      facts: {
        ...read.facts,
        for (final MapEntry(:key, :value) in _map(json['ownFacts']).entries)
          if (factById('$key') case final fact?
              when fact.modes.contains(mode) && fact.options.containsKey(value))
            fact.id: value as String,
      },
      answers: {
        for (final q in questions)
          q.id: ?Answer.parse(_map(json['answers'])[q.id], q),
      },
    );
  }

  /// Liest ein fremdes Profil. `null`, wenn es keines ist, das wir zeigen.
  static Profile? parse(Map<String, dynamic> json) {
    final mode = Mode.parse(json['mode']);
    if (json['v'] != 1 || mode == null) return null;
    final profile = _read(json, mode);
    if (profile.name.isEmpty ||
        profile.age < minAge ||
        profile.age > maxAge ||
        profile.area == null) {
      return null;
    }
    return profile;
  }

  static Profile _read(Map<dynamic, dynamic> json, Mode mode) {
    final ages = json['ages'];
    var from = ages is List && ages.length == 2 ? _int(ages[0], 0, 999) : null;
    var to = ages is List && ages.length == 2 ? _int(ages[1], 0, 999) : null;
    from = max(minAge, from ?? minAge);
    to = max(from, to ?? 99);
    final until = _int(json['until'], 0, 1 << 52);
    return Profile(
      mode: mode,
      name: _line(json['name'], 40) ?? '',
      age: _int(json['age'], 0, 999) ?? 0,
      gender: genders.containsKey(json['gender'])
          ? json['gender'] as String
          : null,
      seeks: {
        for (final s in _list(json['seeks'], 10))
          if (genders.containsKey(s)) s as String,
      },
      ageFrom: from,
      ageTo: to,
      area: Area.parse(json['area']),
      maxKm: _int(json['km'], 1, 1000) ?? 50,
      intents: _lines(json['intents'], 12),
      limits: _lines(json['limits'], 12),
      about: _text(json['about'], maxAbout),
      prompts: {
        for (final p in _list(json['prompts'], 8))
          if (p case [final q, final a])
            if ((_line(q, 100), _text(a, maxAnswer)) case (final q?, final a)
                when a.isNotEmpty)
              q: a,
      },
      facts: {
        for (final MapEntry(:key, :value) in _map(json['facts']).entries)
          if (factById('$key') case final fact?
              when fact.modes.contains(mode) &&
                  !fact.inChat &&
                  fact.options.containsKey(value))
            fact.id: value as String,
      },
      answers: {
        for (final q in questions)
          if (_int(
                _map(_map(json['answers'])[q.id])['own'],
                0,
                q.options.length - 1,
              )
              case final own?)
            q.id: Answer.theirs(own),
      },
      interests: {
        for (final i in _list(
          json['interests'],
          40,
        ).map(Interest.parse).nonNulls)
          i.key: i,
      }.values.toList(),
      times: {
        for (final t in _list(json['times'], slotCount))
          ?_int(t, 0, slotCount - 1),
      },
      photoRule: PhotoRule.values.asNameMap()[json['photos']] ?? PhotoRule.open,
      photoCount: _int(json['photoCount'], 0, maxPhotos) ?? 0,
      veil: [
        for (final v in _list(json['veil'], maxPhotos))
          if (v is List && v.length == veilSize)
            [for (final c in v) _int(c, 0, 0xFFFFFF) ?? 0x888888],
      ],
      until: until == null ? null : DateTime.fromMillisecondsSinceEpoch(until),
    );
  }
}

const veilColumns = 6;
const veilRows = 8;
const veilSize = veilColumns * veilRows;

int ageOn(DateTime born, DateTime day) {
  final hadBirthday =
      day.month > born.month ||
      (day.month == born.month && day.day >= born.day);
  return day.year - born.year - (hadBirthday ? 0 : 1);
}

/// Eine Zeile ohne Umbrüche und unsichtbare Zeichen, sonst `null`.
String? _line(Object? value, int length) {
  if (value is! String) return null;
  final line = _clean(value).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (line.isEmpty) return null;
  return String.fromCharCodes(line.runes.take(length));
}

String _text(Object? value, int length) => value is String
    ? String.fromCharCodes(_clean(value).trim().runes.take(length))
    : '';

final _control = RegExp(
  r'[\u0000-\u0009\u000B-\u001F\u007F\u202A-\u202E\u2066-\u2069]',
);
final _invisible = RegExp(
  r'[\u00AD\u061C\u200B\u200E\u200F\u2060-\u2064\uFEFF]',
);
final _towers = RegExp(r'([\u0300-\u036F]{2})[\u0300-\u036F]+');

/// Ohne Steuerzeichen, ohne Zeichen, die die Schreibrichtung umdrehen oder
/// unsichtbar sind, und ohne Türme aus Akzenten, die über andere Zeilen ragen.
String _clean(String text) => text
    .replaceAll(_control, ' ')
    .replaceAll(_invisible, '')
    .replaceAllMapped(_towers, (m) => m[1]!);

/// Fremder Text zum Anzeigen, höchstens [length] Zeichen.
String cleanText(Object? value, int length) => _text(value, length);

/// Ein fremder Name in einer Zeile.
String cleanName(Object? value) =>
    _text(value is String ? value.replaceAll(RegExp(r'\s+'), ' ') : value, 60);

int? _int(Object? value, int low, int high) =>
    value is num && value.isFinite && value >= low && value <= high
    ? value.toInt()
    : null;

List<Object?> _list(Object? value, int count) =>
    value is List ? value.take(count).toList() : const [];

Map<Object?, Object?> _map(Object? value) => value is Map ? value : const {};

List<String> _lines(Object? value, int count) =>
    {for (final v in _list(value, count)) ?_line(v, maxOwnText)}.toList();
