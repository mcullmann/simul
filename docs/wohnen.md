# Bereich „Wohnen“

Der Bereich (`lib/src/plugins/living/`, Kennung `living`) vermittelt Wohnraum ohne
zentralen Dienst. Einträge liegen als Karten auf Wohnbrettern (Matrix-Räume), Suche,
Vergleich und Bewertung erfolgen ausschließlich auf dem Gerät.

## Einträge

| Art | Kennung | Inhalt |
| --- | --- | --- |
| Wohnung frei, Zimmer frei | `flat`, `room` | Miete, Größe, Merkmale, Bilder, freiwillige Energieangaben |
| Zwischenmiete | `sublet` | zusätzlich Anfang und Ende; der Eintrag endet spätestens mit dem Zeitraum |
| Wohnungstausch | `swap` | eigene Wohnung und Wunsch |
| Wohnung gesucht, Zimmer gesucht | `seekFlat`, `seek` | Ort, Umkreis, Höchstmiete, notwendige Merkmale |

Ein Eintrag gilt 30 Tage und lässt sich verlängern. Ältere Fassungen von Simul kennen
`flat` und `seekFlat` nicht und zeigen solche Einträge nicht an.

## Festlegungen

1. **Warmmiete.** Sie gilt nur als bekannt, wenn Nebenkosten einschließlich Heizung
   angegeben sind. Andernfalls erscheint ein Eintrag bei einer Suche nach Miete in
   einem eigenen Abschnitt und zählt nicht als Treffer.
2. **Währung.** In der Schweiz gelten Franken. Beträge verschiedener Währungen werden
   nicht verglichen.
3. **Fehlende Angaben** zählen beim Abgleich als nicht erfüllt.
4. **Grenzen für Zahlen** sind im Formular und beim Lesen dieselben (`Home`, `Energy`).
5. **Menge.** Je Person erscheinen höchstens 20 Einträge, beim Tausch zählen drei.

## Verfahren

**Tausch.** Aus Angebot und Wunsch entsteht ein gerichteter Graph. Gesucht werden Kreise
der Länge zwei und drei, die die eigene Wohnung enthalten, je Personenpaar höchstens
einer. Reservierte Wohnungen sind ausgenommen. Für einen Kreis zu dritt kann ein
gemeinsames Gespräch eröffnet werden; der Name der Gruppe nennt keine Beteiligten.

**Suchauftrag.** Gespeichert werden Auswahl und bereits bekannte Kennungen. Neue Treffer
werden gemeldet, solange Simul läuft, ohne Text aus fremden Einträgen. Eigene Gesuche
wirken wie ein Suchauftrag.

**Lockangebote.** Liegt die Kaltmiete je Quadratmeter unter 55 Prozent des mittleren
Werts von mindestens fünf anderen Personen im Umkreis von 15 km, erscheint eine Warnung.
Je Person zählt nur ihr mittlerer Wert, damit niemand allein den Maßstab setzt. Der Schwellenwert ist gesetzt, nicht empirisch bestimmt. Titel und Text
fremder Einträge werden zusätzlich auf bekannte Betrugsmuster geprüft.

## Zusage und Selbstauskunft

Zu- und Absagen sind Karten im verschlüsselten Gespräch. Nachträglich bearbeitete Karten
gelten nicht, da Kennung und Zeitpunkt beim Bearbeiten erhalten bleiben. Sammelabsagen
gehen einzeln hinaus. Maßgeblich ist der Inhalt des Gesprächs, nicht der lokale Stand: Wer
bereits eine Zusage oder Absage erhalten hat, auch von einem anderen eigenen Gerät, wird
übersprungen. Dafür werden je Gespräch bis zu zwanzig ältere Abschnitte nachgeladen.

Vor dem Entfernen eines Angebots fragt Simul, ob den noch Wartenden abgesagt werden soll.
Zusagen, Absagen und Angaben bleiben auch danach möglich; ob es um ein Angebot, ein Gesuch
oder einen Tausch ging, merkt sich das Gerät je Gespräch.

Ein Gespräch zum Tausch zu dritt trägt die zufälligen Kennungen der drei Einträge. Sie sind
für den Server lesbar und dienen dazu, dass alle Beteiligten dasselbe Gespräch finden.

Die Selbstauskunft folgt der Orientierungshilfe der Datenschutzkonferenz (Version 2.0,
Januar 2026) in drei Stufen:

| Stufe | Voraussetzung | Angaben |
| --- | --- | --- |
| Besichtigung | keine | Name, Anschrift, Wohnberechtigungsschein |
| Mietabsicht | eigene Erklärung, die Wohnung gesehen zu haben und mieten zu wollen | Personenzahl, Beruf, Arbeitgeber, Einkommensgrenze, Haustiere, Insolvenz, Räumungstitel |
| Zusage | zusätzlich eine gültige Zusage der anbietenden Person | geschwärzte Nachweise als Bild |

Angaben liegen auf dem Gerät und werden einzeln ausgewählt. Dass etwas weggelassen wurde,
ist für die empfangende Person nicht erkennbar. Unzulässige Fragen, etwa nach
Familienstand oder Herkunft, sind nicht vorgesehen.

## Datenschutz

| Angabe | Wer sie sieht |
| --- | --- |
| Eintrag | Mitglieder des Wohnbretts, auf öffentlichen Brettern jeder; Ort nur als Postleitzahlgebiet |
| Merkliste, Notizen, Suchaufträge, eigene Orte, Stand der Anfragen, Selbstauskunft | nur dieses Gerät, verschlüsselt abgelegt |
| Gespräche, Zusagen, gesendete Angaben | die beteiligten Personen; der Server kennt die Beteiligten, nicht den Inhalt |

Entfernungen sind Luftlinien. Fahrzeitdienste werden nicht genutzt, da sie Wohn- und
Arbeitsort erführen. Nichts wird selbsttätig gelöscht: 90 Tage nach einer Absage erinnert
Simul daran, Gespräche mit Abgesagten zu verlassen. „Alles Gemerkte löschen“ entfernt auch
die Kennungen bereits gemeldeter Einträge und hinterlässt nur einen Zeitpunkt, damit ältere
Treffer nicht erneut gemeldet werden.

## Grenzen

- Gesendetes lässt sich nicht sicher zurückholen.
- Die Muster gegen Betrug sind weder vollständig noch frei von Fehlalarmen.
- Angaben zu Vermieter, Zustimmung und Energieausweis werden nicht geprüft.
- Rechtshinweise ersetzen keine Beratung und sind vor einer Veröffentlichung fachlich zu
  prüfen.
- Ein Kalendereintrag für Besichtigungen und das Zusammenleben (Putzplan, Einkauf,
  Ausgaben) sind noch nicht enthalten.

## Prüfung

`test/plugins/living_test.dart` prüft gegen die Attrappe, `integration_test/people_test.dart`
mit drei Konten gegen den lokalen Testserver: Eintrag, Anfragen, Zusage, Angaben, Absage
nach dem Entfernen des Eintrags. Auf echten Geräten wurde nicht geprüft.
