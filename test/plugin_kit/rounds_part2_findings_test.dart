import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

class _Files extends FakePluginHost {
  final files = <String>[];
  @override
  Future<String?> saveFile(String name, List<int> bytes) async {
    files.add(utf8.decode(bytes));
    return '/x/$name';
  }
}

void main() {
  late _Files h;
  late RoundStore s;
  Future<void> start(Round r) async {
    h = _Files()
      ..clock = DateTime.now
      ..joined = [testBoard()]
      ..membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
        PluginMember(user: cem),
      ];
    s = RoundStore(h, fits: (_, _) => true);
    await settle();
    await s.offer(boardId, r, text: 'x', spot: 'Lindenstraße 5');
    await settle();
  }

  Future<void> join(PluginUser u) async {
    h.signalList = [
      testSignal('ask', {'round': s.mine.single.key}, from: u),
    ];
    h.changed();
    await settle();
    await s.accept(s.requests.single);
    await settle();
  }

  Meet meet() => Meet.latest(h.cardsIn[h.chatList.single.id]!, anna.id)!.$2;

  test(
    'J wer nach der Verlegung zusagt, wird nicht nach ihr gefragt',
    () async {
      await start(testRound(start: soon(8)));
      await join(bert);
      await s.change(s.mine.single, testRound(start: soon(9)), text: 'x');
      await settle();
      expect(meet().isMove, isTrue);
      expect(meet().movedFor(bert.id, null), isNotNull);
      await s.change(
        s.mine.single,
        testRound(start: soon(9)),
        text: 'x',
        spot: 'Neu',
      );
      await settle();
      expect(meet().isMove, isFalse, reason: 'nur der Treffpunkt ist neu');
      expect(meet().movedFor(bert.id, null), isNotNull);
      await join(cem);
      expect(meet().isMove, isFalse);
      expect(meet().movedFor(cem.id, null), isNull);
      expect(meet().movedFor(bert.id, null), isNotNull);
    },
  );
  test('K Kalender: keine fremden Zeilen, IDs oder Adresse', () async {
    await start(
      testRound(title: 'Essen\r\nATTENDEE:mailto:x@y.z; a,b', start: soon(8)),
    );
    await join(bert);
    final r = s.mine.single;
    await s.saveCalendar(r, fileName: 'a.ics');
    final f = h.files.single;
    expect(RegExp(r'^ATTENDEE', multiLine: true).hasMatch(f), isFalse);
    for (final no in ['matrix.test', 'Linden', r.key, 'Bert', 'LOCATION']) {
      expect(f, isNot(contains(no)));
    }
    expect(f, contains(RegExp(r'DTSTART:\d{8}T\d{6}Z')));
  });
  test('L Kalender: Regelmäßiges behält die Uhrzeit', () async {
    await start(testRound(days: {3}));
    await s.saveCalendar(s.mine.single, fileName: 'a.ics');
    final uids = RegExp('UID:(.*)').allMatches(h.files.single).map((m) => m[1]);
    expect(uids.toSet().length, uids.length);
    expect(uids.length, inInclusiveRange(3, 10));
  });
  test('M neutraler Name', () async {
    await start(testRound(title: 'Geheimes Thema', start: soon(8)));
    await join(bert);
    expect(h.chatList.single.name, isNot(contains('Geheim')));
    expect(jsonEncode(h.chatList.single.about), isNot(contains('Geheim')));
  });
}
