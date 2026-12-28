import 'dart:typed_data';

import '../rust/api/account.dart' as rust;
import '../rust/api/area.dart' as rust;
import '../rust/api/emergency.dart' as rust;
import '../rust/api/forum.dart' as rust;
import '../rust/api/payment.dart' as rust;
import '../rust/api/people.dart' as rust;
import '../rust/api/together.dart' as rust;
import 'picked_file.dart';

export '../rust/api/account.dart'
    show
        AttachmentInfo,
        CallAccessInfo,
        CallKeyInfo,
        CallReactionInfo,
        CallStateInfo,
        ChannelGroupInfo,
        CallerInfo,
        ChannelInfo,
        ClipboardItemInfo,
        CommunityInfo,
        Connection,
        HintInfo,
        IncomingCallInfo,
        LoginResult,
        HelperListInfo,
        LocationInfo,
        HelperTaskInfo,
        MeetingInfo,
        MentionInfo,
        MessageInfo,
        MessageKind,
        Notify,
        PollAnswerInfo,
        PlannedMeetingInfo,
        PollInfo,
        PreviewInfo,
        ReactionInfo,
        RecoveryStatus,
        Repeat,
        ReplyInfo,
        RoomInfo,
        SearchHitInfo,
        SendState,
        ScheduledInfo,
        SessionInfo,
        SharedFileInfo,
        StatusInfo;
export '../rust/api/area.dart'
    show
        AreaChatInfo,
        AreaRoomInfo,
        BoardAccessInfo,
        BoardInfo,
        CardImageInfo,
        CardInfo,
        NewBoardInfo,
        PlaceInfo,
        SignalInfo,
        WaitingInfo;
export '../rust/api/emergency.dart'
    show
        EmergencyInfo,
        EmergencySetup,
        EmergencyStatusInfo,
        EmergencyWay,
        EmergencyWayInfo,
        EmergencyWayState,
        ReadinessInfo,
        Urgency;
export '../rust/api/forum.dart'
    show
        ForumInfo,
        FoundForumInfo,
        PostInfo,
        PublicForumInfo,
        SavedInfo,
        VoteKind;
export '../rust/api/payment.dart'
    show
        LedgerEntryInfo,
        LedgerInfo,
        LedgerPersonInfo,
        LedgerTransferInfo,
        MemberInfo,
        PayeeTrust,
        PaymentInfo,
        PaymentKind,
        PaymentLinkInfo,
        PaymentProfileInfo,
        PaymentShareInfo,
        PaymentState,
        PaymentTransferInfo;

export '../rust/api/people.dart'
    show PeopleInfo, PersonInfo, Presence, ProfileInfo, Role;
export '../rust/api/together.dart'
    show
        DoorInfo,
        DoorsInfo,
        LetterInfo,
        MoveInfo,
        MovesInfo,
        OwnDoorInfo,
        TogetherInfo;

/// Fehler aus dem Kern mit einem Text für die Anzeige.
class CoreException implements Exception {
  const CoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Kennung der Unterhaltung, die mit der Nachricht [eventId] beginnt. Der Kern
/// nimmt sie überall, wo es um Nachrichten geht, anstelle der Raum-Kennung.
String threadChat(String roomId, String eventId) => '$roomId|$eventId';

/// Der Raum, in dem ein Chat oder eine Unterhaltung steht.
String roomOf(String chat) => chat.split('|').first;

/// Schnittstelle zum Kern. Die Oberfläche kennt nur diese Schnittstelle,
/// nicht das Matrix-SDK. Tests ersetzen sie durch eine Attrappe.
abstract interface class MessengerCore {
  Future<rust.LoginResult> login({
    String? area,
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  });

  Future<rust.SessionInfo> restore({
    String? area,
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  });

  /// Mit [area] das eigene Konto dieses Bereichs, sonst das private. So auch
  /// bei allen anderen Aufrufen, die einen Bereich nehmen.
  Future<void> logout({String? area});

  /// Der Bereich hat ein eigenes Konto. Bis es läuft, scheitert dort alles,
  /// statt über das private zu gehen.
  Future<void> reserveAreaAccount(String area);

  /// Beendet das eigene Konto eines Bereichs, bis [restore] es wieder holt.
  Future<void> suspendAreaAccount(String area);

  Stream<List<rust.RoomInfo>> watchRooms({String? area});

  Stream<List<rust.MessageInfo>> watchMessages(String roomId);

  /// `true` heißt: Anfang des Chats erreicht.
  Future<bool> loadOlder(String roomId);

  /// [mentions] sind Personen, die im Text als `@name` stehen.
  Future<void> sendText(
    String roomId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  });

