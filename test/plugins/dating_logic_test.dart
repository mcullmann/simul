import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/danger.dart';
import 'package:messenger/src/plugins/dating/matching.dart';
import 'package:messenger/src/plugins/dating/model.dart';

final _now = DateTime(2026, 12, 24, 20);
final _erfurt = Area.around(50.9827, 11.0297);
final _jena = Area.around(50.9272, 11.5860);

Profile _profile({
  Mode mode = Mode.serious,
  String gender = 'w',
  Set<String> seeks = const {'m'},
  int age = 34,
  int from = 28,
  int to = 45,
  Area? area,
  int maxKm = 50,
  Map<String, String> facts = const {},
  Map<String, Set<String>> wants = const {},
  Map<String, Answer> answers = const {},
  List<Interest> interests = const [],
  List<String> intents = const ['Eine Nacht'],
  Set<int> times = const {},
  DateTime? until,
}) => Profile(
  mode: mode,
  name: 'Nora',
  age: age,
  gender: gender,
  seeks: seeks,
  ageFrom: from,
  ageTo: to,
  area: area ?? _erfurt,
  maxKm: maxKm,
  facts: facts,
  wants: wants,
  answers: answers,
  interests: interests,
  intents: intents,
  times: times,
  until: until,
);

final _him = _profile(gender: 'm', seeks: {'w'}, age: 37);

Fit? _fit(Profile a, Profile b) => compare(a, b, now: _now);

/// In beide Richtungen muss dasselbe herauskommen.
void _expectExcluded(Profile a, Profile b, {required bool excluded}) {
  expect(_fit(a, b) == null, excluded);
  expect(_fit(b, a) == null, excluded);
}

