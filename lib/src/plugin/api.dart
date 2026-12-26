/// Die Schnittstelle für Plugins.
///
/// Ein Plugin ist ein eigener Bereich in Simul, etwa Kleinanzeigen. Es kennt nur
/// diese Datei: Private Chats, Kontakte und andere Plugins kommen darin nicht
/// vor, deshalb kann ein Plugin sie auch nicht anfassen. Anleitung und Beispiel
/// stehen in `docs/plugins.md`.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'service_api.dart';

export '../emoji/emoji_text.dart' show EmojiText;
export '../skin/skin.dart' show SkinTokens, SkinContext, readableOn;
export '../skin/widgets.dart' show CountBadge, EmptyHint, MenuArea, MenuLine;
export 'codes.dart';
export 'service_api.dart';

/// Was ein Plugin darf. Es nennt alles vorab, Simul zeigt es vor dem
/// Einschalten und lehnt ab, was nicht genannt ist.
enum PluginNeed {
  /// Tafeln finden, betreten, anlegen und beschreiben.
  boards,

  /// Gespräche im eigenen Postfach beginnen und führen.
  chats,

  /// Kurze, verschlüsselte Zeichen an einzelne Personen senden, ohne Gespräch.
  signals,

  /// In Gesprächen anrufen und den Bildschirm teilen. Simul stellt den Knopf.
  calls,

  /// Bilder auswählen lassen. Das Plugin sieht nur die gewählten.
  pictures,

  /// Über das Mikrofon aufnehmen lassen, nur auf Tippen und sichtbar.
  voice,

  /// Dienste benutzen, die der Nutzer verbindet, etwa eine eigene Vikunja.
  /// Welche, steht in [SimulPlugin.services].
  services,
}

/// Wo ein Plugin in der Liste der Bereiche steht.
enum PluginGroup {
  close('Vertraute'),
  together('Gemeinsam unternehmen'),
  people('Menschen finden'),
  local('Vor Ort'),
  help('Rat und Hilfe');

  const PluginGroup(this.label);

  final String label;
}

/// Ein Plugin. Es hält selbst keinen Zustand, alles läuft über [PluginHost].
abstract class SimulPlugin {
  const SimulPlugin();

  /// Fester Name aus Kleinbuchstaben, Ziffern und Bindestrichen. Er steht in den
  /// Räumen auf dem Server und darf sich nie ändern.
  String get id;
  String get name;

  /// Ein Satz für die Liste der Plugins.
  String get tagline;
  IconData get icon;

  /// Akzentfarbe des Bereichs. Alles darin erscheint in ihr.
  Color get color;
  Set<PluginNeed> get needs;
  PluginGroup get group => PluginGroup.together;

  /// Externe Dienste, die der Bereich benutzen kann, höchstens ein Eintrag je
  /// Art. Braucht [PluginNeed.services].
  List<ServiceUse> get services => const [];

  /// Meldungen und Startseite nennen anfangs weder Namen noch Inhalte.
  bool get discreet => false;

  /// Was andere sehen können und was der Server erfährt, in einfachen Worten.
  /// Steht vor dem Einschalten.
  String get privacyNote;

  /// Die Seiten des Bereichs. Die erste ist die Startseite. Das Postfach hängt
  /// Simul selbst an.
  List<PluginSection> get sections;

  /// Wird einmal gerufen, sobald Simul läuft und der Bereich eingeschaltet ist,
  /// auch wenn er nicht offen ist. [host] ist bis [stop] dasselbe Objekt wie in
  /// allen anderen Aufrufen.
  void start(PluginHost host) {}

  /// Beim Ausschalten und Abmelden. Hier enden eigene Abonnements.
  void stop(PluginHost host) {}

  /// Was beim Dienst [serviceId] noch nicht angekommen ist und mit der Freigabe
  /// verloren ginge, etwa „3 Änderungen“. Simul nennt es, bevor der Nutzer den
  /// Dienst trennt, die Freigabe nimmt oder den Bereich ausschaltet.
  String? unsent(PluginHost host, String serviceId) => null;

  /// Der Nutzer hat dem Ende der Freigabe zugestimmt, auch dem Verlust dessen,
  /// was [unsent] nannte. Alles von dort, auch Zwischengespeichertes, muss jetzt
  /// vom Gerät. Kommt vor dem Entzug.
  Future<void> forgetService(PluginHost host, String serviceId) async {}

