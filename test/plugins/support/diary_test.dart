import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/support/diary.dart';
import 'package:messenger/src/plugins/support/own_store.dart';
import 'package:messenger/src/plugins/support/plan.dart';

import '../../support/fake_plugin_host.dart';

const _pain = Mark(id: 'pain', name: 'Schmerz', kind: MarkKind.scale);
const _sleep = Mark(
  id: 'sleep',
  name: 'Schlaf',
  kind: MarkKind.number,
  unit: 'Std.',
);
const _pill = Mark(id: 'pill', name: 'Tablette', kind: MarkKind.check);

DiaryEntry _entry(
  String id,
  DateTime at, {
  Mood? mood,
  String text = '',
  Map<String, double> values = const {},
}) => DiaryEntry(id: id, at: at, mood: mood, text: text, values: values);

void main() {
  final monday = DateTime(2026, 12, 21, 8, 5);

  test('Zahlen lesen und zeigen', () {
    expect(parseNumber('7'), 7);
    expect(parseNumber(' 7,5 '), 7.5);
    expect(parseNumber('7.5'), 7.5);
    expect(parseNumber('viel'), isNull);
    expect(parseNumber('-3'), isNull);
    expect(showNumber(7.5), '7,5');
    expect(showNumber(7), '7');
  });

  test('Einträge überstehen Speichern und Laden, auch über Monate', () async {
    final host = FakePluginHost();
    final store = OwnStore.of(host);
    await store.save(_entry('a', monday, mood: Mood.good, text: 'Ruhig'));
    await store.save(
      _entry('b', DateTime(2026, 11, 2), values: const {'pain': 4}),
    );
    await store.setMarks(const [_pain]);
    // Der Eintrag wandert in einen anderen Monat und bleibt einmal da.
    await store.save(_entry('a', DateTime(2026, 11, 3), mood: Mood.bad));
    OwnStore.close(host);

    final again = OwnStore.of(host);
    await again.ready;
    expect([for (final e in again.entries) e.id], ['a', 'b']);
    expect(again.entries.first.mood, Mood.bad);
    expect(again.marks.single.name, 'Schmerz');
    await again.remove(again.entries.first);
    expect(host.personal['diary.2026-11'], isNot(contains('"a"')));
  });

  test('Gleichzeitige Änderungen gehen nicht verloren', () async {
    final host = FakePluginHost();
    final store = OwnStore.of(host);
    await Future.wait([
      for (var i = 0; i < 20; i++)
        store.save(_entry('$i', monday.add(Duration(minutes: i)))),
    ]);
    OwnStore.close(host);
    final again = OwnStore.of(host);
    await again.ready;
    expect(again.entries, hasLength(20));
  });

  test(
    'Lässt sich die Ablage nicht lesen, wird nichts überschrieben',
    () async {
      var writes = 0;
      final store = OwnStore(
        read: (_) async => throw const PluginException('kaputt'),
        write: (_, _) async => writes++,
      );
      await expectLater(
        store.save(_entry('a', monday)),
        throwsA(isA<PluginException>()),
      );
      expect(writes, 0);
    },
  );

  test('Unverstandenes bleibt beim Schreiben erhalten', () async {
    final host = FakePluginHost();
    await host.write('diary.months', ['2026-12'], personal: true);
    await host.write('diary.2026-12', [
      {'v': 9, 'neu': 'aus der Zukunft'},
    ], personal: true);
    final store = OwnStore.of(host);
    await store.save(_entry('a', monday, text: 'x'));
    expect(host.personal['diary.2026-12'], contains('aus der Zukunft'));
    expect(store.entries, hasLength(1));
  });

  test('Alles entfernen lässt nichts zurück', () async {
    final host = FakePluginHost();
    final store = OwnStore.of(host);
    await store.save(_entry('a', monday));
    await store.setMarks(const [_pain]);
    await store.setPlan(
      const Plan().change(PlanPart.self, const [PlanLine('Musik')]),
    );
    await store.clear();
    expect(host.personal, isEmpty);
    expect(store.entries, isEmpty);
  });

  test('Je Tag ein Wert, Tage ohne Angabe fehlen', () {
    final points = perDay([
      _entry('a', monday, values: const {'pain': 2}),
      _entry('b', monday.add(const Duration(hours: 3)), values: {'pain': 5}),
      _entry('c', DateTime(2026, 12, 23), mood: Mood.good),
      _entry('d', DateTime(2026, 12, 19), values: const {'pain': 1}),
    ], (e) => e.values['pain']);
    expect(points, [(DateTime(2026, 12, 19), 1), (DateTime(2026, 12, 21), 5)]);
  });

  group('Ausgabe', () {
    final entries = [
      _entry(
        'a',
        monday,
        mood: Mood.bad,
        text: 'Streit; "laut"',
        values: const {'pain': 6, 'sleep': 5.5, 'pill': 1},
      ),
      _entry('b', DateTime(2026, 12, 22), values: const {'pain': 3, 'pill': 0}),
      _entry('c', DateTime(2026, 10), mood: Mood.good),
    ];

    test('Texte stehen nur auf Wunsch darin', () {
      const choice = ReportChoice(from: null, marks: [_pain, _sleep, _pill]);
      final text = reportText(entries, choice);
      expect(text, isNot(contains('Streit')));
      expect(text, contains('01.10.2026 bis 22.12.2026'));
      expect(text, contains('Schmerz: 2 Angaben, von 3 bis 6 von 10'));
      expect(text, contains('Tablette: 1 von 2 Angaben ja'));
      expect(
        reportText(entries, const ReportChoice(from: null, texts: true)),
        contains('Streit'),
      );
    });

    test('Der Zeitraum gilt, Abgewähltes fehlt', () {
      final text = reportText(
        entries,
        ReportChoice(from: DateTime(2026, 12), mood: false, marks: [_sleep]),
      );
      expect(text, contains('Schlaf: 5,5 Std.'));
      expect(text, isNot(contains('Schlecht')));
      expect(text, isNot(contains('Schmerz')));
      expect(text, isNot(contains('10.2026')));
    });

    test('CSV: Trennzeichen maskiert, Formeln entschärft', () {
      final csv = reportCsv(
        entries.take(1),
        const ReportChoice(from: null, marks: [_sleep, _pill], texts: true),
      );
      expect(
        csv,
        'Datum;Uhrzeit;Befinden;Schlaf (Std.);Tablette;Text\r\n'
        '21.12.2026;8:05;Schlecht;5,5;ja;"Streit; ""laut"""\r\n',
      );
      expect(csvCell('=HYPERLINK("x")'), startsWith('"\'='));
      expect(csvCell('-3'), "'-3");
    });
  });

  test('Eigenes wird beim Laden nie gekürzt', () async {
    final host = FakePluginHost();
    final store = OwnStore.of(host);
    final text = '👩‍👩‍👧' * 2000;
    await store.save(_entry('a', monday, text: text));
    await store.setPlan(
      Plan({
        PlanPart.self: [for (var i = 0; i < 45; i++) PlanLine('Zeile $i')],
      }),
    );
    OwnStore.close(host);
    final again = OwnStore.of(host);
    await again.ready;
    expect(again.entries.single.text, text);
    expect(again.plan[PlanPart.self], hasLength(45));
  });

  test(
    'Eine Sicherung holt Fehlendes zurück und überschreibt nichts',
    () async {
      final host = FakePluginHost();
      final store = OwnStore.of(host);
      await store.save(_entry('a', monday, text: 'alt'));
      await store.save(_entry('b', DateTime(2026, 11, 2), text: 'zweiter'));
      await store.setMarks(const [_pain]);
      await store.setPlan(
        const Plan({
          PlanPart.self: [PlanLine('Musik')],
        }),
      );
      final saved = jsonDecode(jsonEncode(store.backup())) as Map;
      await store.remove(store.entries.last);
      await store.save(_entry('a', monday, text: 'neu'));
      expect(await store.restore(saved), 1);
      expect([for (final e in store.entries) e.text], ['neu', 'zweiter']);
      expect(store.marks, hasLength(1));

      final other = FakePluginHost();
      final fresh = OwnStore.of(other);
      expect(await fresh.restore(saved), 2);
      expect(fresh.plan[PlanPart.self].single.text, 'Musik');
      OwnStore.close(other);
      final again = OwnStore.of(other);
      await again.ready;
      expect(again.entries, hasLength(2));
      await expectLater(
        fresh.restore(const {'entries': <Object>[]}),
        throwsA(isA<PluginException>()),
      );
    },
  );

  test('Der Plan liest Fremdes vorsichtig und geht als Text hinaus', () {
    final plan = Plan.of(const {
      'people': [
        {'text': 'Mira', 'number': '0151 000'},
        {'number': 'ohne Name'},
        'x',
      ],
      'self': 'kaputt',
    });
    expect(plan[PlanPart.people], hasLength(1));
    expect(plan[PlanPart.self], isEmpty);
    expect(plan.asText, contains('- Mira, 0151 000'));
    expect(plan.change(PlanPart.people, const []).isEmpty, isTrue);
  });
}
