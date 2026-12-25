/// Externe Dienste, wie ein Plugin sie sieht. Gehört zu `api.dart`.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Dienste, die Simul anbinden kann. Was ein Bereich dort lesen und ändern
/// darf, steht in `lib/src/services/service_rules.dart`.
enum ServiceKind {
  vikunja('Vikunja', 'Aufgaben'),
  immich('Immich', 'Fotos'),
  caldav('CalDAV', 'Kalender'),
  ics('Kalender-Abo (ICS)', 'Termine, nur lesen'),
  webdav('WebDAV', 'Dateien'),
  valhalla('Valhalla', 'Wege und Fahrzeiten'),
  osrm('OSRM', 'Wege und Fahrzeiten'),
  motis('MOTIS', 'Bus und Bahn'),
  lichess('Lichess', 'Schach');

  const ServiceKind(this.label, this.about);

  final String label;
  final String about;
}

/// Wofür ein Plugin einen Dienst braucht.
class ServiceUse {
  const ServiceUse(this.kind, {required this.why, this.writes = false});

  final ServiceKind kind;

  /// Ein Satz für die Einwilligung: was der Bereich liest, was er damit tut
  /// und was der Dienst dabei erfährt.
  final String why;

  /// Ob der Bereich dort auch etwas ändern möchte. Der Nutzer erlaubt das
  /// getrennt vom Lesen.
  final bool writes;
}

/// Ein Dienst, den der Nutzer für diesen Bereich freigegeben hat. Adresse und
/// Zugangsdaten kennt nur Simul.
class PluginService {
  const PluginService({
    required this.id,
    required this.kind,
    required this.name,
    this.canWrite = false,
  });

  final String id;
  final ServiceKind kind;

  /// So hat der Nutzer ihn genannt.
  final String name;
  final bool canWrite;

  @override
  bool operator ==(Object other) =>
      other is PluginService &&
      other.id == id &&
      other.kind == kind &&
      other.name == name &&
      other.canWrite == canWrite;

  @override
  int get hashCode => Object.hash(id, kind, name, canWrite);
}

/// Eine Anfrage an einen Dienst.
class ServiceRequest {
  const ServiceRequest(
    this.path, {
    this.method = 'GET',
    this.query = const {},
    this.headers = const {},
    this.body,
  });

  /// Mit [json] als Rumpf.
  ServiceRequest.json(
    String method,
    String path,
    Object? json, {
    Map<String, Object> query = const {},
    Map<String, String> headers = const {},
  }) : this(
         path,
         method: method,
         query: query,
         headers: {'content-type': 'application/json', ...headers},
         body: utf8.encode(jsonEncode(json)),
       );

  final String method;

  /// Ohne führenden Schrägstrich ab der Schnittstelle des Dienstes, etwa
  /// `tasks/12`. Mit Schrägstrich ab dem Server, wie `href` in CalDAV.
  /// Sonderzeichen in einzelnen Teilen vorher mit [Uri.encodeComponent]
  /// schützen, den Abfrageteil nach [query].
  final String path;

  /// Werte sind Texte oder Listen von Texten.
  final Map<String, Object> query;

  /// Möglich sind nur Accept, Content-Type, Depth, If-Match, If-None-Match und
  /// Prefer. Die Anmeldung setzt Simul.
  final Map<String, String> headers;
  final List<int>? body;
}

/// Was ein Dienst geantwortet hat, auch wenn er ablehnt. Der Inhalt stammt von
/// außen: jede Angabe prüfen.
class ServiceAnswer {
  const ServiceAnswer(this.status, this.bytes, [this.headers = const {}]);

  final int status;
  final Uint8List bytes;

  /// Namen in Kleinbuchstaben, nur unverfängliche wie `etag` oder
  /// `retry-after`.
  final Map<String, String> headers;

  bool get ok => status >= 200 && status < 300;

  String get text => utf8.decode(bytes, allowMalformed: true);

  /// Der Inhalt als JSON oder `null`, wenn er keines ist.
  Object? get json {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}

/// Warum ein Dienst nicht geantwortet hat.
enum ServiceTrouble {
  /// Kein Netz, der Dienst ist nicht erreichbar oder zu langsam.
  offline,

  /// Der Dienst nimmt die Zugangsdaten nicht an (Status 401). Vikunja antwortet
  /// auch so, wenn dem Token nur das Recht für diese eine Anfrage fehlt.
  unauthorized,

  /// Der Nutzer hat die Freigabe zurückgenommen oder nie erteilt.
  revoked,

  /// Die Antwort oder die Anfrage ist größer als erlaubt.
  tooLarge,

  /// Simul lehnt die Anfrage ab, etwa wegen des Pfades oder des Zertifikats.
  refused,
}
