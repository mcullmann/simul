import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/meeting/meeting_dialog.dart';
import 'package:messenger/src/meeting/meeting_time.dart';

import 'support/fakes.dart';

const team = '!team:matrix.test';

MeetingInfo meeting(
  DateTime start, {
  String title = 'Wochenrunde',
  int minutes = 30,
  Repeat repeat = Repeat.never,
}) => MeetingInfo(
  title: title,
  startMs: BigInt.from(start.millisecondsSinceEpoch),
  minutes: minutes,
  repeat: repeat,
  note: '',
);

PlannedMeetingInfo planned(
  String id,
  MeetingInfo meeting, {
  String roomId = team,
  bool declined = false,
}) => PlannedMeetingInfo(
  roomId: roomId,
  eventId: '\$$id',
  meeting: meeting,
  declined: declined,
);

/// Dienstag, 29. Dezember 2026, 14:20 Uhr.
final now = DateTime(2026, 12, 29, 14, 20);

FakeCore teamCore() => FakeCore()
  ..rooms = [room(team, 'Team', direct: false)]
  ..messages[team] = [message('1', 'Moin')];

Future<TestApp> start(
  WidgetTester tester,
  FakeCore core, {
  DateTime Function()? clock,
}) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
  clock: clock ?? () => now,
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Zeiten', () {
    test('der laufende Termin zählt bis zu seinem Ende', () {
      final m = meeting(DateTime(2026, 12, 29, 14));
      expect(nextStart(m, now), DateTime(2026, 12, 29, 14));
      expect(nextStart(m, DateTime(2026, 12, 29, 14, 30)), isNull);
    });

    test('Wiederholungen behalten die Uhrzeit', () {
      final first = DateTime(2026, 3, 3, 19);
      final weekly = meeting(first, repeat: Repeat.weekly);
      expect(nextStart(weekly, now), DateTime(2026, 12, 29, 19));
      expect(
        nextStart(weekly, DateTime(2026, 12, 29, 19, 29)),
        DateTime(2026, 12, 29, 19),
      );
      expect(
        nextStart(weekly, DateTime(2026, 12, 29, 19, 30)),
        DateTime(2027, 1, 5, 19),
      );
      final daily = meeting(first, repeat: Repeat.daily);
      expect(nextStart(daily, now), DateTime(2026, 12, 29, 19));
      // Vor dem ersten Termin gilt der erste.
      expect(nextStart(daily, DateTime(2026)), first);
    });

    test('Uhrzeiten in den üblichen Schreibweisen', () {
      expect(parseTime('9'), (hour: 9, minute: 0));
      expect(parseTime(' 9:05 Uhr'), (hour: 9, minute: 5));
      expect(parseTime('19.30'), (hour: 19, minute: 30));
      expect(parseTime('1930'), (hour: 19, minute: 30));
      for (final bad in ['', '24:00', '9:60', 'neun', '-3']) {
        expect(parseTime(bad), isNull, reason: bad);
      }
    });
  });

  testWidgets('planen: Vorschlag, Prüfung, Karte im Chat', (tester) async {
    final core = teamCore();
    await start(tester, core);
    await tap(tester, 'room-$team');
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-meeting');
    expect(find.text('15:00'), findsOneWidget);
    expect(find.text('Dienstag, 29. Dezember'), findsOneWidget);

    await tap(tester, 'meeting-submit');
    expect(find.text('Der Titel fehlt'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('meeting-title')), 'Planung');
    await tester.enterText(find.byKey(const Key('meeting-time')), '9:30');
    await tap(tester, 'meeting-submit');
    expect(find.text('Der Beginn liegt in der Vergangenheit'), findsOneWidget);
    await tap(tester, 'meeting-day-next');
    await tap(tester, 'meeting-submit');

    expect(find.byKey(const Key('meeting-submit')), findsNothing);
    final sent = core.messages[team]!.last.meeting!;
    expect(
      sent.startMs.toInt(),
      DateTime(2026, 12, 30, 9, 30).millisecondsSinceEpoch,
    );
    expect(
      core.plannedWhen,
      startsWith('Mittwoch, 30. Dezember 2026, 09:30 Uhr (UTC'),
    );
    expect(
      find.text('Mittwoch, 30. Dezember, 09:30 bis 10:00 Uhr'),
      findsOneWidget,
    );
    // Bis dahin ist es noch lange hin.
    expect(find.byKey(const Key('meeting-join-termin')), findsNothing);
  });

  testWidgets('zusagen, umentscheiden, beitreten', (tester) async {
    final core = teamCore()
      ..messages[team] = [
        message(
          't',
          'Besprechung: Wochenrunde',
          kind: MessageKind.meeting,
          meeting: meeting(DateTime(2026, 12, 29, 14, 25)),
        ),
      ];
    await start(tester, core);
    await tap(tester, 'room-$team');
    List<String> mine() => [
      for (final r in core.messages[team]!.single.reactions)
        if (r.mine) r.key,
    ];
    await tap(tester, 'meeting-yes-t');
    expect(mine(), ['✅']);
    expect(find.text('Komme · 1'), findsOneWidget);
    // Unter der Karte steht die Antwort nicht noch einmal.
    expect(find.byKey(const Key('reaction-t-✅')), findsNothing);
    await tap(tester, 'meeting-no-t');
    expect(mine(), ['❌']);

    await tap(tester, 'meeting-join-t');
    expect(core.joinedCalls, [team]);
  });

  testWidgets('Termine: Übersicht führt zur Nachricht', (tester) async {
    final core = teamCore()
      ..planned = [
        planned('alt', meeting(DateTime(2026, 12, 28, 9), title: 'Gestern')),
        planned('2', meeting(DateTime(2026, 12, 30, 9), title: 'Morgen')),
        planned(
          '1',
          meeting(
            DateTime(2026, 12, 1, 16),
            title: 'Runde',
            repeat: Repeat.weekly,
          ),
          declined: true,
        ),
      ];
    await start(tester, core);
    await tap(tester, 'main-menu');
    await tap(tester, 'agenda-button');
    expect(find.text('Gestern'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Runde')).dy,
      lessThan(tester.getTopLeft(find.text('Morgen')).dy),
    );
    expect(find.text('Team · Jede Woche · ohne dich'), findsOneWidget);
    await tap(tester, r'agenda-$1');
    expect(find.byKey(const Key('message-focused')), findsOneWidget);
  });

  testWidgets('erinnert einmal, zehn Minuten vorher', (tester) async {
    var time = DateTime(2026, 12, 29, 14, 45);
    final at = DateTime(2026, 12, 29, 15);
    final core = teamCore()
      ..rooms = [
        room(team, 'Team', direct: false),
        room('!still:m', 'Still', direct: false, notify: Notify.nothing),
      ]
      ..planned = [
        planned('a', meeting(at, title: 'Mit Erinnerung')),
        planned('b', meeting(at, title: 'Abgesagt'), declined: true),
        planned('c', meeting(at, title: 'Stumm'), roomId: '!still:m'),
      ];
    final app = await start(tester, core, clock: () => time);
    await tester.pump(const Duration(seconds: 31));
    expect(app.notifier.shown, isEmpty);

    time = DateTime(2026, 12, 29, 14, 50);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 31));
    }
    expect(app.notifier.shown, [
      (team, 'Mit Erinnerung', 'Beginnt um 15:00 Uhr in Team'),
    ]);
  });
}
