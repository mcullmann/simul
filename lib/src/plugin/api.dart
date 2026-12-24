/// Die Schnittstelle für Plugins.
///
/// Ein Plugin ist ein eigener Bereich in Simul, etwa Kleinanzeigen. Es kennt nur
/// diese Datei: Private Chats, Kontakte und andere Plugins kommen darin nicht
/// vor, deshalb kann ein Plugin sie auch nicht anfassen. Anleitung und Beispiel
/// stehen in `docs/plugins.md`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

export '../emoji/emoji_text.dart' show EmojiText;
export '../skin/skin.dart' show SkinTokens, SkinContext;
export '../skin/widgets.dart' show CountBadge, EmptyHint, MenuArea, MenuLine;

/// Was ein Plugin darf. Es nennt alles vorab, Simul zeigt es vor dem
/// Einschalten und lehnt ab, was nicht genannt ist.
enum PluginNeed {
  /// Öffentliche Tafeln finden, betreten, anlegen und beschreiben.
  boards,

  /// Gespräche im eigenen Postfach beginnen und führen.
  chats,

  /// Kurze, verschlüsselte Zeichen an einzelne Personen senden, ohne Gespräch.
  signals,

  /// Bilder auswählen lassen. Das Plugin sieht nur die gewählten.
  pictures,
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

  /// Meldungen und Startseite nennen anfangs weder Namen noch Inhalte.
  bool get discreet => false;

  /// Was andere sehen können und was der Server erfährt, in einfachen Worten.
  /// Steht vor dem Einschalten.
  String get privacyNote;

  /// Läuft einmal an, sobald Simul läuft und das Plugin eingeschaltet ist.
  void start(PluginHost host) {}

  /// Beim Ausschalten oder Abmelden.
  void stop(PluginHost host) {}

  /// Die Seiten des Bereichs. Die erste ist die Startseite. Das Postfach hängt
  /// Simul selbst an.
  List<PluginSection> get sections;

  /// Eine Karte im Gespräch, zum Beispiel ein Preisvorschlag. Ohne eigene
  /// Darstellung erscheint [PluginCard.text].
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      null;

  /// Steht über einem Gespräch, zum Beispiel die Anzeige, um die es geht.
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => null;

  /// Zusätzliche Knöpfe über dem Eingabefeld eines Gesprächs.
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) =>
      const [];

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

/// Fehler mit einem Text, der so angezeigt werden kann.
class PluginException implements Exception {
  const PluginException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PluginUser {
  const PluginUser({required this.id, required this.name, this.picture});

  final String id;
  final String name;

  /// Für [PluginHost.avatar].
  final String? picture;
}

/// Ein Ort mit Postleitzahl in Deutschland, Österreich oder der Schweiz. Die
/// Koordinaten sind die Mitte des Postleitzahlgebiets.
class PluginPlace {
  const PluginPlace({
    required this.postcode,
    required this.name,
    required this.country,
    required this.lat,
    required this.lon,
    this.region,
  });

  final String postcode;
  final String name;

  /// `DE`, `AT` oder `CH`.
  final String country;

  /// Bundesland oder Kanton.
  final String? region;
  final double lat;
  final double lon;

  /// Entfernung in Kilometern, Luftlinie.
  double distanceTo(PluginPlace other) {
    double half(double from, double to) =>
        math.pow(math.sin((to - from) * math.pi / 360), 2).toDouble();
    double cos(double degrees) => math.cos(degrees * math.pi / 180);
    final h =
        half(lat, other.lat) + cos(lat) * cos(other.lat) * half(lon, other.lon);
    return 2 * 6371 * math.asin(math.min(1, math.sqrt(h)));
  }
}

/// Wer eine Tafel findet und liest.
enum BoardAccess {
  /// Jeder findet und liest sie, sie ist nicht verschlüsselt.
  open,

  /// Jeder findet sie und kann beitreten, der Inhalt ist verschlüsselt.
  sealed,

  /// Nur auf Einladung, verschlüsselt, in keinem Verzeichnis.
  closed,
}

/// Eine Tafel: ein öffentlicher Raum, auf dem Karten stehen. Jeder kann sie
/// finden und lesen, sie ist nicht verschlüsselt.
class PluginBoard {
  const PluginBoard({
    required this.id,
    required this.name,
    this.about = '',
    this.members = 0,
    this.data = const {},
    this.joined = true,
    this.server,
    this.access = BoardAccess.open,
    this.invited = false,
    this.canModerate = false,
    this.kind,
  });

  final BoardAccess access;

  /// Jemand hat eingeladen, beigetreten ist man noch nicht.
  final bool invited;

