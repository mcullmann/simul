import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/kit/ical.dart';

String _file(String body, {String zones = ''}) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n$zones$body\r\nEND:VCALENDAR\r\n';

String _event(String lines) =>
    'BEGIN:VEVENT\r\nUID:a\r\nSUMMARY:Probe\r\n$lines\r\nEND:VEVENT';

IcsFile _read(String lines, {String zones = ''}) =>
    IcsFile.parse(_file(_event(lines), zones: zones));

List<DateTime> _starts(IcsFile file, DateTime from, DateTime to) => [
  for (final hit in file.between(from, to)) hit.start,
];

/// Berlin um diese Uhrzeit, in der Zeit dieses Geräts.
DateTime _utc(int y, int m, int d, int h, [int min = 0]) {
  final t = DateTime.utc(y, m, d, h, min).toLocal();
  return DateTime(t.year, t.month, t.day, t.hour, t.minute);
}

const _newYork = '''
BEGIN:VTIMEZONE\r
TZID:Ostküste\r
BEGIN:DAYLIGHT\r
TZOFFSETFROM:-0500\r
TZOFFSETTO:-0400\r
DTSTART:20070311T020000\r
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=2SU\r
END:DAYLIGHT\r
BEGIN:STANDARD\r
TZOFFSETFROM:-0400\r
TZOFFSETTO:-0500\r
DTSTART:20071104T020000\r
RRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU\r
END:STANDARD\r
END:VTIMEZONE\r
''';

