import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../meeting/meetings.dart';

/// Jemand, dem man die Tür öffnen kann: Es gibt schon einen Chat zu zweit.
typedef DoorPerson = ({
  String userId,
  String name,
  String? picture,
  String roomId,
});

final doorPeopleProvider = Provider.autoDispose<List<DoorPerson>>((ref) {
  final seen = <String>{};
  return [
    for (final room in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
      if (room.peer case final peer?
          when room.isDirect && !room.isInvite && seen.add(peer))
        (userId: peer, name: room.name, picture: room.picture, roomId: room.id),
  ];
});

final _doorsProvider = StreamProvider<DoorsInfo>((ref) {
  if (ref.watch(sessionProvider).value == null) return const Stream.empty();
  return ref.watch(coreProvider).watchDoors();
});

DateTime _time(BigInt ms) => DateTime.fromMillisecondsSinceEpoch(ms.toInt());

/// Eine offene Tür und wer dahinter wartet.
typedef OpenDoor = ({DoorPerson person, DateTime until, String note});

/// Wer gerade gern redet, nach Namen geordnet.
final openDoorsProvider = Provider.autoDispose<List<OpenDoor>>((ref) {
  final people = {for (final p in ref.watch(doorPeopleProvider)) p.userId: p};
  final now = ref.watch(nowProvider);
  return [
    for (final door
        in ref.watch(_doorsProvider).value?.others ?? const <DoorInfo>[])
      if (people[door.userId] case final person?
          when _time(door.untilMs).isAfter(now))
        (person: person, until: _time(door.untilMs), note: door.note),
  ]..sort((a, b) => a.person.name.compareTo(b.person.name));
});

/// Die eigene Tür, solange sie offen ist.
final ownDoorProvider = Provider.autoDispose<OwnDoorInfo?>((ref) {
  final own = ref.watch(_doorsProvider).value?.own;
  final now = ref.watch(nowProvider);
  return own != null && _time(own.untilMs).isAfter(now) ? own : null;
});

DateTime doorEnd(OwnDoorInfo door) => _time(door.untilMs);

/// Schließt die eigene Tür, sobald man telefoniert: Der Nächste stünde sonst vor
/// einem besetzten Anschluss.
final doorCallProvider = Provider<void>((ref) {
  ref.watch(_doorsProvider);
  ref.listen(callProvider.select((call) => call != null), (_, talking) {
    if (!talking || ref.read(ownDoorProvider) == null) return;
    unawaited(
      ref
          .read(coreProvider)
          .closeDoor()
          // Schließt sich sonst zur vereinbarten Zeit.
          .then<void>((_) {}, onError: (_) {}),
    );
  });
});