  /// Eine Karte im Gespräch, zum Beispiel ein Preisvorschlag. Ohne eigene
  /// Darstellung erscheint [PluginCard.text].
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      null;

  /// Wie ein Gespräch heißt, solange der Bereich mehr weiß als der Server. Den
  /// Namen einer Gruppe liest der Server mit: Dort hinein gehört etwas
  /// Allgemeines, das Genaue liefert dieser Strom aus verschlüsselten Karten.
  /// `null`: der Name des Gesprächs.
  Stream<String?>? chatTitle(PluginHost host, PluginChat chat) => null;

  /// Steht über einem Gespräch, zum Beispiel die Anzeige, um die es geht.
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => null;

  /// Zusätzliche Knöpfe über dem Eingabefeld eines Gesprächs.
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) =>
      const [];

  /// Zusätzliche Einträge im Menü einer Textnachricht, zum Beispiel
  /// „Verbessern“. Nicht in Gesprächen, deren Nachrichten verschwinden: Was ein
  /// Plugin sich merkt, würde sie sonst überdauern.
  List<PluginChatAction> messageActions(
    PluginHost host,
    PluginChat chat,
    PluginMessage message,
  ) => const [];

  /// Eigene Einstellungen des Plugins.
  Widget? buildSettings(BuildContext context, PluginHost host) => null;

  /// Inhalt der Kachel auf der Startseite von Simul. Ohne eigene Kachel steht
  /// dort nur, was im Postfach ungelesen ist. Bei diskreten Bereichen wird sie
  /// nicht gezeigt.
  Widget? buildTile(BuildContext context, PluginHost host) => null;
}

/// Eine Seite eines Bereichs. Rahmen, Titel und Wechsel stellt Simul.
class PluginSection {
  const PluginSection({
    required this.id,
    required this.label,
    required this.icon,
    required this.build,
  });

  final String id;
  final String label;
  final IconData icon;
  final Widget Function(BuildContext context, PluginHost host) build;
}

class PluginChatAction {
  const PluginChatAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.run,
  });

  final String id;
  final String label;
  final IconData icon;
  final Future<void> Function(BuildContext context) run;
}

/// Eine Textnachricht aus einem Gespräch des Bereichs, deren Menü der Nutzer
/// geöffnet hat.
class PluginMessage {
  const PluginMessage({
    required this.text,
    required this.at,
    this.isOwn = false,
  });

  /// Kommt vielleicht von jemand anderem, also ungeprüft.
  final String text;
  final DateTime at;
  final bool isOwn;
}

/// Fehler mit einem Text, der so angezeigt werden kann.
class PluginException implements Exception {
  const PluginException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Die Person wurde ausgeschlossen, eine Einladung braucht die Aufhebung.
class ExcludedException extends PluginException {
  const ExcludedException()
    : super(
        'Diese Person wurde ausgeschlossen. Eine Einladung ist erst möglich, '
        'wenn der Ausschluss aufgehoben ist.',
      );
}

/// Ein Dienst hat nicht geantwortet.
class ServiceException extends PluginException {
  const ServiceException(this.reason, super.message, {this.sent = false});

  final ServiceTrouble reason;

  /// Die Anfrage war schon unterwegs: Eine Änderung kann ausgeführt sein,
  /// obwohl keine Antwort kam. Vor dem Wiederholen nachsehen.
  final bool sent;
}

/// Eine Datei, die der Nutzer gewählt hat.
class PluginFile {
  const PluginFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

class PluginUser {
  const PluginUser({required this.id, required this.name, this.picture});

  final String id;
  final String name;

  /// Für [PluginHost.avatar].
  final String? picture;
}

/// Jemand auf einer Tafel oder in einem Gespräch.
class PluginMember {
  const PluginMember({
    required this.user,
    this.isOwn = false,
    this.invited = false,
    this.moderates = false,
  });

  final PluginUser user;
  final bool isOwn;

  /// Eingeladen, aber noch nicht dabei.
  final bool invited;

