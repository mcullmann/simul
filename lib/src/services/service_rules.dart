import '../plugin/service_api.dart';

/// Wie sich Simul bei einem Dienst anmeldet.
enum ServiceLogin {
  /// `Authorization: Bearer …`
  bearer,

  /// `x-api-key: …`
  apiKey,

  /// Benutzername und App-Passwort.
  basic,

  /// Die Adresse selbst ist das Geheimnis.
  address,
  none,
}

/// Was ein Bereich darf: Methoden und ein Pfad ab der Schnittstelle. Darin
/// steht `#` für eine Zahl, `*` für einen Teil und `**` für alles darunter.
class ServiceRule {
  const ServiceRule(this.methods, this.path);

  final String methods;
  final String path;

  bool allows(String method, String path) =>
      methods.split(' ').contains(method) && _matches(path);

  bool _matches(String given) {
    final want = path.split('/');
    final have = given.split('/');
    for (var i = 0; i < want.length; i++) {
      if (want[i] == '**') return true;
      if (i >= have.length) return false;
      final fits = switch (want[i]) {
        '#' => RegExp(r'^[0-9]+$').hasMatch(have[i]),
        '*' => have[i].isNotEmpty,
        final fixed => fixed == have[i],
      };
      if (!fits) return false;
    }
    return want.length == have.length;
  }
}

class ServiceSpec {
  const ServiceSpec({
    required this.login,
    required this.read,
    this.write = const [],
    this.api = '',
    this.oldApis = const [],
    required this.probe,
    this.hint = '',
    this.guarded = false,
    this.usual = '',
  });

  final ServiceLogin login;

  /// Hängt an der Adresse, die der Nutzer eingibt.
  final String api;

  /// Endungen, die Nutzer aus der Anleitung des Dienstes mitkopieren.
  final List<String> oldApis;
  final List<ServiceRule> read;
  final List<ServiceRule> write;

  /// Prüft nach dem Eingeben, ob die Zugangsdaten stimmen.
  final ServiceRequest probe;

  /// Woher die Zugangsdaten kommen und welche Rechte genügen.
  final String hint;

  /// Schreiben nur mit If-Match oder If-None-Match, damit niemand fremde
  /// Änderungen überschreibt.
  final bool guarded;

  /// Die übliche Adresse. Sie steht schon da und lässt sich ändern.
  final String usual;

  bool canRead(String method, String path) =>
      read.any((rule) => rule.allows(method, path));

  bool canWrite(String method, String path) =>
      write.any((rule) => rule.allows(method, path));
}

const _findCalendars =
    '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
    '<d:current-user-principal/></d:prop></d:propfind>';

const _davProbe = ServiceRequest(
  '',
  method: 'PROPFIND',
  headers: {'depth': '0', 'content-type': 'application/xml; charset=utf-8'},
);

