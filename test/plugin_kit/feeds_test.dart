import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

class _Store extends CircleStore with ForeignCalendars {
  _Store(super.host);

  @override
  Set<String> get sharedKinds => const {occasionKind};

  @override
  String? announce(PluginCard card) => occasionNews(card);
}

const _ics = PluginService(id: 's1', kind: ServiceKind.ics, name: 'Müllabfuhr');
const _dav = PluginService(id: 's2', kind: ServiceKind.caldav, name: 'Wolke');

String _file(List<String> events) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  for (final event in events) ...['BEGIN:VEVENT', event, 'END:VEVENT'],
  'END:VCALENDAR',
].join('\r\n');

String _day(DateTime day) => dayCode(day).replaceAll('-', '');

ServiceAnswer _text(String text, [int status = 200]) =>
    ServiceAnswer(status, utf8.encode(text));

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

FakePluginHost _host() => roundHost(
  board: testBoard(name: 'Familie Berg', members: 3, canModerate: true),
)..clock = DateTime.now;

Future<_Store> _open(FakePluginHost host) async {
  final store = _Store(host);
  await store.restore();
  await _settle();
  return store;
}

void main() {
  final today = dayOf(DateTime.now());

  group('Übernehmen', () {
    List<IcsOffer> offers(List<String> events, [DateTime? now]) =>
        offersOf(IcsFile.parse(_file(events)), now ?? DateTime(2027, 1, 10, 9));

    test('eine Reihe bleibt eine Reihe, mit ausgelassenen Tagen', () {
      final offer = offers([
        'UID:chor\r\nSUMMARY:Chor\r\nDTSTART:20270105T193000\r\n'
            'DTEND:20270105T210000\r\nRRULE:FREQ=WEEKLY\r\n'
            'EXDATE:20270119T193000',
      ]).single.occasion;
      expect(offer.repeat, Repeat.weekly);
      expect((offer.minutes, offer.length), (19 * 60 + 30, 90));
      expect(offer.days(DateTime(2027, 1, 10), DateTime(2027, 2, 3)), [
        DateTime(2027, 1, 12),
        DateTime(2027, 1, 26),
        DateTime(2027, 2, 2),
      ]);
    });

    test('was sich nicht abbilden lässt, wird zu einzelnen Terminen', () {
      final all = offers([
        'UID:x\r\nSUMMARY:Alle drei Wochen\r\nDTSTART;VALUE=DATE:20270101\r\n'
            'RRULE:FREQ=WEEKLY;INTERVAL=3;COUNT=4',
      ]);
      expect(all.map((o) => o.occasion.day), [
        DateTime(2027, 1, 22),
        DateTime(2027, 2, 12),
        DateTime(2027, 3, 5),
      ]);
      expect(all.every((o) => o.occasion.repeat == Repeat.none), isTrue);
      expect({for (final o in all) o.key}, hasLength(3));
    });

    test('ein verschobener Tag steht einzeln', () {
      final all = offers([
        'UID:chor\r\nSUMMARY:Chor\r\nDTSTART:20270105T193000\r\n'
            'DTEND:20270105T210000\r\nRRULE:FREQ=WEEKLY',
        'UID:chor\r\nSUMMARY:Konzert\r\nRECURRENCE-ID:20270119T193000\r\n'
            'DTSTART:20270121T180000\r\nDTEND:20270121T200000',
      ]);
      expect(all, hasLength(2));
      final series = all.firstWhere((o) => o.occasion.title == 'Chor').occasion;
      expect(series.next(DateTime(2027, 1, 19)), DateTime(2027, 1, 26));
      final moved = all.firstWhere((o) => o.occasion.title == 'Konzert');
      expect(moved.occasion.day, DateTime(2027, 1, 21));
    });

    test('Vergangenes fehlt, mehrere Tage und Mitternacht stimmen', () {
      final all = offers([
        'UID:a\r\nSUMMARY:Alt\r\nDTSTART;VALUE=DATE:20260101',
        'UID:b\r\nSUMMARY:Ferien\r\nDTSTART;VALUE=DATE:20270201\r\n'
            'DTEND;VALUE=DATE:20270206',
        'UID:c\r\nSUMMARY:Feier\r\nDTSTART:20270301T200000\r\n'
            'DTEND:20270302T000000',
      ]);
      expect(all.map((o) => o.occasion.title), ['Ferien', 'Feier']);
      expect(all[0].occasion.last, DateTime(2027, 2, 5));
      expect((all[1].occasion.last, all[1].occasion.length), (null, 240));
    });

    test('die Kennung bleibt beim nächsten Einlesen dieselbe', () {
      const event = 'UID:a\r\nSUMMARY:X\r\nDTSTART;VALUE=DATE:20270201';
      expect(offers([event]).single.key, offers([event]).single.key);
      expect(icsKey('a'), isNot(icsKey('b')));
      // FNV-1a mit 64 Bit, Prüfwert aus der Beschreibung des Verfahrens.
      expect(icsKey('a'), 'ics-af63dc4c8601ec8c');
    });

    test('hinaus und wieder herein ergibt dasselbe', () {
      final now = DateTime(2027, 1, 10, 9);
      final all = [
        for (final (i, repeat) in Repeat.values.indexed)
          Occasion(
            title: repeat.name,
            day: DateTime(2027, 1, 12 + i),
            repeat: repeat,
            minutes: i.isEven ? 18 * 60 : null,
            length: 60,
            place: 'Haus; Hof, links',
            note: 'geheim',
          ),
      ];
      final text = writeIcs('Familie', [
        for (final draft in draftsOf([
          for (final o in all)
            Shared(testCard(occasionKind, o.toData()), o.title, o, now),
        ]))
          draft,
      ], now: now);
      expect(text, isNot(contains('geheim')));
      final back = {
        for (final offer in offersOf(IcsFile.parse(text), now))
          offer.occasion.title: offer.occasion,
      };
      for (final o in all) {
        final other = back[o.title]!;
        expect(other.repeat, o.repeat, reason: o.title);
        expect(other.minutes, o.minutes, reason: o.title);
        expect(other.place, o.place);
        expect(
          other.days(now, DateTime(2028, 12, 31)),
          o.days(now, DateTime(2028, 12, 31)),
          reason: o.title,
        );
      }
    });
  });

  group('Abo', () {
    test('steht neben den eigenen und verschwindet mit dem Dienst', () async {
      final host = _host()
        ..serviceList = [_ics]
        ..answer = (_) async => _text(
          _file([
            'UID:t\r\nSUMMARY:Restmüll\r\n'
                'DTSTART;VALUE=DATE:${_day(addDays(today, 3))}\r\n'
                'RRULE:FREQ=WEEKLY;INTERVAL=2',
          ]),
        );
      final store = await _open(host);
      expect(
        host.requests,
        isEmpty,
        reason: 'erst, wenn der Bereich offen ist',
      );
      store.opened();
      await _settle();
      expect(store.feeds.single.error, isNull);
      final next = store.on(addDays(today, 3)).single;
      expect((next.title, next.source), ('Restmüll', 'Müllabfuhr'));
      expect(host.cardsIn[boardId] ?? const [], isEmpty);

      store.opened();
      await _settle();
      expect(host.requests, hasLength(1), reason: 'noch frisch');

      // Nach einem Neustart ohne Netz steht es noch da.
      final again = await _open(host);
      expect(again.on(addDays(today, 3)).single.title, 'Restmüll');
      again.dispose();

      host
        ..serviceList = []
        ..changed();
      await _settle();
      expect(store.feeds, isEmpty);
      expect(store.on(addDays(today, 3)), isEmpty);
      expect(await host.read('feeds'), isNull);
      store.dispose();
    });

    test('vor dem Trennen vom Gerät nehmen', () async {
      final host = _host()
        ..serviceList = [_ics]
        ..answer = (_) async => _text(
          _file(['UID:t\r\nSUMMARY:X\r\nDTSTART;VALUE=DATE:${_day(today)}']),
        );
      final store = await _open(host);
      await store.readFeed(store.feeds.single);
      expect('${host.stored['feeds']}', contains('X'));
      await store.forgetFeed(_ics.id);
      expect(store.on(today), isEmpty);
      expect(await host.read('feeds'), isEmpty);
      store.dispose();
    });

    test('ein Fehler lässt den alten Stand stehen', () async {
      var body = _file([
        'UID:t\r\nSUMMARY:Biomüll\r\n'
            'DTSTART;VALUE=DATE:${_day(addDays(today, 1))}',
      ]);
      var status = 200;
      final host = _host()
        ..serviceList = [_ics]
        ..answer = (_) async => _text(body, status);
      final store = await _open(host);
      await store.readFeed(store.feeds.single);
      status = 500;
      await store.readFeed(store.feeds.single);
      expect(store.feeds.single.error, contains('500'));
      (status, body) = (200, '<html>Anmelden</html>');
      await store.readFeed(store.feeds.single);
      expect(store.feeds.single.error, isNotNull);
      expect(store.on(addDays(today, 1)).single.title, 'Biomüll');
      store.dispose();
    });

    test('ein großer Kalender bleibt schnell und begrenzt', () async {
      final host = _host()
        ..serviceList = [_ics]
        ..answer = (_) async => _text(
          _file([
            for (var i = 0; i < 3000; i++)
              'UID:$i\r\nSUMMARY:Termin $i\r\n'
                  'DTSTART;VALUE=DATE:${_day(addDays(today, i % 300))}\r\n'
                  'RRULE:FREQ=DAILY',
          ]),
        );
      final store = await _open(host);
      final watch = Stopwatch()..start();
      await store.readFeed(store.feeds.single);
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
      expect(store.feeds.single.count, 1000);
      expect(store.feeds.single.hints, isNotEmpty);
      store.dispose();
    });
  });

  group('CalDAV', () {
    String multi(String inner) =>
        '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" '
        'xmlns:cal="urn:ietf:params:xml:ns:caldav">$inner</d:multistatus>';
    String response(String href, String prop) =>
        '<d:response><d:href>$href</d:href><d:propstat><d:prop>$prop</d:prop>'
        '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';

    Future<ServiceAnswer> serve(ServiceRequest request) async {
      final body = utf8.decode(request.body ?? const []);
      final text = switch ((request.method, request.path)) {
        ('PROPFIND', '') => response(
          '/dav/',
          '<d:current-user-principal><d:href>/dav/principals/anna/</d:href>'
              '</d:current-user-principal>',
        ),
        ('PROPFIND', '/dav/principals/anna/') => response(
          '/dav/principals/anna/',
          '<cal:calendar-home-set><d:href>https://wolke.test/dav/calendars/'
              'anna/</d:href></cal:calendar-home-set>',
        ),
        ('PROPFIND', '/dav/calendars/anna/') => [
          response(
            '/dav/calendars/anna/',
            '<d:resourcetype><d:collection/></d:resourcetype>',
          ),
          for (final (id, name, kind) in [
            ('work', 'Arbeit &amp; mehr', 'VEVENT'),
            ('todo', 'Aufgaben', 'VTODO'),
          ])
            response(
              '/dav/calendars/anna/$id/',
              '<d:displayname>$name</d:displayname><d:resourcetype>'
                  '<d:collection/><cal:calendar/></d:resourcetype>'
                  '<cal:supported-calendar-component-set>'
                  '<cal:comp name="$kind"/>'
                  '</cal:supported-calendar-component-set>',
            ),
        ].join(),
        ('REPORT', '/dav/calendars/anna/work/')
            when body.contains('time-range') =>
          [
            response(
              '/dav/calendars/anna/work/1.ics',
              '<cal:calendar-data><![CDATA[${_file(['UID:1\r\nSUMMARY:Schicht\r\nDTSTART;VALUE=DATE:${_day(addDays(today, 2))}'])}]]></cal:calendar-data>',
            ),
            response(
              '/dav/calendars/anna/work/2.ics',
              '<cal:calendar-data>kaputt</cal:calendar-data>',
            ),
          ].join(),
        _ => null,
      };
      return text == null ? _text('', 404) : _text(multi(text), 207);
    }

    test('findet, wählt und liest Kalender', () async {
      final host = _host()
        ..serviceList = [_dav]
        ..answer = serve;
      final store = await _open(host);
      final feed = store.feeds.single;
      store.opened();
      await _settle();
      expect(host.requests, isEmpty, reason: 'noch nichts gewählt');
      final all = await store.calendarsOf(feed);
      expect(all.map((c) => c.name), ['Arbeit & mehr']);
      await store.chooseCalendars(feed, all);
      expect(feed.error, isNull);
      expect(feed.hints, ['Einzelne Termine waren nicht lesbar.']);
      expect(store.on(addDays(today, 2)).single.title, 'Schicht');
      expect(
        {for (final (_, r) in host.requests) r.method},
        {'PROPFIND', 'REPORT'},
      );
      await store.chooseCalendars(feed, const []);
      expect(store.on(addDays(today, 2)), isEmpty);
      store.dispose();
    });

    test('ein geleerter Kalender ist kein Fehler', () async {
      var empty = false;
      final host = _host()
        ..serviceList = [_dav]
        ..answer = (request) async => empty && request.method == 'REPORT'
            ? _text(multi(''), 207)
            : serve(request);
      final store = await _open(host);
      final feed = store.feeds.single;
      await store.chooseCalendars(feed, await store.calendarsOf(feed));
      expect(feed.count, 1);
      empty = true;
      await store.readFeed(feed);
      expect((feed.error, feed.count), (null, 0));
      expect(feed.hints, isEmpty);
      store.dispose();
    });

    test('große Antworten nebenher, übergroße gar nicht', () async {
      var count = 2000;
      final host = _host()
        ..serviceList = [_dav]
        ..answer = (request) async => request.method != 'REPORT'
            ? serve(request)
            : _text(
                multi(
                  [
                    for (var i = 0; i < count; i++)
                      response(
                        '/$i.ics',
                        '<cal:calendar-data>${_file(['UID:$i\r\nSUMMARY:T$i\r\nDTSTART;VALUE=DATE:${_day(addDays(today, i % 300))}'])}</cal:calendar-data>',
                      ),
                  ].join(),
                ),
                207,
              );
      final store = await _open(host);
      final feed = store.feeds.single;
      final one = await store.calendarsOf(feed);
      await store.chooseCalendars(feed, one);
      expect((feed.error, feed.count), (null, 1000));
      count = 40000;
      await store.readFeed(feed);
      expect(feed.error, CalDav.tooLarge);
      expect(feed.count, 1000, reason: 'der alte Stand bleibt');
      // Einzeln klein genug, zusammen nicht.
      count = 20000;
      await store.chooseCalendars(feed, [
        for (var i = 0; i < 5; i++) one.single,
      ]);
      expect(feed.error, CalDav.tooLarge);
      store.dispose();
    });

    test('böse Antworten', () {
      for (final xml in [
        '<!DOCTYPE x [<!ENTITY a "aaaa">]><x>&a;</x>',
        '<a><b></a></b>',
        '<a',
        '<a>' * 100,
        '<a b="',
      ]) {
        expect(() => DavNode.parse(xml), throwsFormatException, reason: xml);
      }
      final node = DavNode.parse(
        '<x a="1>2">&#65;&#x110000;&lt;&unbekannt;</x>',
      );
      expect(node.first('x')!.text, 'A<&unbekannt;');
      expect(node.first('x')!.attribute('a'), '1>2');
    });
  });
}