  /// Darf fremde Karten entfernen und Leute ausschließen.
  final bool moderates;
}

/// Was Simul in Gruppen mitbringt. Es steht dort auch im Menü neben dem
/// Eingabefeld.
enum GroupTool { poll, helpers, meeting, ledger }

/// Wer eine Tafel finden und lesen kann.
enum BoardAccess {
  /// Jeder findet, liest und betritt sie. Sie ist nicht verschlüsselt.
  open,

  /// Jeder findet und betritt sie, sie ist aber verschlüsselt: Der Server liest
  /// nicht mit, und wer neu ist, liest nur, was danach kommt. Wer Mitglied ist,
  /// sehen Server und Mitglieder trotzdem.
  sealed,

  /// Jeder findet sie und kann mit [PluginHost.askToJoin] anfragen, hinein lässt
  /// ihn die Aufsicht. Verschlüsselt.
  onRequest,

  /// Nur auf Einladung, verschlüsselt und nirgends aufgeführt.
  closed,
}

/// Jemand, der bei einer Tafel angefragt hat.
class BoardRequest {
  const BoardRequest(this.user, {this.reason = ''});

  final PluginUser user;

  /// Was er dazu geschrieben hat, ungeprüft.
  final String reason;
}

/// Eine Tafel: ein Raum, auf dem Karten stehen.
class PluginBoard {
  const PluginBoard({
    required this.id,
    required this.name,
    this.about = '',
    this.members = 0,
    this.data = const {},
    this.isLoaded = true,
    this.joined = true,
    this.server,
    this.access = BoardAccess.open,
    this.kind,
    this.address,
    this.invited = false,
    this.canModerate = false,
    this.isFounder = false,
    this.asked = false,
    this.requests = const [],
  });

  final String id;
  final String name;
  final String about;
  final int members;

  /// Eigene Angaben des Plugins, etwa die Region. Bei gefundenen, noch nicht
  /// betretenen Tafeln leer.
  final Map<String, dynamic> data;

  /// Ob [data] schon da ist. Kurz nach dem Start und bei Einladungen lädt der
  /// Kern die Angaben noch nach, dann ist [data] leer.
  final bool isLoaded;
  final bool joined;

  /// Über diesen Server geht der Beitritt.
  final String? server;
  final BoardAccess access;

  /// Die Art, die beim Anlegen mitgegeben wurde. Sie ist schon beim Suchen zu
  /// sehen, für den Server und für alle.
  final String? kind;

  /// Zum Weitergeben, etwa `#raeder:example.org`. Die Suche versteht sie.
  final String? address;

  /// Jemand lädt ein, betreten ist sie noch nicht.
  final bool invited;

  /// Das eigene Konto darf fremde Karten entfernen und Leute ausschließen.
  final bool canModerate;

  /// Das eigene Konto hat die Tafel angelegt. Name und [kind] bestimmt, wer sie
  /// anlegt; nur hiermit ist sicher, dass eine Tafel die eigene ist.
  final bool isFounder;

  /// Die eigene Anfrage wartet noch auf eine Antwort. Nur bei gefundenen.
  final bool asked;

  /// Wer hinein will. Leer, wenn man nicht die Aufsicht hat.
  final List<BoardRequest> requests;
}

/// Ein Ort mit Postleitzahl, so genau wie die Mitte seines Gebiets.
class PluginPlace {
  const PluginPlace({
    required this.postcode,
    required this.name,
    this.region,
    required this.country,
    required this.lat,
    required this.lon,
  });

  final String postcode;
  final String name;

  /// Bundesland oder Kanton.
  final String? region;

  /// `DE`, `AT` oder `CH`.
  final String country;
  final double lat;
  final double lon;

  /// Luftlinie in Kilometern.
  double distanceTo(PluginPlace other) {
    double half(double a, double b) =>
        pow(sin((b - a) * pi / 360), 2) as double;
    final h =
        half(lat, other.lat) +
        cos(lat * pi / 180) * cos(other.lat * pi / 180) * half(lon, other.lon);
    return 2 * 6371 * asin(min(1, sqrt(h)));
  }
}

/// Ein Gespräch im Postfach des Plugins, zu zweit oder als Gruppe,
/// Ende-zu-Ende verschlüsselt.
class PluginChat {
  const PluginChat({
    required this.id,
    required this.name,
    this.peer,
    this.about = const {},
    this.founder,
    this.isGroup = false,
    this.members = 2,
    this.isRequest = false,
    this.unread = 0,
    this.lastText,
    this.lastIsOwn = false,
    this.lastIsText = true,
    this.lastAt,
  });

