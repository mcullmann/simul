# Standorte

Über **+** und „Standort“ lässt sich ein Ort in jeden Chat und jede
Unterhaltung stellen. Es gibt zwei Wege:

- **Wo ich gerade bin** fragt das Gerät einmal nach seinem Ort. Im Hintergrund
  läuft nichts mit, und eine fortlaufende Freigabe gibt es nicht.
- **Koordinaten oder Kartenlink** nimmt Dezimalgrad, Grad mit Minuten und
  Sekunden, `geo:`-Adressen und die langen Links von OpenStreetMap, Google Maps
  und Apple Karten. Verkürzte Links enthalten den Ort nicht. Simul löst sie
  nicht auf, weil es dafür den Kartendienst fragen müsste.

„Nur ungefähr“ rundet auf Hundertstel Grad, also auf etwa einen Kilometer. Die
genaue Lage verlässt das Gerät dann nicht.

## Format

Ein Standort ist eine gewöhnliche Matrix-Nachricht vom Typ `m.location` mit
einer `geo:`-Adresse nach RFC 5870 und den Feldern aus MSC3488: `m.self` für den
Ort des Absenders, `m.pin` für einen gezeigten Ort. Der Ersatztext enthält einen
Link auf OpenStreetMap. In verschlüsselten Chats sieht der Server weder Ort noch
Bezeichnung. Der Kern (`rust/src/core/location.rs`) prüft empfangene Angaben;
liegt ein Ort nicht auf der Erde, erscheint die Nachricht als nicht anzeigbar.

## Datenschutz

Im Verlauf stehen Koordinaten statt einer Kartenvorschau. Eine Vorschau müsste
Kartenkacheln laden, und der Kartendienst erführe von jedem Leser Adresse und
Ort. „In Karte öffnen“ ruft OpenStreetMap im Browser auf und verrät dem Dienst
den Ort erst in diesem Moment.

## Ortung je Plattform

| Plattform | Quelle |
|---|---|
| Android | Ortung des Systems. Googles geschlossene Bibliothek ist in `android/app/build.gradle.kts` ausgeschlossen. |
| iOS, macOS | Core Location |
| Windows | Windows-Ortungsdienst |
| Linux | GeoClue über D-Bus. Fehlt der Dienst oder lehnt er ab, bleiben Koordinaten und Kartenlinks. |

## Geprüft und ungeprüft

Geprüft sind Senden, Empfangen, Weiterleiten und Unterhaltungen gegen den
Testserver sowie die Ortung unter Linux gegen einen nachgebildeten
GeoClue-Dienst und ohne D-Bus. Ungeprüft sind die Ortung auf echten Geräten und
die Darstellung in anderen Clients.