  /// Darf fremde Karten entfernen.
  final bool canModerate;
  final String? kind;
  final String id;
  final String name;
  final String about;
  final int members;

  /// Eigene Angaben des Plugins, etwa die Region. Bei gefundenen, noch nicht
  /// betretenen Tafeln leer.
  final Map<String, dynamic> data;
  final bool joined;

  /// Über diesen Server geht der Beitritt.
  final String? server;
}

/// Ein Gespräch zu zweit im Postfach des Plugins, Ende-zu-Ende verschlüsselt.
class PluginChat {
  const PluginChat({
    required this.id,
    required this.name,
    this.peer,
    this.about = const {},
    this.isRequest = false,
    this.unread = 0,
    this.lastText,
    this.lastAt,
  });

  final String id;
  final String name;

  /// Matrix-ID des Gegenübers.
  final String? peer;

  /// Was beim Beginn mitgegeben wurde. Der Server kann es lesen. Bei Anfragen
  /// ist es bis zum Annehmen leer.
  final Map<String, dynamic> about;

  /// Jemand möchte schreiben, angenommen ist es noch nicht.
  final bool isRequest;
  final int unread;
  final String? lastText;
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
  final DateTime at;
  final bool isOwn;
  final bool edited;

  /// Noch nicht beim Server.
  final bool pending;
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

  // Tafeln, braucht [PluginNeed.boards].

  /// Die betretenen Tafeln, bei jeder Änderung neu.
  Stream<List<PluginBoard>> boards();

  /// Sucht im Verzeichnis von [server], sonst in dem des eigenen. Leer listet
  /// alle.
  Future<List<PluginBoard>> findBoards(
    String query, {
    String? server,
    String? kind,
  });
  Future<String> createBoard(
    String name, {
    String about = '',
    Map<String, dynamic> data = const {},
    BoardAccess access = BoardAccess.open,
    String? kind,
  });
  Future<void> inviteToBoard(String boardId, String userId);
  Future<void> joinBoard(PluginBoard board);
  Future<void> leaveBoard(String boardId);

  // Karten auf Tafeln und in Gesprächen.

  /// Die Karten eines Raums, älteste zuerst, bei jeder Änderung neu. Anfangs
  /// nur die jüngsten, mehr holt [loadOlder].
  Stream<List<PluginCard>> cards(String roomId);

  /// `true` heißt: Der Anfang ist erreicht.
  Future<bool> loadOlder(String roomId);
  Future<void> post(String roomId, CardDraft draft);

  /// Ersetzt eine eigene Karte. Die alte Fassung bleibt für den Server und für
  /// andere Clients auffindbar.
  Future<void> edit(String roomId, String cardId, CardDraft draft);

  /// Entfernt eine eigene Karte für alle.
  Future<void> remove(String roomId, String cardId);

  /// Meldet eine Karte dem Betreiber des eigenen Servers.
  Future<void> report(String roomId, String cardId, String reason);
  Future<Uint8List> image(PluginImage image, {bool preview = true});

  // Gespräche, braucht [PluginNeed.chats].

  /// Alle Gespräche und Anfragen dieses Bereichs, das Neueste zuerst.
  Stream<List<PluginChat>> chats();

  /// Beginnt ein Gespräch oder liefert das vorhandene mit derselben Person und
  /// demselben [about]. [about] kann der Server lesen: nichts Persönliches
  /// hineinschreiben. [first] geht verschlüsselt als erste Nachricht mit, aber
  /// nur in ein neues Gespräch.
  Future<String> startChat(
    String userId, {
    Map<String, dynamic> about = const {},
    CardDraft? first,
  });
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

  /// Liefert, was [write] unter [key] abgelegt hat.
  Future<Object?> read(String key);

  /// [value] muss sich als JSON schreiben lassen. `null` entfernt den Eintrag.
  Future<void> write(String key, Object? value);

  /// Orte zu einer Postleitzahl oder einem Namen, das Passendste zuerst. Gesucht
  /// wird auf dem Gerät, niemand erfährt davon.
  Future<List<PluginPlace>> places(String query);

  // Oberfläche.

  /// Lässt Bilder wählen, braucht [PluginNeed.pictures]. Leer: abgebrochen.
  Future<List<NewImage>> pickImages();

  /// Ein Bild aus einer Karte, mit Platzhalter beim Laden.
  Widget picture(PluginImage image, {BoxFit fit = BoxFit.cover});

  /// Das Profilbild oder der Anfangsbuchstabe.
  Widget avatar(PluginUser user, {double size = 44});

  /// Meldet etwas nach den Einstellungen des Bereichs.
  Future<void> notify(String text);
  void openChat(String chatId);
  void openSection(String sectionId);
}