  final String id;
  final String name;

  /// Matrix-ID des Gegenübers. In Gruppen nur bei einer Einladung: wer sie
  /// geschickt hat.
  final String? peer;

  /// Was beim Beginn mitgegeben wurde. Der Server kann es lesen. Bei Anfragen
  /// ist es bis zum Annehmen leer.
  ///
  /// Wer das Gespräch anlegt, bestimmt diese Angaben frei. Steht darin eine
  /// Person, gilt das erst, wenn sie mit [founder] übereinstimmt.
  final Map<String, dynamic> about;

  /// Matrix-ID dessen, der es angelegt hat. Anders als [about] nicht
  /// fälschbar. `null`: noch nicht bekannt.
  final String? founder;

  /// Ein Gespräch für mehrere. Hinein kommt nur, wer eingeladen ist.
  final bool isGroup;

  /// Wie viele dabei sind, ohne Eingeladene.
  final int members;

  /// Jemand möchte schreiben oder lädt ein, angenommen ist es noch nicht.
  final bool isRequest;
  final int unread;
  final String? lastText;

  /// Ob [lastText] geschrieben wurde. Bei Bildern, Sprachnachrichten und
  /// Gelöschtem beschreibt er nur, was da ist.
  final bool lastIsText;

  /// Ob die letzte Nachricht vom eigenen Konto stammt.
  final bool lastIsOwn;
  final DateTime? lastAt;
}

/// Ein Eintrag auf einer Tafel oder eine besondere Nachricht im Gespräch. Der
/// Inhalt kommt von anderen: vor dem Anzeigen prüfen, nichts voraussetzen.
class PluginCard {
  const PluginCard({
    required this.id,
    required this.roomId,
    required this.kind,
    required this.data,
    required this.text,
    required this.sender,
    required this.at,
    this.images = const [],
    this.isOwn = false,
    this.edited = false,
    this.pending = false,
  });

  /// Bleibt beim Bearbeiten gleich.
  final String id;

  /// Tafel oder Gespräch, in dem sie steht.
  final String roomId;
  final String kind;
  final Map<String, dynamic> data;

  /// Derselbe Inhalt als Text, für Clients ohne dieses Plugin.
  final String text;
  final List<PluginImage> images;
  final PluginUser sender;

  /// Laut Server des Absenders, aber nie aus der Zukunft.
  final DateTime at;
  final bool isOwn;
  final bool edited;

  /// Noch nicht beim Server.
  final bool pending;

  /// Dieselbe Karte mit einer anderen Zeit.
  PluginCard dated(DateTime at) => PluginCard(
    id: id,
    roomId: roomId,
    kind: kind,
    data: data,
    text: text,
    sender: sender,
    at: at,
    images: images,
    isOwn: isOwn,
    edited: edited,
    pending: pending,
  );
}

/// Was auf einer Karte stehen soll.
class CardDraft {
  const CardDraft({
    required this.kind,
    required this.data,
    required this.text,
    this.images = const [],
  });

  /// Kurzer eigener Name der Art, etwa `offer`.
  final String kind;

  /// Muss sich als JSON schreiben lassen, höchstens 20 KB.
  final Map<String, dynamic> data;
  final String text;

  /// Neue ([NewImage]) und beim Bearbeiten auch schon gesendete
  /// ([PluginImage]), höchstens 20.
  final List<CardImage> images;
}

sealed class CardImage {
  const CardImage({this.width, this.height});

  final int? width;
  final int? height;
}

/// Ein ausgewähltes Bild, noch nur auf diesem Gerät. Aufnahmeort und andere
/// Angaben aus dem Foto entfernt Simul vor dem Senden.
class NewImage extends CardImage {
  const NewImage(this.bytes, {super.width, super.height});

  /// JPEG, PNG oder WebP.
  final Uint8List bytes;
}

/// Ein gesendetes Bild, zu laden mit [PluginHost.image].
class PluginImage extends CardImage {
  const PluginImage(this.source, {super.width, super.height});

  final String source;
}

/// Etwas Gesprochenes.
sealed class CardSound {
  const CardSound({required this.duration, this.wave = const []});

  static const longest = Duration(minutes: 10);
  static const maxWave = 100;