void main() {
  group('Zeiten', () {
    test('Berlin im Sommer und im Winter', () {
      final file = _read(
        'DTSTART;TZID=Europe/Berlin:20270326T190000\r\n'
        'DTEND;TZID=Europe/Berlin:20270326T203000\r\n'
        'RRULE:FREQ=WEEKLY;COUNT=2',
      );
      expect(_starts(file, DateTime(2027, 3), DateTime(2027, 5)), [
        _utc(2027, 3, 26, 18),
        _utc(2027, 4, 2, 17),
      ]);
      expect(file.events.single.length, const Duration(minutes: 90));
      expect(file.hints, isEmpty);
    });

    test('eine Zone, die die Datei beschreibt', () {
      final file = _read(
        'DTSTART;TZID=Ostküste:20270313T120000\r\nRRULE:FREQ=DAILY;COUNT=2',
        zones: _newYork,
      );
      expect(_starts(file, DateTime(2027, 3), DateTime(2027, 4)), [
        _utc(2027, 3, 13, 17),
        _utc(2027, 3, 14, 16),
      ]);
      final winter = _read(
        'DTSTART;TZID=Ostküste:20271108T120000',
        zones: _newYork,
      );
      expect(winter.events.single.start, _utc(2027, 11, 8, 17));
    });

    test('UTC, ohne Zone und unbekannte Zone', () {
      expect(
        _read('DTSTART:20270101T120000Z').events.single.start,
        _utc(2027, 1, 1, 12),
      );
      expect(
        _read('DTSTART:20270101T120000').events.single.start,
        DateTime(2027, 1, 1, 12),
      );
      final odd = _read('DTSTART;TZID=Mars/Olympus:20270101T120000');
      expect(odd.events.single.start, DateTime(2027, 1, 1, 12));
      expect(odd.hints.single, contains('Mars/Olympus'));
    });

    test('ganztägig, das Ende zählt nicht mit', () {
      final file = _read(
        'DTSTART;VALUE=DATE:20270701\r\nDTEND;VALUE=DATE:20270704',
      );
      expect(file.events.single.allDay, isTrue);
      expect(file.events.single.end, DateTime(2027, 7, 4));
      expect(
        file.between(DateTime(2027, 7, 3), DateTime(2027, 7, 3)),
        hasLength(1),
      );
      expect(file.between(DateTime(2027, 7, 4), DateTime(2027, 7, 4)), isEmpty);
    });
  });

  group('Wiederholungen', () {
    List<int> days(String rule, {String start = '20270104', int months = 1}) =>
        [
          for (final d in _starts(
            _read('DTSTART:${start}T100000\r\nRRULE:$rule'),
            DateTime(2027),
            DateTime(2027, 1 + months, 0),
          ))
            d.month * 100 + d.day,
        ];

    test('mehrere Wochentage, alle zwei Wochen', () {
      expect(days('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE'), [
        104, 106, 118, 120, //
      ]);
    });

    test('der zweite Dienstag, der letzte Freitag, der letzte Tag', () {
      expect(days('FREQ=MONTHLY;BYDAY=2TU', months: 3), [112, 209, 309]);
      expect(days('FREQ=MONTHLY;BYDAY=-1FR', months: 2), [129, 226]);
      expect(days('FREQ=MONTHLY;BYMONTHDAY=-1', months: 2), [131, 228]);
      expect(
        days(
          'FREQ=MONTHLY;BYMONTHDAY=28,29,30,31;BYSETPOS=-1',
          start: '20270131',
          months: 3,
        ),
        [131, 228, 331],
      );
    });

    test('den 31. gibt es nicht jeden Monat', () {
      expect(days('FREQ=MONTHLY', start: '20270131', months: 4), [131, 331]);
    });

    test('UNTIL zählt mit, COUNT zählt ab dem Anfang', () {
      expect(days('FREQ=DAILY;UNTIL=20270106'), [104, 105, 106]);
      final file = _read(
        'DTSTART:20200101T100000\r\nRRULE:FREQ=YEARLY;COUNT=8',
      );
      expect(_starts(file, DateTime(2026), DateTime(2030)), [
        DateTime(2026, 1, 1, 10),
        DateTime(2027, 1, 1, 10),
      ]);
    });

    test('ausgefallen, zusätzlich, verschoben und abgesagt', () {
      final file = IcsFile.parse(
        _file(
          '${_event('DTSTART:20270104T100000\r\nRRULE:FREQ=WEEKLY;COUNT=5\r\n'
          'EXDATE:20270111T100000\r\nRDATE:20270105T100000')}\r\n'
          '${_event('DTSTART:20270119T150000\r\n'
          'RECURRENCE-ID:20270118T100000')}\r\n'
          '${_event('DTSTART:20270125T100000\r\nSTATUS:CANCELLED\r\n'
          'RECURRENCE-ID:20270125T100000')}',
        ),
      );
      expect(_starts(file, DateTime(2027), DateTime(2027, 3)), [
        DateTime(2027, 1, 4, 10),
        DateTime(2027, 1, 5, 10),
        DateTime(2027, 1, 19, 15),
        DateTime(2027, 2, 1, 10),
      ]);
    });

    test('Unverstandenes wird genannt, nicht geraten', () {
      final file = _read('DTSTART:20270104T100000\r\nRRULE:FREQ=HOURLY');
      expect(_starts(file, DateTime(2027), DateTime(2028)), hasLength(1));
      expect(file.hints.single, contains('Probe'));
    });

    test('jeder Zeitraum liefert denselben Ausschnitt', () {
      for (final rule in [
        'FREQ=DAILY;INTERVAL=3',
        'FREQ=WEEKLY;INTERVAL=3;BYDAY=SU,MO;WKST=SU',
        'FREQ=MONTHLY;INTERVAL=2;BYDAY=1MO,-1SU',
        'FREQ=YEARLY;BYMONTH=2,3;BYMONTHDAY=29,1',
      ]) {
        final file = _read('DTSTART:20200229T100000\r\nRRULE:$rule');
        final all = _starts(file, DateTime(2020), DateTime(2030));
        for (var i = 0; i < 120; i++) {
          final from = DateTime(2024, 1, 1 + 3 * i);
          final to = DateTime(2024, 4, 1 + 3 * i);
          expect(_starts(file, from, to), [
            for (final d in all)
              if (!d.isBefore(from) &&
                  d.isBefore(DateTime(to.year, to.month, to.day + 1)))
                d,
          ], reason: '$rule $from');
        }
      }
    });
  });

  group('Fremdes', () {
    test('ist kein Kalender oder zu groß', () {
      expect(() => IcsFile.parse('<html>'), throwsFormatException);
      expect(
        () => IcsFile.parse('a' * (IcsFile.maxLength + 1)),
        throwsFormatException,
      );
      expect(
        () => IcsFile.parse('BEGIN:VCALENDAR\n${'BEGIN:X\n' * 100}'),
        throwsFormatException,
      );
    });

    test('Kaputtes fehlt, der Rest bleibt', () {
      final file = IcsFile.parse(
        _file(
          '${_event('DTSTART:20271341T100000')}\r\n'
          '${_event('DTSTART:20270104T100000\r\nLOCATION:Halle\\, Nord')}',
        ),
      );
      expect(file.events.single.place, 'Halle, Nord');
      expect(file.hints, hasLength(1));
    });

    test('viel zu häufige Wiederholungen bleiben schnell', () {
      final file = IcsFile.parse(
        _file(
          [
            for (var i = 0; i < 300; i++)
              _event('DTSTART:19000101T100000\r\nRRULE:FREQ=DAILY'),
          ].join('\r\n'),
        ),
      );
      final watch = Stopwatch()..start();
      expect(file.between(DateTime(2027), DateTime(2028)), hasLength(2000));
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  test('von sehr vielen Terminen bleiben genau die frühesten', () {
    final file = IcsFile.parse(
      _file(
        [
          for (var i = 0; i < 40; i++)
            _event(
              'DTSTART:202701${28 - i % 19}T1${i % 10}0000\r\nRRULE:FREQ=DAILY',
            ),
        ].join('\r\n'),
      ),
    );
    List<DateTime> starts(int max) => [
      for (final hit in file.between(
        DateTime(2027),
        DateTime(2027, 12, 31),
        max: max,
      ))
        hit.start,
    ];
    final all = starts(100000);
    expect(all.length, greaterThan(13000));
    for (final max in [1, 50, 700]) {
      expect(starts(max), all.take(max));
    }
  });

  group('Dateien, die aufhalten sollen', () {
    void quick(String body, {String zones = ''}) {
      final watch = Stopwatch()..start();
      final file = IcsFile.parse(_file(body, zones: zones));
      for (var month = 1; month <= 12; month++) {
        file.between(DateTime(2027, month), DateTime(2027, month + 1, 0));
      }
      // Großzügig, weil Testrechner langsam sind.
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      expect(file.hints, isNotEmpty);
    }

    test('eine Zone mit täglicher Umstellung', () {
      quick(
        [
          for (var i = 0; i < 20; i++)
            _event('DTSTART;TZID=X:20200101T100000\r\nRRULE:FREQ=DAILY'),
        ].join('\r\n'),
        zones:
            'BEGIN:VTIMEZONE\r\nTZID:X\r\n'
            '${'BEGIN:STANDARD\r\nDTSTART:19700101T000000\r\n'
                    'TZOFFSETFROM:+0100\r\nTZOFFSETTO:+0200\r\n'
                    'RRULE:FREQ=DAILY\r\nEND:STANDARD\r\n' * 200}'
            'END:VTIMEZONE\r\n',
      );
    });

    test('Zählungen, die nie enden', () {
      quick(
        [
          for (var i = 0; i < 2000; i++)
            _event(
              'DTSTART:19000101T100000\r\n'
              'RRULE:FREQ=MONTHLY;BYMONTHDAY=31;BYMONTH=2;COUNT=9',
            ),
        ].join('\r\n'),
      );
    });
  });

  test('Eine Zone mit vielen einzelnen Umstellungen', () {
    final file = _read(
      'DTSTART;TZID=Ort:20270801T120000',
      zones:
          'BEGIN:VTIMEZONE\r\nTZID:Ort\r\n'
          '${[
            for (var y = 1980; y < 2030; y++) ...['BEGIN:DAYLIGHT\r\nDTSTART:${y}0401T020000\r\n'
                'TZOFFSETFROM:+0300\r\nTZOFFSETTO:+0400\r\nEND:DAYLIGHT\r\n', 'BEGIN:STANDARD\r\nDTSTART:${y}1001T030000\r\n'
                'TZOFFSETFROM:+0400\r\nTZOFFSETTO:+0300\r\nEND:STANDARD\r\n'],
          ].join()}'
          'END:VTIMEZONE\r\n',
    );
    expect(file.hints, isEmpty);
    expect(file.events.single.start, _utc(2027, 8, 1, 8));
  });

  test('Schreiben und wieder lesen', () {
    final text = writeIcs('Chor; Klangwerk', [
      IcsDraft(
        uid: 'e1',
        title: 'Probe, laut 🎶 ${'ä' * 60}',
        start: DateTime(2027, 1, 5, 19, 30),
        end: DateTime(2027, 1, 5, 21),
        place: 'Haus\\Hof',
        note: 'Zeile 1\nZeile 2\r\nBEGIN:VEVENT',
        rule: 'FREQ=WEEKLY',
        without: [DateTime(2027, 1, 12, 19, 30)],
      ),
      IcsDraft(
        uid: 'e2',
        title: 'Fahrt',
        start: DateTime(2027, 2, 1),
        end: DateTime(2027, 2, 3),
        allDay: true,
      ),
    ], now: DateTime.utc(2027));
    for (final line in text.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    final file = IcsFile.parse(text);
    expect(file.name, 'Chor; Klangwerk');
    expect(file.events, hasLength(2));
    expect(file.events.first.title, 'Probe, laut 🎶 ${'ä' * 60}');
    expect(file.events.first.place, 'Haus\\Hof');
    expect(file.events.first.note, 'Zeile 1\nZeile 2\nBEGIN:VEVENT');
    expect(_starts(file, DateTime(2027), DateTime(2027, 1, 20)), [
      DateTime(2027, 1, 5, 19, 30),
      DateTime(2027, 1, 19, 19, 30),
    ]);
    expect(file.events.last.end, DateTime(2027, 2, 3));
  });
}
