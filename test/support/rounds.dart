import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';

import 'fake_plugin_host.dart';
import 'people.dart';

const hameln = PluginPlace(
  postcode: '31785',
  name: 'Hameln',
  country: 'DE',
  lat: 52.10,
  lon: 9.36,
);
const hannover = PluginPlace(
  postcode: '30159',
  name: 'Hannover',
  country: 'DE',
  lat: 52.37,
  lon: 9.74,
);
const munich = PluginPlace(
  postcode: '80331',
  name: 'München',
  country: 'DE',
  lat: 48.14,
  lon: 11.57,
);

/// In zwei Tagen um 19 Uhr.
DateTime soon([int days = 2, int hour = 19]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days, hour);
}

Round testRound({
  String title = 'Zusammen kochen',
  String topic = 'food',
  DateTime? start,
  int seats = 4,
  int taken = 0,
  Set<int> days = const {},
  PluginPlace? place = hameln,
  String text = '',
  Map<String, dynamic> more = const {},
}) => Round(
  title: title,
  topic: topic,
  start: start ?? soon(),
  seats: seats,
  taken: taken,
  days: days,
  until: days.isEmpty ? null : DateTime.now().add(const Duration(days: 30)),
  place: place,
  text: text,
  more: more,
);

PluginCard roundCardOf(
  Round round, {
  PluginUser sender = bert,
  String key = 'r1',
  List<PluginImage> images = const [],
}) => testCard(
  roundKind,
  round.toData(),
  sender: sender,
  key: key,
  images: images,
);

PluginSignal testSignal(
  String kind,
  Map<String, dynamic> data, {
  PluginUser from = bert,
}) => PluginSignal(
  id: '$kind-${from.name}-${data['round']}',
  from: from.id,
  kind: kind,
  data: data,
  at: DateTime.now().subtract(const Duration(minutes: 3)),
);

FakePluginHost roundHost({PluginBoard? board}) => FakePluginHost()
  ..clock = DateTime.now
  ..joined = [board ?? testBoard(name: 'Hameln und Umgebung')]
  ..membersIn[board?.id ?? boardId] = const [
    PluginMember(user: anna, isOwn: true),
    PluginMember(user: bert),
    PluginMember(user: cem),
  ];

/// Bis Ablage, Tafeln und Karten angekommen sind.
Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
