import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../plugin/area_accounts.dart';

/// Was ein Konto an Räumen meldet, ungefiltert.
final accountRoomsProvider = StreamProvider.family<List<RoomInfo>, String?>((
  ref,
  account,
) {
  if (!ref.watch(accountsProvider.select((a) => a.contains(account)))) {
    return Stream.value(const []);
  }
  return ref.watch(coreProvider).watchRooms(area: account);
});

/// Alle Räume, auch die der Plugins. Nur für Stellen, die beides trennen.
///
/// Hat ein Bereich ein eigenes Konto, kommen seine Räume nur von dort. Was das
/// private Konto früher in diesem Bereich hatte, ruht solange.
final allRoomsProvider = Provider<AsyncValue<List<RoomInfo>>>((ref) {
  final own = ref.watch(ownAccountAreasProvider);
  final sides = [
    for (final account in ref.watch(accountsProvider))
      if (account != null)
        for (final room
            in ref.watch(accountRoomsProvider(account)).value ??
                const <RoomInfo>[])
          if (room.area?.area == account) room,
  ];
  return ref
      .watch(accountRoomsProvider(null))
      .whenData(
        (rooms) => [
          for (final room in rooms)
            if (!own.contains(room.area?.area)) room,
          ...sides,
        ],
      );
});

/// Die Chatliste, neueste zuerst. Räume von Plugins kommen darin nicht vor.
final roomsProvider = Provider<AsyncValue<List<RoomInfo>>>(
  (ref) => ref
      .watch(allRoomsProvider)
      .whenData(
        (all) => [
          for (final room in all)
            if (room.area == null) room,
        ],
      ),
);

/// Ein bestimmter Raum, privat oder der eines Plugins.
final roomProvider = Provider.autoDispose.family<RoomInfo?, String>(
  (ref, id) => ref.watch(
    allRoomsProvider.select(
      (rooms) => rooms.value?.where((r) => r.id == id).firstOrNull,
    ),
  ),
);

/// Der Verlauf eines Chats, älteste Nachricht zuerst.
final messagesProvider = StreamProvider.autoDispose
    .family<List<MessageInfo>, String>(
      (ref, roomId) => ref.watch(coreProvider).watchMessages(roomId),
    );

/// Wer im Raum ist, das eigene Konto zuerst.
final membersProvider = FutureProvider.autoDispose
    .family<List<MemberInfo>, String>((ref, roomId) {
      ref.watch(sessionProvider);
      return ref.watch(coreProvider).roomMembers(roomId);
    });

/// Matrix-IDs derer, die in einem Chat gerade schreiben.
final typingProvider = StreamProvider.autoDispose.family<List<String>, String>(
  (ref, roomId) => ref.watch(coreProvider).watchTyping(roomId),
);

/// Die angehefteten Nachrichten eines Chats, älteste zuerst. Lädt neu, wenn
/// jemand etwas anheftet oder löst.
final pinnedProvider = FutureProvider.autoDispose
    .family<List<MessageInfo>, String>((ref, roomId) async {
      final ids = ref.watch(
        roomProvider(roomId).select((room) => room?.pinned.join(' ')),
      );
      if (ids == null || ids.isEmpty) return const [];
      return ref.watch(coreProvider).pinnedMessages(roomId);
    });

/// Gefundene Nachrichten. Wartet kurz, damit nicht jeder Buchstabe sucht.
final messageSearchProvider = FutureProvider.autoDispose
    .family<List<SearchHitInfo>, String>((ref, query) async {
      ref.watch(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!ref.mounted) return const [];
      return ref.read(coreProvider).searchMessages(query);
    });

/// Ob dieses Gerät den Sicherheitsschlüssel braucht. Wird mit jeder neuen
/// Fassung der Chatliste neu abgefragt.
/// Mit einem Bereich gilt es für dessen eigenes Konto.
final accountRecoveryProvider = FutureProvider.family<RecoveryStatus, String?>((
  ref,
  area,
) async {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return RecoveryStatus.unknown;
  ref.watch(accountRoomsProvider(area));
  return ref.watch(coreProvider).recoveryStatus(area: area);
});

final recoveryStatusProvider = accountRecoveryProvider(null);

/// Schlüssel für einen geladenen Anhang.
typedef AttachmentRef = ({String roomId, String eventId, bool preview});

/// Entschlüsselte Bytes eines Anhangs. Vorschaubilder bleiben im Speicher,
/// solange das Konto angemeldet ist; volle Bilder nur, solange sie offen sind.
final attachmentProvider = FutureProvider.autoDispose
    .family<Uint8List, AttachmentRef>((ref, key) async {
      ref.watch(sessionProvider);
      final bytes = await ref
          .watch(coreProvider)
          .attachmentBytes(key.roomId, key.eventId, preview: key.preview);
      if (key.preview) ref.keepAlive();
      return bytes;
    });