/// Endgültiges Löschen, Freigaben, Schlüssel und Kontoverwaltung stehen bei
/// keinem Dienst in der Liste. Was fehlt, lehnt Simul ab.
ServiceSpec specOf(ServiceKind kind) => switch (kind) {
  ServiceKind.vikunja => const ServiceSpec(
    login: ServiceLogin.bearer,
    api: 'api/v2/',
    oldApis: ['api/v1', 'api/v2'],
    probe: ServiceRequest('projects', query: {'per_page': '1'}),
    hint:
        'Ab Vikunja 2.4. In Vikunja unter Einstellungen, API-Tokens einen '
        'Token anlegen. Zum Lesen genügen die Leserechte für Projekte und '
        'Aufgaben.',
    read: [
      ServiceRule('GET', 'info'),
      ServiceRule('GET', 'projects'),
      ServiceRule('GET', 'projects/#'),
      ServiceRule('GET', 'projects/#/tasks'),
      ServiceRule('GET', 'projects/#/views'),
      ServiceRule('GET', 'projects/#/views/#/tasks'),
      ServiceRule('GET', 'projects/#/views/#/buckets/tasks'),
      ServiceRule('GET', 'projects/#/users/search'),
      ServiceRule('GET', 'tasks'),
      ServiceRule('GET', 'tasks/#'),
      ServiceRule('GET', 'tasks/#/labels'),
      ServiceRule('GET', 'tasks/#/assignees'),
      ServiceRule('GET', 'tasks/#/comments'),
      ServiceRule('GET', 'labels'),
    ],
    // `tasks/#` löschen heißt in den Papierkorb legen. `tasks/deleted` leert
    // ihn, darum hier überall Zahlen. PUT fehlt bei Aufgaben und Projekten, weil
    // es alle Felder ersetzt: Was ein Bereich nicht kennt, wäre gelöscht.
    write: [
      ServiceRule('POST', 'projects'),
      ServiceRule('PATCH', 'projects/#'),
      ServiceRule('POST', 'projects/#/tasks'),
      ServiceRule('PATCH DELETE', 'tasks/#'),
      ServiceRule('POST', 'tasks/#/restore'),
      ServiceRule('PUT', 'tasks/#/position'),
      ServiceRule('POST', 'tasks/#/labels'),
      ServiceRule('DELETE', 'tasks/#/labels/#'),
      ServiceRule('POST', 'tasks/#/assignees'),
      ServiceRule('DELETE', 'tasks/#/assignees/#'),
      ServiceRule('POST', 'tasks/#/relations'),
      ServiceRule('DELETE', 'tasks/#/relations/*/#'),
      ServiceRule('POST', 'tasks/#/comments'),
      ServiceRule('PATCH DELETE', 'tasks/#/comments/#'),
      ServiceRule('POST', 'labels'),
    ],
  ),
  ServiceKind.immich => const ServiceSpec(
    login: ServiceLogin.apiKey,
    api: 'api/',
    oldApis: ['api'],
    probe: ServiceRequest('api-keys/me'),
    hint:
        'In Immich unter Kontoeinstellungen, API-Schlüssel einen Schlüssel '
        'anlegen. Zum Lesen genügen asset.read, asset.view, asset.download '
        'und album.read.',
    read: [
      ServiceRule('GET', 'server/version'),
      ServiceRule('GET', 'albums'),
      ServiceRule('GET', 'albums/*'),
      ServiceRule('GET', 'assets/*'),
      ServiceRule('GET', 'assets/*/thumbnail'),
      ServiceRule('GET', 'assets/*/original'),
      ServiceRule('GET', 'memories'),
      ServiceRule('POST', 'search/metadata'),
      ServiceRule('POST', 'search/smart'),
    ],
    write: [
      ServiceRule('POST', 'albums'),
      ServiceRule('PUT', 'albums/*/assets'),
      ServiceRule('POST', 'assets'),
    ],
  ),
  ServiceKind.caldav => ServiceSpec(
    login: ServiceLogin.basic,
    guarded: true,
    probe: ServiceRequest(
      '',
      method: 'PROPFIND',
      headers: _davProbe.headers,
      body: _findCalendars.codeUnits,
    ),
    hint:
        'Zum Beispiel Nextcloud, Radicale oder Baïkal. Nimm ein '
        'App-Passwort, nicht das Passwort deines Kontos. In Nextcloud steht '
        'es unter Einstellungen, Sicherheit.',
    read: const [ServiceRule('GET PROPFIND REPORT', '**')],
    write: const [ServiceRule('PUT DELETE', '**')],
  ),
  ServiceKind.ics => const ServiceSpec(
    login: ServiceLogin.address,
    probe: ServiceRequest(''),
    hint:
        'Die Adresse eines Kalenders, oft mit .ics am Ende. Wer sie kennt, '
        'kann den Kalender lesen, darum behandelt Simul sie wie ein Passwort.',
    read: [ServiceRule('GET', '')],
  ),
  ServiceKind.webdav => const ServiceSpec(
    login: ServiceLogin.basic,
    guarded: true,
    probe: _davProbe,
    hint:
        'Die Adresse des Ordners, den Simul sehen soll, in Nextcloud '
        '/remote.php/dav/files/ und dein Benutzername. Nimm ein '
        'App-Passwort.',
    read: [ServiceRule('GET PROPFIND', '**')],
    write: [ServiceRule('PUT', '**')],
  ),
  ServiceKind.valhalla => const ServiceSpec(
    login: ServiceLogin.none,
    probe: ServiceRequest('status'),
    hint: 'Der Dienst erfährt Start und Ziel jeder Anfrage.',
    read: [
      ServiceRule('GET', 'status'),
      ServiceRule('GET POST', 'route'),
      ServiceRule('GET POST', 'sources_to_targets'),
    ],
  ),
  ServiceKind.osrm => const ServiceSpec(
    login: ServiceLogin.none,
    probe: ServiceRequest('nearest/v1/driving/9.36,52.1'),
    hint: 'Der Dienst erfährt Start und Ziel jeder Anfrage.',
    read: [
      ServiceRule('GET', 'nearest/v1/*/*'),
      ServiceRule('GET', 'route/v1/*/*'),
      ServiceRule('GET', 'table/v1/*/*'),
    ],
  ),
  ServiceKind.motis => const ServiceSpec(
    login: ServiceLogin.none,
    api: 'api/',
    oldApis: ['api'],
    probe: ServiceRequest('v1/geocode', query: {'text': 'Hannover'}),
    hint: 'Der Dienst erfährt Start und Ziel jeder Anfrage.',
    read: [
      ServiceRule('GET', '*/plan'),
      ServiceRule('GET', '*/geocode'),
      ServiceRule('GET', '*/reverse-geocode'),
      ServiceRule('GET', '*/stoptimes'),
    ],
  ),
  // Nur ohne Konto: Partien anderer, Nachrichten und Profile fehlen bewusst.
  ServiceKind.lichess => const ServiceSpec(
    login: ServiceLogin.none,
    usual: 'https://lichess.org',
    probe: ServiceRequest('api/users/status', query: {'ids': 'lichess'}),
    hint:
        'Ohne Konto. Lichess erfährt deine IP-Adresse, wann du eine Partie '
        'anlegst und die Bedenkzeit.',
    read: [ServiceRule('GET', 'api/users/status')],
    write: [ServiceRule('POST', 'api/challenge/open')],
  ),
};
