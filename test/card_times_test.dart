import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/card_times.dart';

void main() {
  final now = DateTime(2026, 12, 26, 12);
  final future = DateTime(2090);
  DateTime ago(int hours) => now.subtract(Duration(hours: hours));

  PluginCard card(String id, DateTime at, {bool own = false}) => PluginCard(
    id: id,
    roomId: '!t',
    kind: 'offer',
    data: const {'a': 1},
    text: 'Text',
    sender: const PluginUser(id: '@bert:b.test', name: 'Bert'),
    at: at,
    isOwn: own,
    edited: true,
  );
  List<DateTime> times(List<PluginCard> cards, [DateTime? clock]) => [
    for (final card in withPlausibleTimes(cards, clock ?? now)) card.at,
  ];

  test('Eine Karte aus der Zukunft ist nicht jünger als ihre Nachfolgerin', () {
    final found = withPlausibleTimes([
      card('a', ago(9)),
      card('b', future),
      card('c', future),
      card('d', ago(5)),
      card('e', ago(1)),
    ], now);
    expect([for (final c in found) c.id], ['a', 'b', 'c', 'd', 'e']);
    for (var i = 1; i < found.length; i++) {
      expect(found[i].at.isAfter(found[i - 1].at), isTrue, reason: '$i');
    }
    expect(
      ago(5).difference(found[1].at),
      lessThan(const Duration(seconds: 1)),
    );
    expect(found[1].text, 'Text');
    expect(found[1].edited, isTrue);
    expect(found[1].data, {'a': 1});
  });

  test('Steht nichts danach, gilt die Gegenwart', () {
    expect(times([card('a', future)]).single.isAfter(now), isFalse);
  });

  test('Glaubhafte Zeiten bleiben, auch bei leicht falscher Uhr', () {
    final cards = [
      card('a', ago(3)),
      card('b', DateTime(1970)),
      card('c', ago(2)),
      card('d', now.add(const Duration(minutes: 2))),
    ];
    expect(times(cards), [for (final c in cards) c.at]);
  });

  test('Eigene Karten bleiben, wenn die Uhr dieses Geräts nachgeht', () {
    expect(times([card('a', now, own: true)], DateTime(1970)), [now]);
  });
}