  final Duration duration;

  /// Der Lautstärkeverlauf, höchstens [maxWave] Werte von 0 bis 100.
  final List<int> wave;
}

/// Eine Aufnahme, noch nur im Speicher dieses Geräts.
class NewSound extends CardSound {
  const NewSound(this.bytes, {required super.duration, super.wave});

  /// Ogg oder MP4.
  final Uint8List bytes;
}

/// Eine hochgeladene Aufnahme, verschlüsselt. Sie steht in den Angaben einer
/// Karte, geschrieben mit [toData] und gelesen mit [of].
class PluginSound extends CardSound {
  const PluginSound(this.source, {required super.duration, super.wave});

  /// `null`, wenn [data] keine Aufnahme beschreibt. Dauer und Verlauf nennt der
  /// Absender, Unsinniges wird begrenzt oder weggelassen.
  static PluginSound? of(Object? data) {
    if (data is! Map) return null;
    final (source, ms, wave) = (data['source'], data['ms'], data['wave']);
    if (source is! String || source.isEmpty || source.length > 4000) {
      return null;
    }
    return PluginSound(
      source,
      duration: ms is num && ms.isFinite
          ? Duration(
              milliseconds: ms
                  .clamp(0, CardSound.longest.inMilliseconds)
                  .toInt(),
            )
          : Duration.zero,
      wave: [
        if (wave is List)
          for (final value in wave.take(CardSound.maxWave))
            if (value is num && value.isFinite) value.clamp(0, 100).toInt(),
      ],
    );
  }

  final String source;

  Map<String, dynamic> toData() => {
    'source': source,
    'ms': duration.inMilliseconds,
    'wave': wave,
  };
}

/// Was in [bytes] steckt: Simul nimmt Ogg oder MP4 auf.
String soundType(Uint8List bytes) =>
    bytes.length > 8 && String.fromCharCodes(bytes, 4, 8) == 'ftyp'
    ? 'audio/mp4'
    : 'audio/ogg';

/// Ein Zeichen von jemandem, etwa „gefällt mir“. Es bleibt auf dem Gerät, bis
/// [PluginHost.forgetSignal] es entfernt.
class PluginSignal {
  const PluginSignal({
    required this.id,
    required this.from,
    required this.kind,
    required this.data,
    required this.at,
  });

  final String id;

  /// Matrix-ID des Absenders.
  final String from;
  final String kind;
  final Map<String, dynamic> data;
  final DateTime at;
}

/// Was Simul einem Plugin anbietet, begrenzt auf dessen eigenen Bereich. Alle
/// Aufrufe können eine [PluginException] werfen.
abstract interface class PluginHost {
  /// Das eigene Konto, wie andere es in diesem Bereich sehen.
  PluginUser get me;

  /// Ob der Bereich ein eigenes Konto hat. Sonst sehen andere hier dieselbe
  /// Matrix-ID wie in den privaten Chats.
  bool get hasOwnAccount;

  // Tafeln, braucht [PluginNeed.boards].

  /// Die betretenen Tafeln und offene Einladungen, bei jeder Änderung neu.
  Stream<List<PluginBoard>> boards();

  /// Sucht im Verzeichnis von [server], sonst in dem des eigenen. Leer listet
  /// alle. Findet nur Tafeln der Art [kind], ohne Angabe nur die ohne Art.
  /// [query] darf auch eine Adresse sein.
  Future<List<PluginBoard>> findBoards(
    String query, {
    String? server,
    String? kind,
  });

  /// Legt eine Tafel an und liefert ihre Kennung. [data] kann der Server lesen,
  /// auch bei verschlüsselten Tafeln. [kind] besteht aus Kleinbuchstaben,
  /// Ziffern und Bindestrichen.
  /// Bei [BoardAccess.closed] und [BoardAccess.onRequest] lädt nur die Aufsicht
  /// ein.
  Future<String> createBoard(
    String name, {
    String about = '',
    Map<String, dynamic> data = const {},
    BoardAccess access = BoardAccess.open,
    String? kind,
  });

  /// Betritt eine gefundene Tafel oder nimmt eine Einladung an.
  Future<void> joinBoard(PluginBoard board);