void main() {
  test('Geschlecht, Alter und Umkreis gelten in beide Richtungen', () {
    _expectExcluded(_profile(), _him, excluded: false);
    _expectExcluded(_profile(seeks: {'w'}), _him, excluded: true);
    _expectExcluded(_profile(to: 36), _him, excluded: true);
    _expectExcluded(_profile(age: 27), _him, excluded: true);
    _expectExcluded(_profile(area: _jena, maxKm: 20), _him, excluded: true);
    _expectExcluded(_profile(area: _jena), _him, excluded: false);
  });

  test('Bedingungen kennt nur das eigene Gerät', () {
    final noSmoke = _profile(
      wants: {
        'smoke': {'no', 'sometimes'},
      },
    );
    Profile he(String? smoke) =>
        _profile(gender: 'm', seeks: {'w'}, facts: {'smoke': ?smoke});
    expect(_fit(noSmoke, he('yes')), isNull);
    // Der andere sieht einen trotzdem, sonst verriete das die Bedingung.
    expect(_fit(he('yes'), noSmoke), isNotNull);
    _expectExcluded(noSmoke, he('no'), excluded: false);
    expect(_fit(noSmoke, he(null))!.unknown.single.id, 'smoke');
  });

  test('Verschiedene Arten der Suche begegnen sich nie', () {
    final friend = _profile(mode: Mode.friends, gender: 'm', seeks: {'w'});
    _expectExcluded(_profile(), friend, excluded: true);
  });

  test('Bedingungen bei Fragen schließen aus, der Rest wird genannt', () {
    Map<String, Answer> answers(int own, Set<int> ok, int weight) => {
      'money': Answer(own, ok, weight: weight),
      'tidy': const Answer(1, {1}),
    };
    final she = _profile(answers: answers(0, {0}, 3));
    Profile he(int own) => _profile(
      gender: 'm',
      seeks: {'w'},
      answers: answers(own, {0, 1, 2}, 1),
    );
    expect(_fit(she, he(2)), isNull);
    expect(_fit(she, he(0))!.agreed.map((q) => q.id), ['money', 'tidy']);
    final mild = _profile(answers: answers(0, {0}, 2));
    expect(_fit(mild, he(2))!.differing.single.id, 'money');
    expect(_fit(mild, he(0))!.score, greaterThan(_fit(mild, he(2))!.score));
  });

  test('Seltene Interessen und Lehren mit Lernen zählen mehr', () {
    const chess = Interest('Schach', level: 2, wish: Wish.learn);
    const cinema = Interest('Kino', level: 2);
    final me = _profile(mode: Mode.friends, interests: [cinema, chess]);
    final other = _profile(
      mode: Mode.friends,
      gender: 'm',
      seeks: {},
      interests: [
        const Interest('kino', level: 2),
        const Interest('Schach', level: 3, wish: Wish.teach),
      ],
    );
    final common = commonInterests(me, other);
    expect(common.map((c) => c.mine.name), ['Schach', 'Kino']);
    expect(common.first.teaches, isTrue);

    final rarity = rarityAmong([
      _profile(interests: [cinema]),
      _profile(interests: [cinema, chess]),
    ]);
    expect(rarity('kino'), 1);
    expect(rarity('schach'), greaterThan(1.5));
  });

  test('Wer heute Zeit hat, steht vorn', () {
    Profile he(DateTime? until) =>
        _profile(mode: Mode.tonight, gender: 'm', seeks: {'w'}, until: until);
    final she = _profile(mode: Mode.tonight);
    final now = _fit(she, he(_now.add(const Duration(hours: 3))))!;
    final late = _fit(she, he(_now.subtract(const Duration(hours: 1))))!;
    expect((now.availableNow, late.availableNow), (true, false));
    expect(now.score, greaterThan(late.score));
  });

  test('Der genaue Ort verlässt das Gerät nicht', () {
    final a = Area.around(50.98271, 11.02971);
    final b = Area.around(50.98001, 11.04501);
    expect(a, b);
    expect(Area.parse([50.98271, 11.02971]), a);
    expect(_erfurt.kmTo(_jena), closeTo(39, 6));
    final own = _profile().copyWith(place: '99084 Erfurt');
    expect('${own.toCard()}', isNot(contains('Erfurt')));
    expect(Profile.fromJson(own.toJson(), Mode.serious).place, '99084 Erfurt');
  });

  test('Bei One-Nights sind Bilder immer offen, sonst nach Wunsch', () {
    for (final mode in Mode.values) {
      final card = _profile(mode: mode)
          .copyWith(
            photoRule: PhotoRule.ask,
            photoCount: 1,
            veil: [List.filled(veilSize, 1)],
          )
          .toCard();
      final open = mode == Mode.tonight;
      expect(card['photos'], open ? 'open' : 'ask');
      expect(card.containsKey('veil'), !open);
    }
    final empty = _profile(mode: Mode.tonight);
    expect(empty.missing, ['Mindestens ein Bild']);
    expect(empty.copyWith(photoCount: 1).missing, isEmpty);
  });

  test('Fremde Profile werden geprüft', () {
    final good = _profile(facts: {'smoke': 'no'}).toCard();
    expect(Profile.parse(good)!.facts, {'smoke': 'no'});
    expect(Profile.parse({...good, 'age': 17}), isNull);
    expect(Profile.parse({...good, 'v': 2}), isNull);
    expect(Profile.parse({...good, 'name': ' \n'}), isNull);
    expect(Profile.parse({...good, 'area': 'Erfurt'}), isNull);
    final odd = Profile.parse({
      ...good,
      'name': 'No\nra\u202E',
      'ages': [3, 'x'],
      'facts': {'smoke': 'lila', 'unbekannt': 'x', 'group': 'two'},
      'interests': [
        1,
        {'name': 'Kino', 'level': 99},
        {'name': 'kino'},
      ],
      'answers': {
        'money': {'own': 9},
        'tidy': 3,
      },
      'veil': [
        [1, 2],
      ],
      'times': [-1, 3, 400, double.nan],
      'prompts': [
        ['Frage'],
        ['Frage', 'Antwort'],
        5,
      ],
      'seeks': 'alle',
    })!;
    expect(odd.name, 'No ra');
    expect((odd.ageFrom, odd.ageTo), (18, 99));
    expect(odd.facts, isEmpty);
    expect(odd.interests.single.name, 'kino');
    expect(odd.answers, isEmpty);
    expect(odd.veil, isEmpty);
    expect(odd.times, {3});
    expect(odd.prompts, {'Frage': 'Antwort'});
  });

  test('Ein Freundschaftsprofil verrät keine Vorlieben aus anderen Arten', () {
    final card = _profile(
      mode: Mode.friends,
      facts: {'protection': 'always', 'kids': 'want', 'energy': 'quiet'},
      answers: {
        'sex': const Answer(0, {0}),
      },
    ).copyWith(limits: ['Nichts ohne Kondom']).toCard();
    expect(card['facts'], {'energy': 'quiet'});
    expect(card.containsKey('answers'), isFalse);
    expect(card.containsKey('limits'), isFalse);
  });

  test('Tagesauswahl bleibt über den Tag gleich und enthält etwas Neues', () {
    final people = List.generate(20, (i) => i);
    final a = dailyPicks(people, count: 5, day: 7);
    expect(a.picks, dailyPicks(people, count: 5, day: 7).picks);
    expect(a.picks.take(4), [0, 1, 2, 3]);
    expect(a.picks.last, a.surprise);
    expect(a.surprise, greaterThan(3));
    expect(dailyPicks([1, 2], count: 5, day: 7).surprise, isNull);
  });

  test('Alter und Betrugsworte', () {
    final born = DateTime(2008, 12, 25);
    expect(ageOn(born, DateTime(2026, 12, 24)), 17);
    expect(ageOn(born, DateTime(2026, 12, 25)), 18);
  });

  test('Warnungen nennen, worum es geht', () {
    for (final (text, danger) in const [
      ('Schick mir eine Gutscheinkarte', Danger.money),
      ('Lass uns bei Telegram schreiben', Danger.elsewhere),
      ('Ich verdiene mit Trading 500 am Tag', Danger.money),
      ('Zahl, sonst schicke ich dein Video an deine Freunde', Danger.blackmail),
      ('Ich veröffentliche deine Bilder', Danger.blackmail),
      ('Ich bin erst 16', Danger.underage),
      ('bin 15 Jahre alt', Danger.underage),
      ('Kaffee am Samstag?', null),
      ('Ich bin übrigens erst 16', Danger.underage),
      ('Ich bin seit 16 Jahren in Erfurt', null),
      ('Ich bin gegen 17 Uhr da', null),
      ('Ich bin mit 17 ausgezogen', null),
      ('Ich bin 16 km weit weg', null),
      ('Ich bin um 17 Uhr da', null),
      ('Bin 17:30 da', null),
      ('Schick mir gern Bilder vom Urlaub', null),
    ]) {
      expect(dangerIn(text), danger, reason: text);
    }
    expect(dangerIn(null), isNull);
  });

  test('Unsichtbare Zeichen und Zeichentürme fallen aus fremden Texten', () {
    final data = _profile().toCard()
      ..['name'] = 'Be\u200bn\ufeff\u202e'
      ..['about'] = 'Z${'\u0335' * 50}algo 👩‍💻';
    final read = Profile.parse(data)!;
    expect(read.name, 'Ben');
    expect(read.about, 'Z\u0335\u0335algo 👩‍💻');
  });

  test('„Heute Abend Zeit“ gilt nicht auf Vorrat', () {
    final now = DateTime(2026, 12, 24, 20);
    final person = _profile();
    expect(
      person
          .copyWith(until: () => now.add(const Duration(hours: 8)))
          .isAvailableNow(now),
      isTrue,
    );
    expect(
      person
          .copyWith(until: () => now.add(const Duration(days: 300)))
          .isAvailableNow(now),
      isFalse,
    );
  });

  test('Kennungen im Katalog sind eindeutig', () {
    for (final ids in [
      facts.map((f) => f.id),
      questions.map((q) => q.id),
      interestAreas.values.expand((i) => i).map((i) => i.toLowerCase()),
    ]) {
      expect(ids.toSet().length, ids.length);
    }
  });
}
