import 'dart:convert';

import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/market/listing.dart';

const anna = PluginUser(id: '@anna:matrix.test', name: 'Anna');
const bert = PluginUser(id: '@bert:matrix.test', name: 'Bert');

const hameln = PluginPlace(
  postcode: '31785',
  name: 'Hameln',
  country: 'DE',
  lat: 52.104,
  lon: 9.368,
);
const hannover = PluginPlace(
  postcode: '30159',
  name: 'Hannover',
  country: 'DE',
  lat: 52.374,
  lon: 9.738,
);
const muenchen = PluginPlace(
  postcode: '80331',
  name: 'München',
  country: 'DE',
  lat: 48.135,
  lon: 11.571,
);

Listing sample({
  String key = 'aaaaaaaa11111111',
  ListingType type = ListingType.sell,
  String title = 'Schreibtisch',
  String text = '',
  String category = 'home',
  String? part,
  int? cents = 8000,
  PriceKind priceKind = PriceKind.fixed,
  PriceUnit unit = PriceUnit.once,
  int? oldCents,
  bool shipping = false,
  PluginPlace? place = hameln,
  Map<String, Object> attributes = const {},
  ListingState state = ListingState.open,
  Condition? condition,
  DateTime? until,
}) => Listing(
  key: key,
  type: type,
  title: title,
  text: text,
  category: category,
  part: part,
  cents: cents,
  priceKind: priceKind,
  unit: unit,
  oldCents: oldCents,
  shipping: shipping,
  place: place,
  attributes: attributes,
  state: state,
  condition: condition,
  until: until ?? DateTime.utc(2099),
);

PluginCard adCard(
  String id,
  Listing listing, {
  PluginUser sender = bert,
  DateTime? at,
  bool isOwn = false,
  String board = '!markt:matrix.test',
  List<PluginImage> images = const [],
}) => PluginCard(
  id: id,
  roomId: board,
  kind: listingKind,
  data: jsonDecode(jsonEncode(listing.toData())) as Map<String, dynamic>,
  text: listing.title,
  sender: sender,
  at: at ?? DateTime.now().subtract(const Duration(hours: 1)),
  isOwn: isOwn,
  images: images,
);

Ad ad(
  String id,
  Listing listing, {
  PluginUser sender = bert,
  DateTime? at,
  bool isOwn = false,
}) => Ad.of(adCard(id, listing, sender: sender, at: at, isOwn: isOwn))!;

PluginCard chatCard(
  String id,
  PluginUser sender,
  CardDraft draft, {
  bool edited = false,
}) => PluginCard(
  edited: edited,
  id: id,
  roomId: '!gespraech:matrix.test',
  kind: draft.kind,
  data: draft.data,
  text: draft.text,
  sender: sender,
  at: DateTime(2026, 12, 24, 12),
  isOwn: sender.id == anna.id,
);