  /// Bittet bei einer Tafel mit [BoardAccess.onRequest] um Einlass. [reason],
  /// höchstens 300 Zeichen, lesen auch der Server und alle Mitglieder. Bei einer
  /// Zusage kommt eine Einladung.
  Future<void> askToJoin(PluginBoard board, {String reason = ''});

  /// Lässt jemanden aus [PluginBoard.requests] hinein oder lehnt ab. Wer
  /// abgelehnt ist, kann noch einmal anfragen, außer mit [excludeFromBoard].
  Future<void> answerRequest(
    String boardId,
    String userId, {
    required bool accept,
  });

  /// Macht aus einer Tafel mit [BoardAccess.sealed] eine mit
  /// [BoardAccess.onRequest]. Wer dabei ist, bleibt.
  Future<void> requireRequest(String boardId);

  /// Lässt in eine geschlossene Tafel oder Gruppe nur noch die Aufsicht
  /// einladen. Neue sind so angelegt, ältere nicht. Gilt es schon, passiert
  /// nichts.
  Future<void> restrictInvites(String roomId);

  /// Verlässt eine Tafel, lehnt eine Einladung ab oder zieht eine Anfrage
  /// zurück.
  Future<void> leaveBoard(String boardId);

  /// Lädt jemanden auf eine Tafel ein. Wer mit [excludeFromBoard] ausgeschlossen
  /// wurde, kommt nur mit [pardon] zurück, sonst folgt eine [ExcludedException].
  Future<void> inviteToBoard(
    String boardId,
    String userId, {
    bool pardon = false,
  });

  /// Wer auf einer Tafel oder in einem Gespräch ist, bei jeder Änderung neu. Das
  /// eigene Konto steht zuerst.
  Stream<List<PluginMember>> members(String roomId);

  /// Wie viele der privaten Kontakte auf einer Tafel sind. Gezählt wird auf
  /// diesem Gerät, wer es ist, erfährt das Plugin nicht. Die Zahl gehört nur
  /// auf den Bildschirm, nie in eine Karte oder ein Zeichen.
  Future<int> contactsOn(String boardId);

  /// Gibt jemandem die Aufsicht oder nimmt sie. Das darf nur, wer selbst
  /// mindestens so viel darf. Mit [canPassOn] darf die Person die Aufsicht auch
  /// weitergeben; nehmen kann man sie ihr dann nicht immer.
  Future<void> setModerator(
    String roomId,
    String userId,
    bool moderates, {
    bool canPassOn = false,
  });

  /// Schließt jemanden von einer Tafel oder aus einer Gruppe aus, braucht
  /// [PluginBoard.canModerate] oder [PluginMember.moderates].
  Future<void> excludeFromBoard(String boardId, String userId);

  // Karten auf Tafeln und in Gesprächen.

  /// Die Karten eines Raums, älteste zuerst, bei jeder Änderung neu. Anfangs
  /// nur die jüngsten, mehr holt [loadOlder]. Was dieses Gerät nicht
  /// entschlüsseln kann, fehlt.
  Stream<List<PluginCard>> cards(String roomId);

  /// `true` heißt: Der Anfang ist erreicht.
  Future<bool> loadOlder(String roomId);
  Future<void> post(String roomId, CardDraft draft);

  /// Ersetzt eine eigene Karte. Die alte Fassung bleibt für den Server und für
  /// andere Clients auffindbar.
  Future<void> edit(String roomId, String cardId, CardDraft draft);

  /// Entfernt eine Karte für alle: eine eigene, oder jede, wo
  /// [PluginBoard.canModerate] gilt.
  Future<void> remove(String roomId, String cardId);

  /// Meldet eine Karte dem Betreiber des eigenen Servers.
  Future<void> report(String roomId, String cardId, String reason);
  Future<Uint8List> image(PluginImage image, {bool preview = true});

  // Gespräche, braucht [PluginNeed.chats].

  /// Alle Gespräche und Anfragen dieses Bereichs, das Neueste zuerst.
  Stream<List<PluginChat>> chats();

  /// Verbirgt Anfragen, bei denen [shows] `false` liefert: im Postfach, in den
  /// Zahlen und in den Meldungen. Abgelehnt sind sie damit nicht, [chats] nennt
  /// sie weiterhin. Gefragt wird bei jeder Änderung an den Gesprächen und bei
  /// jedem neuen Aufruf. `null` zeigt wieder alle.
  void filterRequests(bool Function(PluginChat request)? shows);

