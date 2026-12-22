import 'dart:typed_data';

import '../rust/api/account.dart' as rust;

export '../rust/api/account.dart'
    show
        AttachmentInfo,
        CallAccessInfo,
        CallKeyInfo,
        CallStateInfo,
        HintInfo,
        IncomingCallInfo,
        LoginResult,
        MessageInfo,
        MessageKind,
        PreviewInfo,
        ReactionInfo,
        RecoveryStatus,
        ReplyInfo,
        RoomInfo,
        SendState,
        SessionInfo;

/// Fehler aus dem Kern mit einem Text für die Anzeige.
class CoreException implements Exception {
  const CoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Schnittstelle zum Kern. Die Oberfläche kennt nur diese Schnittstelle,
/// nicht das Matrix-SDK. Tests ersetzen sie durch eine Attrappe.
abstract interface class MessengerCore {
  Future<rust.LoginResult> login({
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  });

  Future<rust.SessionInfo> restore({
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  });

  Future<void> logout();

  Stream<List<rust.RoomInfo>> watchRooms();

  Stream<List<rust.MessageInfo>> watchMessages(String roomId);

  /// `true` heißt: Anfang des Chats erreicht.
  Future<bool> loadOlder(String roomId);

  Future<void> sendText(String roomId, String text);

  Future<void> sendReply(String roomId, String eventId, String text);

  /// Setzt eine Reaktion oder nimmt die eigene zurück.
  Future<void> toggleReaction(String roomId, String eventId, String key);

  /// Sendet eine Datei. `width` und `height` sind die Bildmaße, falls bekannt.
  Future<void> sendFile(String roomId, String path, {int? width, int? height});

  /// Lädt einen Anhang entschlüsselt, mit `preview` das Vorschaubild.
  Future<Uint8List> attachmentBytes(
    String roomId,
    String eventId, {
    required bool preview,
  });

  Future<void> saveAttachment(String roomId, String eventId, String targetPath);

  /// Hinweise auf neue Nachrichten, die gemeldet werden sollen.
  Stream<rust.HintInfo> watchHints();

  Future<void> markRead(String roomId);

  /// Beginnt den Anruf im Raum oder tritt ihm bei und liefert den Zugang
  /// zum Medienserver.
  Future<rust.CallAccessInfo> joinCall(String roomId);

  Future<void> leaveCall(String roomId);

  /// Wer im Anruf des Raums ist und welche Medienschlüssel angekommen sind.
  Stream<rust.CallStateInfo> watchCall(String roomId);

  /// Meldet sich, wenn jemand anruft.
  Stream<rust.IncomingCallInfo> watchIncomingCalls();

  /// Liefert die Raum-ID des Direktchats.
  Future<String> startDirectChat(String userId);

  Future<void> joinRoom(String roomId);

  Future<void> leaveRoom(String roomId);

  Future<rust.RecoveryStatus> recoveryStatus();

  Future<void> recover(String recoveryKey);
}

/// Umsetzung über den Rust-Kern.
class RustMessengerCore implements MessengerCore {
  const RustMessengerCore();

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (e) {
      throw CoreException(e.toString());
    }
  }

  @override
  Future<rust.LoginResult> login({
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  }) => _guard(
    () => rust.login(
      homeserver: homeserver,
      username: username,
      password: password,
      dataDir: dataDir,
      storePassphrase: storePassphrase,
    ),
  );

  @override
  Future<rust.SessionInfo> restore({
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  }) => _guard(
    () => rust.restore(
      sessionJson: sessionJson,
      dataDir: dataDir,
      storePassphrase: storePassphrase,
    ),
  );

  @override
  Future<void> logout() => _guard(rust.logout);

  @override
  Stream<List<rust.RoomInfo>> watchRooms() => rust.watchRooms();

  @override
  Stream<List<rust.MessageInfo>> watchMessages(String roomId) =>
      rust.watchMessages(roomId: roomId);

  @override
  Future<bool> loadOlder(String roomId) =>
      _guard(() => rust.loadOlder(roomId: roomId));

  @override
  Future<void> sendText(String roomId, String text) =>
      _guard(() => rust.sendText(roomId: roomId, textBody: text));

  @override
  Future<void> sendReply(String roomId, String eventId, String text) => _guard(
    () => rust.sendReply(roomId: roomId, eventId: eventId, textBody: text),
  );

  @override
  Future<void> toggleReaction(String roomId, String eventId, String key) =>
      _guard(
        () => rust.toggleReaction(roomId: roomId, eventId: eventId, key: key),
      );

  @override
  Future<void> sendFile(
    String roomId,
    String path, {
    int? width,
    int? height,
  }) => _guard(
    () =>
        rust.sendFile(roomId: roomId, path: path, width: width, height: height),
  );

  @override
  Future<Uint8List> attachmentBytes(
    String roomId,
    String eventId, {
    required bool preview,
  }) => _guard(
    () => rust.attachmentBytes(
      roomId: roomId,
      eventId: eventId,
      preview: preview,
    ),
  );

  @override
  Future<void> saveAttachment(
    String roomId,
    String eventId,
    String targetPath,
  ) => _guard(
    () => rust.saveAttachment(
      roomId: roomId,
      eventId: eventId,
      targetPath: targetPath,
    ),
  );

  @override
  Stream<rust.HintInfo> watchHints() => rust.watchHints();

  @override
  Future<void> markRead(String roomId) =>
      _guard(() => rust.markRead(roomId: roomId));

  @override
  Future<rust.CallAccessInfo> joinCall(String roomId) =>
      _guard(() => rust.joinCall(roomId: roomId));

  @override
  Future<void> leaveCall(String roomId) =>
      _guard(() => rust.leaveCall(roomId: roomId));

  @override
  Stream<rust.CallStateInfo> watchCall(String roomId) =>
      rust.watchCall(roomId: roomId);

  @override
  Stream<rust.IncomingCallInfo> watchIncomingCalls() =>
      rust.watchIncomingCalls();

  @override
  Future<String> startDirectChat(String userId) =>
      _guard(() => rust.startDirectChat(userId: userId));

  @override
  Future<void> joinRoom(String roomId) =>
      _guard(() => rust.joinRoom(roomId: roomId));

  @override
  Future<void> leaveRoom(String roomId) =>
      _guard(() => rust.leaveRoom(roomId: roomId));

  @override
  Future<rust.RecoveryStatus> recoveryStatus() => _guard(rust.recoveryStatus);

  @override
  Future<void> recover(String recoveryKey) =>
      _guard(() => rust.recover(recoveryKey: recoveryKey));
}