  Future<void> sendReply(
    String roomId,
    String eventId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  });

  /// Ersetzt den Text einer eigenen Nachricht.
  Future<void> editText(
    String roomId,
    String eventId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  });

  /// Löscht eine Nachricht für alle.
  Future<void> deleteMessage(String roomId, String eventId);

  /// Sucht in den Nachrichten, die dieses Gerät geladen hat.
  Future<List<rust.SearchHitInfo>> searchMessages(String query);

  /// Setzt eine Reaktion oder nimmt die eigene zurück.
  Future<void> toggleReaction(String roomId, String eventId, String key);

  /// Sendet eine Datei, auf Wunsch mit [caption] darunter. Danach wird sie
  /// nicht mehr gebraucht.
  Future<void> sendFile(
    String roomId,
    PickedFile file, {
    String? caption,
    String? replyTo,
  });

  /// Sendet ein Bild als Sticker, [body] beschreibt es in Worten. Danach wird
  /// die Datei nicht mehr gebraucht.
  Future<void> sendSticker(
    String roomId,
    String path,
    String body, {
    int? width,
    int? height,
  });

  /// Sendet die Aufnahme unter [path] als Sprachnachricht. [waveform] ist der
  /// Lautstärkeverlauf mit Werten von 0 bis 100. Danach wird die Datei nicht
  /// mehr gebraucht.
  Future<void> sendVoice(
    String roomId,
    String path, {
    required Duration duration,
    required List<int> waveform,
    String? replyTo,
  });

  /// Lädt einen Anhang entschlüsselt, mit `preview` das Vorschaubild.
  Future<Uint8List> attachmentBytes(
    String roomId,
    String eventId, {
    required bool preview,
  });

  Future<void> saveAttachment(String roomId, String eventId, String targetPath);

  /// Hinweise auf neue Nachrichten, die gemeldet werden sollen.
  Stream<rust.HintInfo> watchHints({String? area});

  /// Markiert den Chat als gelesen. Nur mit [tell] erfahren es die anderen.
  Future<void> markRead(String roomId, {bool tell = true});

  /// Heftet eine Nachricht für alle an oder löst sie wieder.
  Future<void> setPinned(String roomId, String eventId, bool pinned);

  /// Die angehefteten Nachrichten, älteste zuerst.
  Future<List<rust.MessageInfo>> pinnedMessages(String roomId);

  /// Merkt einen Text vor. Er bleibt bis dahin auf diesem Gerät.
  Future<void> scheduleText(
    String chat,
    String text,
    DateTime at, {
    List<rust.MentionInfo> mentions = const [],
  });

  Future<List<rust.ScheduledInfo>> scheduledTexts();

  Future<void> cancelScheduled(BigInt id);

  /// Schickt ab, was bis [nowMs] hinaus soll, und liefert die Anzahl.
  Future<int> sendScheduled(BigInt nowMs);

  /// Bilder und Dateien eines Chats, die dieses Gerät kennt, neueste zuerst.
  Future<List<rust.SharedFileInfo>> sharedFiles(String roomId);

  /// Stellt eine Besprechung in den Chat. [when] ist die Zeit in Worten, für
  /// Clients, die Besprechungen nicht kennen.
  Future<void> planMeeting(
    String roomId,
    rust.MeetingInfo meeting,
    String when,
  );

  /// Alle Besprechungen, die dieses Gerät kennt, auch vergangene.
  Future<List<rust.PlannedMeetingInfo>> meetings();

  /// Stellt eine Helferliste in den Chat. Eingetragen wird sich mit einer
  /// Reaktion.
  /// Stellt einen Standort in den Chat oder in die Unterhaltung.
  Future<void> sendLocation(String roomId, rust.LocationInfo place);

  Future<void> sendHelperList(String roomId, rust.HelperListInfo list);

  /// Legt ein Forum an, wo auch ein Kanal stehen könnte, und liefert seine
  /// Raum-ID. Ist es verschlüsselt, kann niemand lesen, was vor seinem Beitritt
  /// geschrieben wurde.
  Future<String> createForum(
    String communityId,
    String groupId,
    String name, {
    required bool encrypted,
  });

  /// Stellt einen Beitrag ins Forum, auf Wunsch mit einem Bild oder Video.
  Future<void> sendPost(String roomId, rust.PostInfo post, {PickedFile? media});

  /// Ersetzt Titel, Text und Link eines eigenen Beitrags.
  Future<void> editPost(String roomId, String eventId, rust.PostInfo post);

  /// Stimmt über einen Beitrag oder Kommentar ab. Jeder hat eine Stimme.
  Future<void> voteMessage(String chat, String eventId, rust.VoteKind vote);

  /// Wie ein Forum eingerichtet ist und was das eigene Konto dort darf, frisch
  /// vom Server.
  Future<rust.ForumInfo> forum(String roomId);

  /// Ändert Beschreibung, Themen und Regeln eines Forums.
  Future<void> setUpForum(
    String roomId, {
    required String about,
    required List<String> topics,
    required List<String> rules,
  });

  /// Sperrt die Kommentare unter einem Beitrag oder gibt sie wieder frei.
  Future<void> lockPost(String roomId, String eventId, bool locked);

  /// Meldet eine Nachricht denen, die den eigenen Server betreiben.
  Future<void> reportMessage(String roomId, String eventId, String reason);

  /// Merkt einen Beitrag oder Kommentar für später oder vergisst ihn.
  Future<void> savePost(String roomId, String eventId, bool saved);

  /// Die Kennungen von allem, was gemerkt ist.
  Future<List<String>> savedIds();

  /// Alles Gemerkte mit Titel, das zuletzt Gemerkte zuerst.
  Future<List<rust.SavedInfo>> savedPosts();

  /// Legt ein unverschlüsseltes Forum an, das jeder finden, lesen und betreten
  /// kann.
  Future<rust.PublicForumInfo> createPublicForum(String name, String about);

  /// Sucht öffentliche Foren im Verzeichnis von [server], sonst in dem des
  /// eigenen. [query] darf auch die Adresse eines Forums sein.
  Future<List<rust.FoundForumInfo>> findForums(String query, {String? server});

  /// Tritt einem Forum bei, das [server] genannt hat.
  Future<void> joinPublicForum(String roomId, {String? server});

  /// Der Status eines Kontos, zum Beispiel „Urlaub“, falls es einen hat.
  Future<rust.StatusInfo?> status(String userId);

  /// Setzt den eigenen Status, beide Felder leer entfernen ihn.
  Future<void> setStatus(String emoji, String text);

  /// Stellt eine Umfrage mit zwei bis zwanzig Antworten. Mit [hidden] sind die
  /// Stimmen erst am Ende zu sehen.
  Future<void> createPoll(
    String roomId,
    String question,
    List<String> answers, {
    bool multiple = false,
    bool hidden = false,
  });

  /// Stimmt ab. [answers] ersetzt die vorige Auswahl.
  Future<void> vote(String roomId, String eventId, List<String> answers);

  /// Beendet eine eigene Umfrage.
  Future<void> endPoll(String roomId, String eventId);

  /// Schickt den Inhalt einer Nachricht in den Chat [target].
  Future<void> forward(String roomId, String eventId, String target);

  /// Worüber der Chat benachrichtigt, auf allen eigenen Geräten.
  Future<void> setNotify(String roomId, rust.Notify notify);

  Future<void> setFavourite(String roomId, bool favourite);

  /// Merkt den Chat als ungelesen vor, bis [markRead].
  Future<void> markUnread(String roomId);

  /// Der angefangene Text eines Chats. Er bleibt auf diesem Gerät.
  Future<String?> draft(String roomId);

  Future<void> setDraft(String roomId, String text);

  /// Sagt den anderen, ob man gerade schreibt.
  Future<void> setTyping(String roomId, bool typing);

  /// Matrix-IDs derer, die in diesem Chat gerade schreiben.
  Stream<List<String>> watchTyping(String roomId);

  /// Beginnt den Anruf im Raum oder tritt ihm bei und liefert den Zugang
  /// zum Medienserver.
  Future<rust.CallAccessInfo> joinCall(String roomId);

  Future<void> leaveCall(String roomId);

  /// Hebt oder senkt die eigene Hand im laufenden Anruf.
  Future<void> setCallHand(String roomId, bool raised);

  /// Zeigt allen im Anruf kurz ein Emoji.
  Future<void> sendCallReaction(String roomId, String emoji);

  /// Die kurzen Reaktionen im Anruf, auch die eigenen.
  Stream<rust.CallReactionInfo> watchCallReactions(String roomId);

  /// Wer im Anruf des Raums ist und welche Medienschlüssel angekommen sind.
  Stream<rust.CallStateInfo> watchCall(String roomId);

  /// Meldet sich, wenn jemand anruft.
  Stream<rust.IncomingCallInfo> watchIncomingCalls({String? area});

  /// Schickt Text an die anderen bestätigten Geräte des Kontos und liefert die
  /// Namen derer, die ihn übernommen haben.
  Future<List<String>> shareClipboard(String text);

  /// Ob dieses Gerät Text von anderen eigenen Geräten annimmt. Anfangs nicht.
  Future<void> acceptClipboard(bool accept);

  Stream<rust.ClipboardItemInfo> watchClipboard();

  /// Liefert die Raum-ID des Direktchats.
  Future<String> startDirectChat(String userId);

  Future<void> joinRoom(String roomId);

  Future<void> leaveRoom(String roomId);

  /// Einladungen in Communities, danach die betretenen.
  Stream<List<rust.CommunityInfo>> watchCommunities();

  /// Die Kanäle einer Community. Die erste Gruppe gehört zu keiner Kategorie.
  Stream<List<rust.ChannelGroupInfo>> watchChannels(String communityId);

  Future<void> joinChannel(String communityId, String channelId);

  /// Legt eine private Community an und liefert ihre ID.
  Future<String> createCommunity(String name);

  Future<String> createCategory(String communityId, String name);

  /// Legt einen Kanal an. [groupId] ist die Community oder eine Kategorie.
  Future<String> createChannel(String communityId, String groupId, String name);

  /// Legt einen Sprachkanal an, wo auch ein Kanal stehen könnte.
  Future<String> createVoiceChannel(
    String communityId,
    String groupId,
    String name,
  );

  Future<void> invite(String roomId, String userId);

  /// Verlässt eine Community mit allen ihren Kanälen.
  Future<void> leaveCommunity(String communityId);

  /// Wer im Raum ist, das eigene Konto zuerst.
  Future<List<rust.MemberInfo>> roomMembers(String roomId);

  /// Mitglieder, Eingeladene und Gesperrte, und was man hier darf.
  Future<rust.PeopleInfo> people(String roomId);
  Future<void> setRole(String roomId, String userId, rust.Role role);

  /// Entfernt jemanden, er kann wieder eingeladen werden.
  Future<void> removeMember(String roomId, String userId);

  /// Entfernt jemanden und lässt ihn nicht wieder herein.
  Future<void> banMember(String roomId, String userId);
  Future<void> unbanMember(String roomId, String userId);

  /// Legt eine verschlüsselte Gruppe an und liefert ihre Raum-ID.
  Future<String> createGroup(String name, List<String> invite);
  Future<void> renameRoom(String roomId, String name);

  /// Nach wie vielen Millisekunden Nachrichten verschwinden, `null` für nie.
  Future<void> setVanishing(String roomId, int? lifetimeMs);

  /// Löscht eigene abgelaufene Nachrichten beim Server.
  Future<int> sweepVanished();

  /// `null` entfernt das Bild.
  Future<void> setRoomPicture(String roomId, String? path);

  Future<rust.ProfileInfo> ownProfile({String? area});
  Future<void> setDisplayName(String name, {String? area});

  /// `null` entfernt das Bild.
  Future<void> setOwnPicture(String? path, {String? area});

  /// Ein Profil- oder Raumbild in klein.
  Future<Uint8List> picture(String url);

  /// Von Blockierten erscheint nichts mehr. Gilt für das ganze Konto.
  Future<void> setBlocked(String userId, bool blocked, {String? area});
  Future<List<String>> blockedUsers({String? area});

  /// Die eigenen Angaben, um Geld zu empfangen. Sie bleiben auf dem Gerät.
  Future<rust.PaymentProfileInfo> paymentProfile();

  Future<void> setPaymentProfile(rust.PaymentProfileInfo profile);

  /// Bittet [to] um Geld. Beträge sind immer Cent. Mit [inLedger] gleicht die
  /// Zahlung die Gruppenkasse aus.
  Future<void> requestPayment(
    String roomId,
    String to,
    int cents,
    String purpose, {
    bool inLedger = false,
  });

  /// Meldet eine Anfrage als bezahlt. Das kann nur, wer zahlen soll.
  Future<void> markPaid(String roomId, String eventId);

  /// Bestätigt, dass das Geld zu einer eigenen Anfrage da ist.
  Future<void> confirmPayment(String roomId, String eventId);

  /// Ob schon einmal Geld an dieselbe Bankverbindung ging.
  Future<rust.PayeeTrust> payeeTrust(String roomId, String eventId);

  /// Trägt eine eigene Ausgabe in die Gruppenkasse ein, zu gleichen Teilen.
  Future<void> addExpense(
    String roomId,
    int cents,
    String purpose,
    List<String> users,
  );

  /// Trägt ein, dass [from] seine Schulden bezahlt hat, zum Beispiel bar.
  Future<void> settleDebt(String roomId, String from, int cents);

  Future<rust.LedgerInfo> ledger(String roomId);

  Future<rust.RecoveryStatus> recoveryStatus({String? area});

  Future<void> recover(String recoveryKey, {String? area});

  /// Richtet den Sicherheitsschlüssel des privaten Kontos ein und liefert ihn.
  /// Er kommt nur dieses eine Mal und wird nirgends gespeichert.
  Future<String> setUpRecovery();

  /// Wie es um die Verbindung zum Server steht, bei jeder Änderung neu.
  Stream<rust.Connection> watchConnection();

  /// Versucht noch einmal, die Nachricht mit der Kennung [id] zu senden.
  Future<void> resendMessage(String roomId, String id);

  /// Verwirft eine eigene Nachricht, die noch nicht hinausging.
  Future<void> discardMessage(String roomId, String id);

  /// Legt eine Tafel für den Bereich [area] an. [about] ist JSON.
  Future<rust.NewBoardInfo> createBoard({
    required String area,
    String? kind,
    required rust.BoardAccessInfo access,
    required String name,
    required String topic,
    required String about,
  });

  /// Sucht Tafeln im Verzeichnis von [server], sonst in dem des eigenen.
  Future<List<rust.BoardInfo>> findBoards(
    String area,
    String query, {
    String? server,
    String? kind,
  });

  /// Betritt eine gefundene Tafel oder nimmt die Einladung an.
  Future<void> joinBoard(String area, String roomId, {String? server});

  /// Bittet um Einlass auf eine Tafel, bei der die Aufsicht entscheidet.
  Future<void> askToJoin(
    String area,
    String roomId, {
    String? server,
    required String reason,
  });

  /// Lässt auf eine verschlüsselte Tafel nur noch, wer angefragt hat.
  Future<void> requireRequest(String roomId);

  /// Lässt in eine geschlossene Tafel oder Gruppe nur noch die Aufsicht einladen.
  Future<void> restrictInvites(String roomId);

  /// Beginnt ein Gespräch in einem Bereich oder liefert das vorhandene mit
  /// derselben Person und denselben Angaben.
  Future<rust.AreaChatInfo> startAreaChat(
    String area,
    String userId,
    String about,
  );

  /// Legt in einem Bereich ein Gespräch für mehrere an und lädt ein.
  Future<String> createAreaGroup(
    String area,
    String name,
    String about,
    List<String> invite, {
    required bool membersInvite,
  });

  /// Lädt ein Bild für eine Karte hoch, ohne Aufnahmeort und andere Angaben.
  Future<rust.CardImageInfo> uploadCardImage(
    String roomId,
    Uint8List bytes, {
    int? width,
    int? height,
  });

  /// Das Bild einer Karte.
  Future<Uint8List> cardImage(
    String area,
    String source, {
    required bool preview,
  });

  /// Lädt eine Aufnahme verschlüsselt hoch und liefert, wo sie liegt.
  Future<String> uploadCardSound(String roomId, Uint8List bytes);

  /// Die Aufnahme einer Karte.
  Future<Uint8List> cardSound(String area, String source);

  /// Stellt eine Karte in einen Raum. [text] lesen Clients ohne das Plugin.
  Future<void> postCard(String roomId, rust.CardInfo card, String text);

  /// Ersetzt eine eigene Karte.
  Future<void> editCard(
    String roomId,
    String eventId,
    rust.CardInfo card,
    String text,
  );

  /// Schickt einer Person ein verschlüsseltes Zeichen.
  Future<void> sendSignal(String area, String userId, String kind, String data);

  /// Die Zeichen eines Bereichs, älteste zuerst, bei jeder Änderung neu.
  Stream<List<rust.SignalInfo>> watchSignals(String area);

  Future<void> forgetSignal(String area, String id);

  /// Was ein Plugin auf diesem Gerät abgelegt hat, als JSON.
  Future<String?> areaValue(String area, String key);

  Future<void> setAreaValue(String area, String key, String? value);

  /// Orte zu einem Namen oder einer Postleitzahl. Sucht nur auf dem Gerät.
  Future<List<rust.PlaceInfo>> places(String query);

  /// Stellt eine gemeinsame Karte in den Chat. [fallback] lesen Clients, die
  /// sie nicht kennen; bei versiegelten darf er den Inhalt nicht verraten.
  Future<void> startTogether(
    String roomId,
    rust.TogetherInfo card,
    String fallback,
  );

  /// Eine Karte mit dem Inhalt, der jetzt sichtbar sein darf.
  Future<rust.TogetherInfo> together(String roomId, String eventId);

  /// Fügt einer Karte einen Zug hinzu und liefert seine Kennung. Mit [note]
  /// bekommen [notify] eine Meldung.
  Future<String> sendMove(
    String roomId,
    String eventId,
    String data, {
    List<String> notify = const [],
    String note = '',
  });

  /// Alle Züge einer Karte, bei jeder Änderung neu.
  Stream<rust.MovesInfo> watchMoves(String roomId, String eventId);

  /// Alle Briefe und Zeitkapseln, die dieses Gerät kennt. Was zuerst aufgeht,
  /// zuerst.
  Future<List<rust.LetterInfo>> letters();

  /// Öffnet die eigene Tür für [users] und liefert, wer davon mit keinem Gerät
  /// erreichbar war.
  Future<List<String>> openDoor(
    List<String> users,
    DateTime until,
    String note,
  );

  Future<void> closeDoor();

  /// Die eigene Tür und die der anderen, bei jeder Änderung neu.
  Stream<rust.DoorsInfo> watchDoors();

  /// Schaltet den Notfall-Betrieb und seine Wege ein oder aus.
  Future<void> configureEmergency(rust.EmergencySetup setup);

  /// Der Zustand des Notfall-Betriebs, bei jeder Änderung neu.
  Stream<rust.EmergencyStatusInfo> watchEmergency();

  /// Sendet ein Lebenszeichen oder einen Hilferuf, über alle Wege.
  Future<void> sendUrgent(String roomId, String text, rust.Urgency urgency);

  /// Schreibt die Pakete dieses Geräts in eine Datei und liefert ihre Zahl.
  Future<int> exportPackets(String path);

  /// Liest eine solche Datei und liefert, wie viele Pakete neu waren.
  Future<int> importPackets(String path);

  /// Eigene Pakete, die noch nicht alle haben, als Text. Das neueste zuerst.
  Future<List<String>> waitingPackets();

  /// Liest Pakete aus einem Text und liefert, wie viele neu waren.
  Future<int> importPacketText(String text);

  /// Die Texte aller QR-Codes in einem Bild aus Helligkeitswerten.
  Future<List<String>> readQrCodes(int width, int height, Uint8List luma);

  /// Gleicht über eine Bluetooth-Verbindung ab. Der Strom liefert, was zu
  /// senden ist, und endet mit der Verbindung.
  Stream<Uint8List> runEmergencyLink(int id);

  /// Gibt weiter, was über die Verbindung ankam.
  Future<void> feedEmergencyLink(int id, Uint8List frame);

  void closeEmergencyLink(int id);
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
    String? area,
    required String homeserver,
    required String username,
    required String password,
    required String dataDir,
    required String storePassphrase,
  }) => _guard(
    () => rust.login(
      area: area,
      homeserver: homeserver,
      username: username,
      password: password,
      dataDir: dataDir,
      storePassphrase: storePassphrase,
    ),
  );

  @override
  Future<rust.SessionInfo> restore({
    String? area,
    required String sessionJson,
    required String dataDir,
    required String storePassphrase,
  }) => _guard(
    () => rust.restore(
      area: area,
      sessionJson: sessionJson,
      dataDir: dataDir,
      storePassphrase: storePassphrase,
    ),
  );

  @override
  Future<void> logout({String? area}) => _guard(() => rust.logout(area: area));

  @override
  Future<void> reserveAreaAccount(String area) =>
      _guard(() => rust.reserveAreaAccount(area: area, reserved: true));

  @override
  Future<void> suspendAreaAccount(String area) =>
      _guard(() => rust.suspend(area: area));

  @override
  Stream<List<rust.RoomInfo>> watchRooms({String? area}) =>
      rust.watchRooms(area: area);

  @override
  Stream<List<rust.MessageInfo>> watchMessages(String roomId) =>
      rust.watchMessages(roomId: roomId);

  @override
  Future<bool> loadOlder(String roomId) =>
      _guard(() => rust.loadOlder(roomId: roomId));

  @override
  Future<void> sendText(
    String roomId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  }) => _guard(
    () => rust.sendText(roomId: roomId, textBody: text, mentions: mentions),
  );

  @override
  Future<void> sendReply(
    String roomId,
    String eventId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  }) => _guard(
    () => rust.sendReply(
      roomId: roomId,
      eventId: eventId,
      textBody: text,
      mentions: mentions,
    ),
  );

  @override
  Future<void> editText(
    String roomId,
    String eventId,
    String text, {
    List<rust.MentionInfo> mentions = const [],
  }) => _guard(
    () => rust.editText(
      roomId: roomId,
      eventId: eventId,
      textBody: text,
      mentions: mentions,
    ),
  );

  @override
  Future<void> deleteMessage(String roomId, String eventId) =>
      _guard(() => rust.deleteMessage(roomId: roomId, eventId: eventId));

  @override
  Future<List<rust.SearchHitInfo>> searchMessages(String query) =>
      _guard(() => rust.searchMessages(query: query));

  @override
  Future<void> toggleReaction(String roomId, String eventId, String key) =>
      _guard(
        () => rust.toggleReaction(roomId: roomId, eventId: eventId, key: key),
      );

  @override
  Future<void> sendFile(
    String roomId,
    PickedFile file, {
    String? caption,
    String? replyTo,
  }) => _guard(
    () => rust.sendFile(
      roomId: roomId,
      path: file.path,
      caption: caption,
      details: _details(file),
      replyTo: replyTo,
    ),
  );

  @override
  Future<void> sendSticker(
    String roomId,
    String path,
    String body, {
    int? width,
    int? height,
  }) => _guard(
    () => rust.sendSticker(
      roomId: roomId,
      path: path,
      body: body,
      width: width,
      height: height,
    ),
  );

  @override
  Future<void> sendVoice(
    String roomId,
    String path, {
    required Duration duration,
    required List<int> waveform,
    String? replyTo,
  }) => _guard(
    () => rust.sendVoice(
      roomId: roomId,
      path: path,
      durationMs: BigInt.from(duration.inMilliseconds),
      waveform: waveform,
      replyTo: replyTo,
    ),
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
  Stream<rust.HintInfo> watchHints({String? area}) =>
      rust.watchHints(area: area);

  @override
  Future<void> markRead(String roomId, {bool tell = true}) =>
      _guard(() => rust.markRead(roomId: roomId, tell: tell));

  @override
  Future<void> setPinned(String roomId, String eventId, bool pinned) => _guard(
    () => rust.setPinned(roomId: roomId, eventId: eventId, pinned: pinned),
  );

  @override
  Future<List<rust.MessageInfo>> pinnedMessages(String roomId) =>
      _guard(() => rust.pinnedMessages(roomId: roomId));

  @override
  Future<void> scheduleText(
    String chat,
    String text,
    DateTime at, {
    List<rust.MentionInfo> mentions = const [],
  }) => _guard(
    () => rust.scheduleText(
      chat: chat,
      textBody: text,
      mentions: mentions,
      atMs: BigInt.from(at.millisecondsSinceEpoch),
    ),
  );

  @override
  Future<List<rust.ScheduledInfo>> scheduledTexts() =>
      _guard(rust.scheduledTexts);

  @override
  Future<void> cancelScheduled(BigInt id) =>
      _guard(() => rust.cancelScheduled(id: id));

  @override
  Future<int> sendScheduled(BigInt nowMs) =>
      _guard(() => rust.sendScheduled(nowMs: nowMs));

  @override
  Future<List<rust.SharedFileInfo>> sharedFiles(String roomId) =>
      _guard(() => rust.sharedFiles(roomId: roomId));

  @override
  Future<void> planMeeting(
    String roomId,
    rust.MeetingInfo meeting,
    String when,
  ) => _guard(
    () => rust.planMeeting(roomId: roomId, meeting: meeting, when: when),
  );

  @override
  Future<List<rust.PlannedMeetingInfo>> meetings() => _guard(rust.meetings);

  @override
  Future<void> sendLocation(String roomId, rust.LocationInfo place) =>
      _guard(() => rust.sendLocation(roomId: roomId, place: place));

  @override
  Future<void> sendHelperList(String roomId, rust.HelperListInfo list) =>
      _guard(() => rust.sendHelperList(roomId: roomId, list: list));

  @override
  Future<String> createForum(
    String communityId,
    String groupId,
    String name, {
    required bool encrypted,
  }) => _guard(
    () => rust.createForum(
      communityId: communityId,
      groupId: groupId,
      name: name,
      encrypted: encrypted,
    ),
  );

  @override
  Future<void> sendPost(
    String roomId,
    rust.PostInfo post, {
    PickedFile? media,
  }) => _guard(
    () => rust.sendPost(
      roomId: roomId,
      post: post,
      path: media?.path,
      details: _details(media),
    ),
  );

  @override
  Future<void> editPost(String roomId, String eventId, rust.PostInfo post) =>
      _guard(() => rust.editPost(roomId: roomId, eventId: eventId, post: post));

  @override
  Future<void> voteMessage(String chat, String eventId, rust.VoteKind vote) =>
      _guard(() => rust.voteMessage(chat: chat, eventId: eventId, vote: vote));

  @override
  Future<void> savePost(String roomId, String eventId, bool saved) => _guard(
    () => rust.savePost(roomId: roomId, eventId: eventId, saved: saved),
  );

  @override
  Future<List<String>> savedIds() => _guard(() => rust.savedIds());

  @override
  Future<List<rust.SavedInfo>> savedPosts() => _guard(() => rust.savedPosts());

  @override
  Future<rust.PublicForumInfo> createPublicForum(String name, String about) =>
      _guard(() => rust.createPublicForum(name: name, about: about));

  @override
  Future<List<rust.FoundForumInfo>> findForums(
    String query, {
    String? server,
  }) => _guard(() => rust.findForums(query: query, server: server));

  @override
  Future<void> joinPublicForum(String roomId, {String? server}) =>
      _guard(() => rust.joinPublicForum(roomId: roomId, server: server));

  @override
  Future<rust.ForumInfo> forum(String roomId) =>
      _guard(() => rust.forum(roomId: roomId));

  @override
  Future<void> setUpForum(
    String roomId, {
    required String about,
    required List<String> topics,
    required List<String> rules,
  }) => _guard(
    () => rust.setUpForum(
      roomId: roomId,
      about: about,
      topics: topics,
      rules: rules,
    ),
  );

  @override
  Future<void> lockPost(String roomId, String eventId, bool locked) => _guard(
    () => rust.lockPost(roomId: roomId, eventId: eventId, locked: locked),
  );

  @override
  Future<void> reportMessage(String roomId, String eventId, String reason) =>
      _guard(
        () => rust.reportMessage(
          roomId: roomId,
          eventId: eventId,
          reason: reason,
        ),
      );

  @override
  Future<rust.StatusInfo?> status(String userId) =>
      _guard(() => rust.status(userId: userId));

  @override
  Future<void> setStatus(String emoji, String text) =>
      _guard(() => rust.setStatus(emoji: emoji, statusText: text));

  @override
  Future<void> createPoll(
    String roomId,
    String question,
    List<String> answers, {
    bool multiple = false,
    bool hidden = false,
  }) => _guard(
    () => rust.createPoll(
      roomId: roomId,
      question: question,
      answers: answers,
      multiple: multiple,
      hidden: hidden,
    ),
  );

  @override
  Future<void> vote(String roomId, String eventId, List<String> answers) =>
      _guard(
        () => rust.vote(roomId: roomId, eventId: eventId, answers: answers),
      );

  @override
  Future<void> endPoll(String roomId, String eventId) =>
      _guard(() => rust.endPoll(roomId: roomId, eventId: eventId));

  @override
  Future<void> forward(String roomId, String eventId, String target) => _guard(
    () => rust.forward(roomId: roomId, eventId: eventId, target: target),
  );

  @override
  Future<void> setNotify(String roomId, rust.Notify notify) =>
      _guard(() => rust.setNotify(roomId: roomId, notify: notify));

  @override
  Future<void> setFavourite(String roomId, bool favourite) =>
      _guard(() => rust.setFavourite(roomId: roomId, favourite: favourite));

  @override
  Future<void> markUnread(String roomId) =>
      _guard(() => rust.markUnread(roomId: roomId));

  @override
  Future<String?> draft(String roomId) =>
      _guard(() => rust.draft(roomId: roomId));

  @override
  Future<void> setDraft(String roomId, String text) =>
      _guard(() => rust.setDraft(roomId: roomId, textBody: text));

  @override
  Future<void> setTyping(String roomId, bool typing) =>
      _guard(() => rust.setTyping(roomId: roomId, typing: typing));

  @override
  Stream<List<String>> watchTyping(String roomId) =>
      rust.watchTyping(roomId: roomId);

  @override
  Future<void> setCallHand(String roomId, bool raised) =>
      _guard(() => rust.setCallHand(roomId: roomId, raised: raised));

  @override
  Future<void> sendCallReaction(String roomId, String emoji) =>
      _guard(() => rust.sendCallReaction(roomId: roomId, emoji: emoji));

  @override
  Stream<rust.CallReactionInfo> watchCallReactions(String roomId) =>
      rust.watchCallReactions(roomId: roomId);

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
  Stream<rust.IncomingCallInfo> watchIncomingCalls({String? area}) =>
      rust.watchIncomingCalls(area: area);

  @override
  Future<List<String>> shareClipboard(String text) =>
      _guard(() => rust.shareClipboard(textBody: text));

  @override
  Future<void> acceptClipboard(bool accept) =>
      _guard(() => rust.acceptClipboard(accept: accept));

  @override
  Stream<rust.ClipboardItemInfo> watchClipboard() => rust.watchClipboard();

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
  Stream<List<rust.CommunityInfo>> watchCommunities() =>
      rust.watchCommunities();

  @override
  Stream<List<rust.ChannelGroupInfo>> watchChannels(String communityId) =>
      rust.watchChannels(communityId: communityId);

  @override
  Future<void> joinChannel(String communityId, String channelId) => _guard(
    () => rust.joinChannel(communityId: communityId, channelId: channelId),
  );

  @override
  Future<String> createCommunity(String name) =>
      _guard(() => rust.createCommunity(name: name));

  @override
  Future<String> createCategory(String communityId, String name) =>
      _guard(() => rust.createCategory(communityId: communityId, name: name));

  @override
  Future<String> createChannel(
    String communityId,
    String groupId,
    String name,
  ) => _guard(
    () => rust.createChannel(
      communityId: communityId,
      groupId: groupId,
      name: name,
    ),
  );

  @override
  Future<String> createVoiceChannel(
    String communityId,
    String groupId,
    String name,
  ) => _guard(
    () => rust.createVoiceChannel(
      communityId: communityId,
      groupId: groupId,
      name: name,
    ),
  );

  @override
  Future<void> invite(String roomId, String userId) =>
      _guard(() => rust.invite(roomId: roomId, userId: userId));

  @override
  Future<void> leaveCommunity(String communityId) =>
      _guard(() => rust.leaveCommunity(communityId: communityId));

  @override
  Future<List<rust.MemberInfo>> roomMembers(String roomId) =>
      _guard(() => rust.roomMembers(roomId: roomId));

  @override
  Future<rust.PeopleInfo> people(String roomId) =>
      _guard(() => rust.people(roomId: roomId));

  @override
  Future<void> setRole(String roomId, String userId, rust.Role role) =>
      _guard(() => rust.setRole(roomId: roomId, userId: userId, role: role));

  @override
  Future<void> removeMember(String roomId, String userId) =>
      _guard(() => rust.removeMember(roomId: roomId, userId: userId));

  @override
  Future<void> banMember(String roomId, String userId) =>
      _guard(() => rust.banMember(roomId: roomId, userId: userId));

  @override
  Future<void> unbanMember(String roomId, String userId) =>
      _guard(() => rust.unbanMember(roomId: roomId, userId: userId));

  @override
  Future<String> createGroup(String name, List<String> invite) =>
      _guard(() => rust.createGroup(name: name, invite: invite));

  @override
  Future<void> setVanishing(String roomId, int? lifetimeMs) => _guard(
    () => rust.setVanishing(
      roomId: roomId,
      lifetimeMs: lifetimeMs == null ? null : BigInt.from(lifetimeMs),
    ),
  );

  @override
  Future<int> sweepVanished() => _guard(rust.sweepVanished);

  @override
  Future<void> renameRoom(String roomId, String name) =>
      _guard(() => rust.renameRoom(roomId: roomId, name: name));

  @override
  Future<void> setRoomPicture(String roomId, String? path) =>
      _guard(() => rust.setRoomPicture(roomId: roomId, path: path));

  @override
  Future<rust.ProfileInfo> ownProfile({String? area}) =>
      _guard(() => rust.ownProfile(area: area));

  @override
  Future<void> setDisplayName(String name, {String? area}) =>
      _guard(() => rust.setDisplayName(area: area, name: name));

  @override
  Future<void> setOwnPicture(String? path, {String? area}) =>
      _guard(() => rust.setOwnPicture(area: area, path: path));

  @override
  Future<Uint8List> picture(String url) => _guard(() => rust.picture(url: url));

  @override
  Future<void> setBlocked(String userId, bool blocked, {String? area}) =>
      _guard(
        () => rust.setBlocked(area: area, userId: userId, blocked: blocked),
      );

  @override
  Future<List<String>> blockedUsers({String? area}) =>
      _guard(() => rust.blockedUsers(area: area));

  @override
  Future<rust.PaymentProfileInfo> paymentProfile() =>
      _guard(rust.paymentProfile);

  @override
  Future<void> setPaymentProfile(rust.PaymentProfileInfo profile) =>
      _guard(() => rust.setPaymentProfile(profile: profile));

  @override
  Future<void> requestPayment(
    String roomId,
    String to,
    int cents,
    String purpose, {
    bool inLedger = false,
  }) => _guard(
    () => rust.requestPayment(
      roomId: roomId,
      to: to,
      cents: cents,
      purpose: purpose,
      inLedger: inLedger,
    ),
  );

  @override
  Future<void> markPaid(String roomId, String eventId) =>
      _guard(() => rust.markPaid(roomId: roomId, eventId: eventId));

  @override
  Future<void> confirmPayment(String roomId, String eventId) =>
      _guard(() => rust.confirmPayment(roomId: roomId, eventId: eventId));

  @override
  Future<rust.PayeeTrust> payeeTrust(String roomId, String eventId) =>
      _guard(() => rust.payeeTrust(roomId: roomId, eventId: eventId));

  @override
  Future<void> addExpense(
    String roomId,
    int cents,
    String purpose,
    List<String> users,
  ) => _guard(
    () => rust.addExpense(
      roomId: roomId,
      cents: cents,
      purpose: purpose,
      users: users,
    ),
  );

  @override
  Future<void> settleDebt(String roomId, String from, int cents) =>
      _guard(() => rust.settleDebt(roomId: roomId, from: from, cents: cents));

  @override
  Future<rust.LedgerInfo> ledger(String roomId) =>
      _guard(() => rust.ledger(roomId: roomId));

  @override
  Future<rust.RecoveryStatus> recoveryStatus({String? area}) =>
      _guard(() => rust.recoveryStatus(area: area));

  @override
  Future<void> recover(String recoveryKey, {String? area}) =>
      _guard(() => rust.recover(area: area, recoveryKey: recoveryKey));

  @override
  Future<String> setUpRecovery() => _guard(rust.setUpRecovery);

  @override
  Stream<rust.Connection> watchConnection() => rust.watchConnection();

  @override
  Future<void> resendMessage(String roomId, String id) =>
      _guard(() => rust.resendMessage(roomId: roomId, id: id));

  @override
  Future<void> discardMessage(String roomId, String id) =>
      _guard(() => rust.discardMessage(roomId: roomId, id: id));

  @override
  Future<rust.NewBoardInfo> createBoard({
    required String area,
    String? kind,
    required rust.BoardAccessInfo access,
    required String name,
    required String topic,
    required String about,
  }) => _guard(
    () => rust.createBoard(
      area: area,
      kind: kind,
      access: access,
      name: name,
      topic: topic,
      about: about,
    ),
  );

  @override
  Future<List<rust.BoardInfo>> findBoards(
    String area,
    String query, {
    String? server,
    String? kind,
  }) => _guard(
    () => rust.findBoards(area: area, kind: kind, query: query, server: server),
  );

  @override
  Future<void> joinBoard(String area, String roomId, {String? server}) =>
      _guard(() => rust.joinBoard(area: area, roomId: roomId, server: server));

  @override
  Future<void> askToJoin(
    String area,
    String roomId, {
    String? server,
    required String reason,
  }) => _guard(
    () => rust.askToJoin(
      area: area,
      roomId: roomId,
      server: server,
      reason: reason,
    ),
  );

  @override
  Future<void> requireRequest(String roomId) =>
      _guard(() => rust.requireRequest(roomId: roomId));

  @override
  Future<void> restrictInvites(String roomId) =>
      _guard(() => rust.restrictInvites(roomId: roomId));

  @override
  Future<rust.AreaChatInfo> startAreaChat(
    String area,
    String userId,
    String about,
  ) => _guard(
    () => rust.startAreaChat(area: area, userId: userId, about: about),
  );

  @override
  Future<String> createAreaGroup(
    String area,
    String name,
    String about,
    List<String> invite, {
    required bool membersInvite,
  }) => _guard(
    () => rust.createAreaGroup(
      area: area,
      name: name,
      about: about,
      invite: invite,
      membersInvite: membersInvite,
    ),
  );

  @override
  Future<rust.CardImageInfo> uploadCardImage(
    String roomId,
    Uint8List bytes, {
    int? width,
    int? height,
  }) => _guard(
    () => rust.uploadCardImage(
      roomId: roomId,
      bytes: bytes,
      width: width,
      height: height,
    ),
  );

  @override
  Future<Uint8List> cardImage(
    String area,
    String source, {
    required bool preview,
  }) => _guard(
    () => rust.cardImage(area: area, source: source, preview: preview),
  );

  @override
  Future<String> uploadCardSound(String roomId, Uint8List bytes) =>
      _guard(() => rust.uploadCardSound(roomId: roomId, bytes: bytes));

  @override
  Future<Uint8List> cardSound(String area, String source) =>
      _guard(() => rust.cardSound(area: area, source: source));

  @override
  Future<void> postCard(String roomId, rust.CardInfo card, String text) =>
      _guard(() => rust.postCard(roomId: roomId, card: card, body: text));

  @override
  Future<void> editCard(
    String roomId,
    String eventId,
    rust.CardInfo card,
    String text,
  ) => _guard(
    () =>
        rust.editCard(roomId: roomId, eventId: eventId, card: card, body: text),
  );

  @override
  Future<void> sendSignal(
    String area,
    String userId,
    String kind,
    String data,
  ) => _guard(
    () => rust.sendSignal(area: area, userId: userId, kind: kind, data: data),
  );

  @override
  Stream<List<rust.SignalInfo>> watchSignals(String area) =>
      rust.watchSignals(area: area);

  @override
  Future<void> forgetSignal(String area, String id) =>
      _guard(() => rust.forgetSignal(area: area, id: id));

  @override
  Future<String?> areaValue(String area, String key) =>
      _guard(() => rust.areaValue(area: area, key: key));

  @override
  Future<void> setAreaValue(String area, String key, String? value) =>
      _guard(() => rust.setAreaValue(area: area, key: key, value: value));

  @override
  Future<List<rust.PlaceInfo>> places(String query) =>
      _guard(() => rust.places(query: query));

  @override
  Future<void> startTogether(
    String roomId,
    rust.TogetherInfo card,
    String fallback,
  ) => _guard(
    () => rust.startTogether(roomId: roomId, card: card, fallback: fallback),
  );

  @override
  Future<rust.TogetherInfo> together(String roomId, String eventId) =>
      _guard(() => rust.together(roomId: roomId, eventId: eventId));

  @override
  Future<String> sendMove(
    String roomId,
    String eventId,
    String data, {
    List<String> notify = const [],
    String note = '',
  }) => _guard(
    () => rust.sendMove(
      roomId: roomId,
      eventId: eventId,
      data: data,
      notify: notify,
      note: note,
    ),
  );

  @override
  Stream<rust.MovesInfo> watchMoves(String roomId, String eventId) =>
      rust.watchMoves(roomId: roomId, eventId: eventId);

  @override
  Future<List<rust.LetterInfo>> letters() => _guard(rust.letters);

  @override
  Future<List<String>> openDoor(
    List<String> users,
    DateTime until,
    String note,
  ) => _guard(
    () => rust.openDoor(
      users: users,
      untilMs: BigInt.from(until.millisecondsSinceEpoch),
      note: note,
    ),
  );

  @override
  Future<void> closeDoor() => _guard(rust.closeDoor);

  @override
  Stream<rust.DoorsInfo> watchDoors() => rust.watchDoors();

  @override
  Future<void> configureEmergency(rust.EmergencySetup setup) =>
      _guard(() => rust.configureEmergency(setup: setup));

  @override
  Stream<rust.EmergencyStatusInfo> watchEmergency() => rust.watchEmergency();

  @override
  Future<void> sendUrgent(String roomId, String text, rust.Urgency urgency) =>
      _guard(
        () => rust.sendUrgent(roomId: roomId, text: text, urgency: urgency),
      );

  @override
  Future<int> exportPackets(String path) =>
      _guard(() => rust.exportPackets(path: path));

  @override
  Future<int> importPackets(String path) =>
      _guard(() => rust.importPackets(path: path));

  @override
  Future<List<String>> waitingPackets() => _guard(rust.waitingPackets);

  @override
  Future<int> importPacketText(String text) =>
      _guard(() => rust.importPacketText(text: text));

  @override
  Future<List<String>> readQrCodes(int width, int height, Uint8List luma) =>
      _guard(() => rust.readQrCodes(width: width, height: height, luma: luma));

  @override
  Stream<Uint8List> runEmergencyLink(int id) => rust.runEmergencyLink(id: id);

  @override
  Future<void> feedEmergencyLink(int id, Uint8List frame) =>
      _guard(() => rust.feedEmergencyLink(id: id, frame: frame));

  @override
  void closeEmergencyLink(int id) => rust.closeEmergencyLink(id: id);
}

rust.MediaInfo _details(PickedFile? file) => rust.MediaInfo(
  width: file?.width,
  height: file?.height,
  durationMs: file?.duration?.inMilliseconds,
  preview: file?.preview,
);