  /// Beginnt ein Gespräch oder liefert das vorhandene mit derselben Person und
  /// demselben [about]. [about] kann der Server lesen: nichts Persönliches
  /// hineinschreiben. [first] geht verschlüsselt als erste Nachricht mit, aber
  /// nur in ein neues Gespräch.
  Future<String> startChat(
    String userId, {
    Map<String, dynamic> about = const {},
    CardDraft? first,
  });

  /// Legt ein Gespräch für mehrere an und lädt ein. Umfrage, Helferliste,
  /// Besprechung und Gruppenkasse gehören dazu, siehe [openTool]. [about] kann
  /// der Server lesen. Wer dazukommt, liest, was seit seiner Einladung
  /// geschrieben wurde. Einladen darf nur die Aufsicht, mit [membersInvite] alle.
  Future<String> createGroup(
    String name, {
    Map<String, dynamic> about = const {},
    List<String> invite = const [],
    bool membersInvite = false,
  });
  Future<void> inviteToGroup(String chatId, String userId);
  Future<void> sendText(String chatId, String text);
  Future<void> acceptChat(String chatId);

  /// Verlässt ein Gespräch oder lehnt eine Anfrage ab.
  Future<void> leaveChat(String chatId);

  /// Von Blockierten kommt nichts mehr an, auf Tafeln und in Gesprächen.
  Future<void> block(String userId);

  // Zeichen, braucht [PluginNeed.signals].

  /// Sendet ein verschlüsseltes Zeichen. Der Server sieht, dass etwas an diese
  /// Person ging, aber nicht was. Es erreicht nur Geräte, die jetzt angemeldet
  /// sind.
  Future<void> sendSignal(
    String userId,
    String kind, [
    Map<String, dynamic> data = const {},
  ]);

  /// Alle aufbewahrten Zeichen, älteste zuerst, bei jedem neuen wieder.
  Stream<List<PluginSignal>> signals();
  Future<void> forgetSignal(String id);

  // Ablage: verschlüsselt, nur auf diesem Gerät, nur für dieses Plugin.

  /// Liefert, was [write] unter [key] abgelegt hat. Scheitert das Lesen, lehnt
  /// [write] alles ab, bis dieser Eintrag gelesen ist, damit niemand einen
  /// vollen Bestand mit einem leeren überschreibt.
  ///
  /// Sonst gehört Abgelegtes dem Konto des Bereichs: Mit einem anderen Konto
  /// ist es nicht zu sehen, mit dessen Abmelden ist es weg. Was dem Menschen
  /// gehört, etwa ein Tagebuch, kommt mit [personal] an einen eigenen Ort und
  /// bleibt, bis sich das private Konto von diesem Gerät abmeldet. Dann ist es
  /// weg, also dem Nutzer sagen und eine Sicherung anbieten. Es liegt nur auf
  /// diesem Gerät und darf nie von selbst in einen Raum gelangen.
  Future<Object?> read(String key, {bool personal = false});

  /// [value] muss sich als JSON schreiben lassen. `null` entfernt den Eintrag.
  /// [personal] wie bei [read].
  Future<void> write(String key, Object? value, {bool personal = false});

  // Externe Dienste, braucht [PluginNeed.services].

  /// Die für diesen Bereich freigegebenen Dienste, bei jeder Änderung neu.
  Stream<List<PluginService>> services();

  /// Lässt den Nutzer einen Dienst wählen oder neu verbinden und fragt, was der
  /// Bereich dort darf. Nur auf Tippen aufrufen. `null`: abgebrochen.
  Future<PluginService?> connectService(BuildContext context, ServiceKind kind);

  /// Fragt einen freigegebenen Dienst. Jede Antwort mit einem Status außer 401
  /// kommt zurück, alles andere wird eine [ServiceException]. Simul wiederholt
  /// nichts von selbst.
  Future<ServiceAnswer> request(String serviceId, ServiceRequest request);

  // Dateien und andere Apps, jeweils nur auf Tippen aufrufen.

  /// Lässt eine Datei wählen, zum Beispiel mit `['ics']`. `null`: abgebrochen.
  Future<PluginFile?> pickFile(List<String> extensions);

