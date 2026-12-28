import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugins/tasks/quick.dart';
import 'package:messenger/src/plugins/tasks/rule.dart';

/// Montag, 28.12.2026, 10 Uhr.
final _now = DateTime(2026, 12, 28, 10);

Quick _read(String text, {Set<String> ignored = const {}}) => parseQuick(
  text,
  now: _now,
  lists: const ['Einkauf', 'Haus und Garten', 'Haus'],
  people: const ['Anna', 'Bert'],
  ignored: ignored,
);

void main() {
  void day(String text, String title, DateTime? day, [int? minutes]) =>
      test(text, () {
        final quick = _read(text);
        expect(quick.title, title);
        expect(quick.day, day);
        expect(quick.minutes, minutes);
      });

  day(
    'Müll rausbringen morgen 18 Uhr',
    'Müll rausbringen',
    DateTime(2026, 12, 29),
    18 * 60,
  );
  day(
    'Zahnarzt anrufen übermorgen',
    'Zahnarzt anrufen',
    DateTime(2026, 12, 30),
  );
  day('Bericht abgeben Freitag', 'Bericht abgeben', DateTime(2027));
  day('Bericht bis Freitag abgeben', 'Bericht abgeben', DateTime(2027));
  day('Steuer 31.1.', 'Steuer', DateTime(2027, 1, 31));
  day('Steuer am 31. Januar', 'Steuer', DateTime(2027, 1, 31));
  day('Steuer 31.01.28', 'Steuer', DateTime(2028, 1, 31));
  day('Schalttag 29.2.', 'Schalttag', DateTime(2028, 2, 29));
  day('Reifen in 2 Wochen', 'Reifen', DateTime(2027, 1, 11));
  day('Reifen in einem Monat', 'Reifen', DateTime(2027, 1, 28));
  day('Planen nächste Woche', 'Planen', DateTime(2027, 1, 4));
  day('Montag anrufen', 'anrufen', DateTime(2027, 1, 4));
  day('Anruf um 9', 'Anruf', DateTime(2026, 12, 29), 9 * 60);
  day('Anruf 14:30', 'Anruf', DateTime(2026, 12, 28), 14 * 60 + 30);
  day('Anruf heute um 14.30 Uhr', 'Anruf', DateTime(2026, 12, 28), 870);

  for (final text in const [
    'Film 1917 ansehen',
    'Version 2.10 testen',
    'Morgenmantel kaufen',
    'Sonntagskleid abholen',
    'Buch „Der Montag, an dem alles begann“ lesen',
    '3.5 mm Klinkenkabel kaufen',
    'Vertrag 45.13. prüfen',
    'Zug 25 Uhr',
    'https://example.org/#anker lesen',
    'Preis +Unbekannt @Niemand',
    'Bis zum Ende lesen',
  ]) {
    test('nichts in: $text', () {
      final quick = _read(text);
      expect(quick.title, text);
      expect(quick.parts, isEmpty);
      expect(quick.day, isNull);
    });
  }

  void rule(String text, String title, List<DateTime> days, [int? minutes]) =>
      test(text, () {
        final quick = _read(text);
        expect(quick.title, title);
        expect(quick.minutes, minutes);
        var day = quick.day!;
        final all = [day];
        while (all.length < days.length) {
          all.add(day = quick.rule!.next(day, day));
        }
        expect(all, days);
      });

  rule('Blumen gießen alle 3 Tage', 'Blumen gießen', [
    DateTime(2026, 12, 28),
    DateTime(2026, 12, 31),
  ]);
  rule('Sport jeden Montag um 7', 'Sport', [
    DateTime(2027, 1, 4),
    DateTime(2027, 1, 11),
  ], 7 * 60);
  rule('Sport jeden Montag, Mittwoch und Freitag', 'Sport', [
    DateTime(2026, 12, 28),
    DateTime(2026, 12, 30),
    DateTime(2027),
    DateTime(2027, 1, 4),
  ]);
  rule('Verein jeden 2. Dienstag im Monat', 'Verein', [
    DateTime(2027, 1, 12),
    DateTime(2027, 2, 9),
  ]);
  rule('Treffen jeden letzten Freitag im Monat', 'Treffen', [
    DateTime(2027, 1, 29),
    DateTime(2027, 2, 26),
  ]);
  rule('Miete jeden 31.', 'Miete', [
    DateTime(2026, 12, 31),
    DateTime(2027, 1, 31),
    DateTime(2027, 2, 28),
    DateTime(2027, 3, 31),
  ]);
  rule('Lüften täglich 8 Uhr', 'Lüften', [DateTime(2026, 12, 29)], 480);
  rule('Post werktags', 'Post', [
    DateTime(2026, 12, 28),
    DateTime(2026, 12, 29),
    DateTime(2026, 12, 30),
    DateTime(2026, 12, 31),
    DateTime(2027),
    DateTime(2027, 1, 4),
  ]);

  test('Zeichen für Liste, Schlagwort, Person und Priorität', () {
    final quick = _read('Brot kaufen +Einkauf #Wochenende !hoch');
    expect(quick.title, 'Brot kaufen');
    expect(quick.list, 'Einkauf');
    expect(quick.tags, ['Wochenende']);
    expect(quick.priority, 3);
    expect(_read('Keller streichen @anna').who, 'Anna');
    expect(_read('Hecke +haus und garten morgen').list, 'Haus und Garten');
    expect(_read('A #b #B #c').tags, ['b', 'c']);
  });

  test('Abgewähltes bleibt im Titel', () {
    final quick = _read('Der Morgen heute lesen', ignored: {'Morgen'});
    expect(quick.title, 'Der Morgen lesen');
    expect(quick.day, DateTime(2026, 12, 28));
    expect(
      _read('Sport jeden Montag', ignored: {'jeden Montag', 'Montag'}).title,
      'Sport jeden Montag',
    );
  });

  group('Wiederholung', () {
    test('verspätet Erledigtes springt in die Zukunft', () {
      const weekly = Rule(Unit.week);
      expect(weekly.next(DateTime(2026, 12, 1), _now), DateTime(2026, 12, 29));
      expect(
        const Rule(Unit.day, every: 3).next(DateTime(2026, 12, 26), _now),
        DateTime(2026, 12, 29),
      );
    });

    test('vorzeitig Erledigtes fällt nicht aus dem Plan', () {
      expect(
        const Rule(Unit.week).next(DateTime(2026, 12, 30), _now),
        DateTime(2027, 1, 6),
      );
    });

    test('ab Erledigung', () {
      const rule = Rule(Unit.day, every: 3, afterDone: true);
      expect(rule.next(DateTime(2026, 12, 1), _now), DateTime(2026, 12, 31));
      expect(
        _read('Filter alle 3 Monate nach dem Erledigen').rule!.afterDone,
        isTrue,
      );
    });

    test('Schaltjahr', () {
      final rule = const Rule(Unit.year).anchored(DateTime(2028, 2, 29));
      final next = rule.next(DateTime(2028, 2, 29), DateTime(2028, 2, 29));
      expect(next, DateTime(2029, 2, 28));
      expect(
        rule.next(DateTime(2031, 2, 28), DateTime(2031, 2, 28)),
        DateTime(2032, 2, 29),
      );
    });

    test('alle zwei Wochen an mehreren Tagen', () {
      const rule = Rule(Unit.week, every: 2, weekdays: {1, 4});
      expect(rule.next(DateTime(2026, 12, 28), _now), DateTime(2026, 12, 31));
      expect(
        rule.next(DateTime(2026, 12, 31), DateTime(2026, 12, 31)),
        DateTime(2027, 1, 11),
      );
    });

    test('lesen, schreiben, benennen', () {
      for (final (rule, label) in const [
        (Rule(Unit.day), 'Jeden Tag'),
        (Rule(Unit.week, weekdays: {1, 3}), 'Jeden Montag und Mittwoch'),
        (Rule(Unit.week, every: 2, weekdays: {5}), 'Alle 2 Wochen am Freitag'),
        (Rule(Unit.month, nth: 2, weekdays: {2}), 'Jeden 2. Dienstag im Monat'),
        (Rule(Unit.month, monthDay: 31), 'Jeden Monat am 31.'),
        (
          Rule(Unit.day, every: 3, afterDone: true),
          'Alle 3 Tage nach dem Erledigen',
        ),
      ]) {
        expect(rule.label, label);
        expect(Rule.of(rule.toJson()), rule);
      }
      expect(Rule.of({'unit': 'stündlich'}), isNull);
      expect(Rule.of({'unit': 'day', 'every': 0})!.every, 1);
      expect(
        Rule.of({
          'unit': 'month',
          'nth': 2,
          'weekdays': [1, 9, 'x', 2],
        })!.nth,
        isNull,
      );
    });
  });
}
