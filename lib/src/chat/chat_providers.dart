import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';

/// Die Chatliste, neueste zuerst.
final roomsProvider = StreamProvider<List<RoomInfo>>((ref) {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return Stream.value(const []);
  return ref.watch(coreProvider).watchRooms();
});

/// Der Verlauf eines Chats, älteste Nachricht zuerst.
final messagesProvider = StreamProvider.autoDispose
    .family<List<MessageInfo>, String>(
      (ref, roomId) => ref.watch(coreProvider).watchMessages(roomId),
    );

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
final recoveryStatusProvider = FutureProvider<RecoveryStatus>((ref) async {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return RecoveryStatus.unknown;
  ref.watch(roomsProvider);
  return ref.watch(coreProvider).recoveryStatus();
});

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