  /// Ob eine gespeicherte Datei andere Programme erreicht. Auf Telefonen landet
  /// sie bisher im Ordner von Simul, wo sie kein Kalender findet.
  bool get canSaveFile;

  /// Lässt den Nutzer eine Datei speichern. Liefert, wo sie liegt, oder `null`,
  /// wenn er abbricht.
  Future<String?> saveFile(String name, List<int> bytes);

  /// Zeigt [address] in der Karten-App oder auf OpenStreetMap. Der Anbieter der
  /// Karte erfährt sie dabei. `false`: Es ließ sich nichts öffnen, der Link
  /// liegt in der Zwischenablage.
  Future<bool> openMap(String address);

  /// Öffnet die Telefon-App mit der Nummer, ohne zu wählen. `false`: Es gibt
  /// keine, die Nummer liegt in der Zwischenablage.
  Future<bool> dial(String number);

  /// Kopiert Vertrauliches so, dass es dieses Gerät nicht über den Abgleich der
  /// Zwischenablage verlässt. `false`: Es ging nicht. Dann nicht gewöhnlich
  /// kopieren, sondern es dem Nutzer sagen.
  Future<bool> copyPrivate(String text);

  // Oberfläche.

  /// Meldet etwas über das System, so wie der Nutzer es für diesen Bereich
  /// eingestellt hat. In diskreten Bereichen steht [text] nicht darin.
  void notify(String text);

  /// Meldet [text] zur Zeit [at] wie [notify], auf Telefonen und dem Mac auch,
  /// wenn Simul zu ist, sonst sobald es wieder läuft. Dieselbe [id] ersetzt, was
  /// vorher geplant war. Android verschiebt es je nach Einstellung um einige
  /// Minuten.
  Future<void> remind(String id, DateTime at, String text);
  Future<void> cancelReminder(String id);

  /// Orte zu einem Namen oder einer Postleitzahl in Deutschland, Österreich und
  /// der Schweiz. Sucht nur auf dem Gerät.
  Future<List<PluginPlace>> places(String query);

  /// Lässt Bilder wählen, braucht [PluginNeed.pictures]. Leer: abgebrochen.
  Future<List<NewImage>> pickImages();

  /// Zeigt in Simul die eigenen Direktchats und fragt nach. Der Bereich erfährt
  /// nur, wer gewählt ist, nicht, wen der Nutzer sonst kennt. [without] fehlt in
  /// der Auswahl. `null`: abgebrochen.
  Future<PluginUser?> pickPerson(
    BuildContext context, {
    required String title,
    String note = '',
    Set<String> without = const {},
  });

  /// Ein Bild aus einer Karte, mit Platzhalter beim Laden.
  Widget picture(PluginImage image, {BoxFit fit = BoxFit.cover});

  /// Lässt etwas aufsprechen, braucht [PluginNeed.voice]. Nur auf Tippen
  /// aufrufen. [audience] steht über dem Knopf: wer es hören wird und dass andere
  /// es speichern können. `null`: abgebrochen.
  Future<NewSound?> recordSound(
    BuildContext context, {
    required String audience,
  });

  /// Lädt eine Aufnahme für eine Karte in [roomId] hoch, braucht
  /// [PluginNeed.voice]. Wo nicht verschlüsselt wird, scheitert es.
  Future<PluginSound> uploadSound(String roomId, NewSound sound);

  /// Zum Anhören. Geladen wird erst beim Antippen.
  Widget sound(CardSound sound);

  /// Der Inhalt, etwa für eine Sicherung.
  Future<Uint8List> soundBytes(PluginSound sound);

  /// Das Profilbild oder der Anfangsbuchstabe.
  Widget avatar(PluginUser user, {double size = 44});
  void openChat(String chatId);

  /// Öffnet, womit man in einer Gruppe etwas Neues anlegt, oder die
  /// Gruppenkasse.
  Future<void> openTool(BuildContext context, String chatId, GroupTool tool);

  /// Was es in einer Gruppe davon schon gibt, das Neueste zuerst und zum
  /// Bedienen. Für die Gruppenkasse gibt es nur [openTool].
  Widget toolList(String chatId, GroupTool tool);
  void openSection(String sectionId);

  /// Wechselt sofort zur Chatliste, etwa wenn gerade jemand über die Schulter
  /// schaut. Offene Seiten des Bereichs schließen sich.
  void leaveArea();
}
