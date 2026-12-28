# Externe Dienste

Bereiche können Daten aus Diensten verwenden, die der Nutzer selbst betreibt oder
auswählt, zum Beispiel Aufgaben aus Vikunja. Dieses Dokument beschreibt das
Schutzziel, den Aufbau und die Verwendung durch Plugins. Der Quelltext liegt in
`lib/src/services/`, die Schnittstelle für Plugins in
`lib/src/plugin/service_api.dart`.

## Schutzziele und Annahmen

1. Zugangsdaten und Adressen sind ausschließlich dem Dienstmodul bekannt. Ein
   Plugin erhält sie weder direkt noch in Fehlermeldungen.
2. Ein Zugriff setzt eine Einwilligung je Bereich und je Dienst voraus. Lesen und
   Ändern werden getrennt erteilt; voreingestellt ist Lesen.
3. Zugangsdaten werden nur an den Ursprung (Schema, Host, Port) übertragen, den der
   Nutzer eingegeben und bestätigt hat.
4. Weder Heimserver noch andere Teilnehmer erfahren, dass ein Dienst verbunden ist.

Plugins sind Teil des Programms und werden vor der Aufnahme geprüft. Die Trennung
begrenzt die Folgen von Fehlern; sie ist keine Sandbox gegen bösartigen Quelltext.
Ein Angreifer mit Zugriff auf das entsperrte Benutzerkonto des Geräts liegt
außerhalb der Betrachtung.

## Ablage

| Eintrag im Schlüsselbund | Inhalt |
| --- | --- |
| `services` | Name, Art und Host je Dienst sowie die Freigaben |
| `service-<Kennung>` | vollständige Adresse, Benutzername, Token oder App-Passwort, bestätigtes Zertifikat |

Ist kein Schlüsselbund erreichbar, weicht Simul auf Dateien aus, die nur der eigene
Benutzer lesen darf; der Dialog weist vor der Eingabe darauf hin. „Trennen“ und
„Abmelden“ löschen die Einträge. Der Token beim Dienst bleibt gültig, bis er dort
widerrufen wird. Das Ausschalten eines Bereichs entfernt dessen Freigaben.

## Verbindung

- HTTPS ist die Regel. Unverschlüsseltes HTTP ist nur zu Adressen privater Netze
  möglich (RFC 1918, RFC 4193, RFC 6598, Link-Local, Loopback) und erfordert eine
  Bestätigung. Geprüft wird die Adresse, zu der die Verbindung tatsächlich entsteht,
  bei jedem Aufbau. Eine Änderung der Namensauflösung führt daher zur Ablehnung.
- Bestätigt kein bekannter Aussteller das Zertifikat, zeigt Simul dessen
  SHA-256-Fingerabdruck. Nach der Bestätigung wird genau dieses Zertifikat
  akzeptiert; der Vergleich erfolgt vor dem Senden der ersten Anfrage. Ein
  erneuertes Zertifikat muss über „Zugangsdaten erneuern“ bestätigt werden.
- Umleitungen folgt Simul höchstens dreimal, nur bei `GET` und `PROPFIND` und nur
  innerhalb der bestätigten Adresse.
- Eine Anfrage endet nach 60 Sekunden oder bei mehr als 32 MB, gezählt nach dem
  Entpacken. Cookies werden nicht gespeichert, Anfragen nicht wiederholt.

## Erlaubte Anfragen

`lib/src/services/service_rules.dart` nennt je Dienst die zulässigen Kombinationen
aus Methode und Pfad (Positivliste). Endgültiges Löschen, Freigaben an Dritte,
Schlüssel- und Kontoverwaltung sind bei keinem Dienst enthalten. Bei CalDAV und
WebDAV setzt jede Änderung `If-Match` oder `If-None-Match: *` voraus, damit fremde
Änderungen nicht überschrieben werden; Sammlungen lassen sich nicht löschen.

| Dienst | Anmeldung | Pfade ab | Prüfstand |
| --- | --- | --- | --- |
| Vikunja ab 2.4 | API-Token | `/api/v2/` | gegen Vikunja 2.9.1 |
| Immich | API-Schlüssel | `/api/` | nachgestellter Server |
| CalDAV | App-Passwort | gefundener Pfad (RFC 6764) | nachgestellter Server |
| Kalender-Abo (ICS) | geheime Adresse | vollständige Adresse | nachgestellter Server |
| WebDAV | App-Passwort | eingegebener Ordner | nachgestellter Server |
| Valhalla, OSRM | keine | eingegebene Adresse | nachgestellter Server |
| MOTIS | keine | `/api/` | nachgestellter Server |
| Lichess | keine | eingegebene Adresse | nachgestellter Server |

