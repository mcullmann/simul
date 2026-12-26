import 'dart:convert';

import 'package:messenger/src/plugin/api.dart';

const anna = PluginUser(id: '@anna:matrix.test', name: 'Anna');
const bert = PluginUser(id: '@bert:matrix.test', name: 'Bert');
const cem = PluginUser(id: '@cem:matrix.test', name: 'Cem');

const boardId = '!tafel:matrix.test';

PluginBoard testBoard({
  String id = boardId,
  String name = 'Lindenstraße',
  int members = 12,
  BoardAccess access = BoardAccess.closed,
  bool canModerate = false,
  bool isFounder = false,
  String? kind,
  bool joined = true,
  List<BoardRequest> requests = const [],
  Map<String, dynamic> data = const {'v': 1},
}) => PluginBoard(
  id: id,
  name: name,
  members: members,
  access: access,
  canModerate: canModerate,
  isFounder: isFounder,
  kind: kind,
  joined: joined,
  requests: requests,
  data: data,
);

/// Eine Karte, wie sie vom Server käme.
PluginCard testCard(
  String kind,
  Map<String, dynamic> data, {
  String? id,
  String key = 'k1',
  PluginUser sender = bert,
  DateTime? at,
  String room = boardId,
  List<PluginImage> images = const [],
  bool pending = false,
  bool edited = false,
}) => PluginCard(
  pending: pending,
  id: id ?? '\$$kind-${sender.name}-$key',
  roomId: room,
  kind: kind,
  data: jsonDecode(
    jsonEncode({'v': 1, 'key': key, ...data}),
  ) as Map<String, dynamic>,
  text: '',
  sender: sender,
  at: at ?? DateTime.now().subtract(const Duration(minutes: 10)),
  isOwn: sender.id == anna.id,
  images: images,
  edited: edited,
);