Ein weiterer Dienst benötigt einen Eintrag in `ServiceKind`, einen in `specOf`, die
Erkennung in `ServiceSetup` und ein Symbol. Dienste, die eine OAuth-Weiterleitung
verlangen, werden nicht unterstützt.

## Verwendung im Plugin

```dart
@override
Set<PluginNeed> get needs => const {PluginNeed.services};

@override
List<ServiceUse> get services => const [
  ServiceUse(
    ServiceKind.vikunja,
    why: 'Zeigt deine Aufgaben und hakt sie ab. Vikunja erfährt nichts über '
        'deine Chats.',
    writes: true,
  ),
];
```

`why` erscheint in der Einwilligung. Der Satz nennt, was der Bereich liest, wozu er
es verwendet und was der Dienst dabei erfährt, etwa Start und Ziel einer Route.

```dart
final service = await host.connectService(context, ServiceKind.vikunja);
if (service == null) return;
final answer = await host.request(
  service.id,
  const ServiceRequest('tasks', query: {'per_page': '50'}),
);
if (answer.ok) read(answer.json);
```

- `host.services()` liefert die Freigaben als Strom. `ServiceGate` aus dem Baukasten
  zeigt ohne Freigabe den Knopf zum Verbinden.
- Ein Pfad ohne führenden Schrägstrich gilt ab der Schnittstelle, einer mit
  Schrägstrich ab dem Server (`href` in WebDAV und CalDAV).
- Jeder Status außer 401 ist eine Antwort. Eine `ServiceException` nennt den Grund:
  Bei `offline` lohnt ein späterer Versuch. Ist dabei `sent` gesetzt, kann die
  Änderung bereits ausgeführt sein; vor der Wiederholung ist nachzusehen.
- Hält ein Bereich Änderungen zurück, bis der Dienst erreichbar ist, nennt er
  sie in `SimulPlugin.unsent`. Simul weist darauf hin, bevor der Nutzer den
  Dienst trennt, die Freigabe zurücknimmt oder den Bereich ausschaltet. Stimmt
  er zu, ruft Simul `SimulPlugin.forgetService` auf; der Bereich löscht dort
  alles, was er von diesem Dienst zwischengespeichert hat. Beim
  Abmelden gehen sie ohne Hinweis verloren.
- Bei Vikunja ist `PUT` für Aufgaben, Projekte und Kommentare gesperrt, weil es
  alle Felder ersetzt; Änderungen gehen mit `PATCH`.
- Vikunja antwortet mit 401 auch dann, wenn dem Token nur das Recht für die
  betreffende Anfrage fehlt (geprüft mit 2.9.1). Ein einzelnes `unauthorized`
  bedeutet daher nicht, dass der Token insgesamt ungültig ist.

Regeln für Bereiche:

1. Inhalte aus Diensten gelangen nur auf ausdrückliche Handlung auf Tafeln oder in
   Gespräche, nicht selbsttätig.
2. Antworten stammen von außen. Jede Angabe wird geprüft, unbekannte werden
   übergangen.
3. Abgefragt wird, solange der Bereich offen ist oder der Nutzer es verlangt, nicht
   in kurzen Abständen im Hintergrund.
4. In der Ablage steht nur, was ohne Netz gebraucht wird.
5. Tests verwenden `FakePluginHost` (`serviceList`, `answer`, `requests`), nie echte
   Konten.

## Bilder aus Immich

Ist ein Immich verbunden, bietet `pickImages` es neben dem Gerät als Quelle an
(`lib/src/services/immich_picker.dart`). Die Auswahl führt Simul selbst; eine Freigabe
an den Bereich ist dafür nicht nötig. Der Bereich erhält ausschließlich die
gewählten Bilder als Kopie in der von Immich berechneten Vorschaugröße und erfährt
die Herkunft nicht. Archivierte und gesperrte Bilder werden nicht abgefragt. Einen
eigenen Zugriff auf Immich (`ServiceKind.immich`) benötigt ein Bereich nur, wenn er
ganze Alben anzeigen soll.

## Grenzen

- Ein Dienst im Heimnetz ist unterwegs nur über ein VPN erreichbar.
- CalDAV-Freigaben gelten für alle Kalender des verwendeten Zugangs. Eine
  Beschränkung auf einzelne Kalender ist nur beim Dienst selbst möglich.
- Liegen Anmeldung und Kalender auf verschiedenen Hosts, wie bei iCloud, schlägt die
  Verbindung fehl.
- Die Verwendung auf Android, iOS, macOS und Windows ist bislang nur übersetzt, nicht
  auf Geräten geprüft.
