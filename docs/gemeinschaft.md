# Bereiche für Gruppen

Gegenstand sind fünf mitgelieferte Plugins: Familie, Verein, Treffen, Mitspieler
und Mitfahren. Sie setzen auf der Schnittstelle in `docs/plugins.md` auf und
benötigen keinen zentralen Dienst. Einträge liegen in verschlüsselten
Matrix-Räumen, Suche und Abgleich laufen auf dem Gerät.

## Gemeinsame Grundsätze

1. Die Reihenfolge ist zeitlich oder selbst gewählt, nie nach Beliebtheit
   berechnet.
2. Listen enden. Angebote verschwinden nach ihrem Beginn, Gesuche laufen ab.
3. Es gibt keine Serien, Abzeichen oder Aufforderungen zur Rückkehr. Gemeldet
   werden nur Anfragen, Antworten, Mitteilungen und Termine des Folgetags.
4. Es gibt keine öffentlichen Zähler und keine Bewertungen zu Personen.
5. Eigenes lässt sich als Text kopieren und entfernen (`OwnData`).

## Übersicht

| Bereich | Kennung | Grundlage | Zweck |
| --- | --- | --- | --- |
| Familie | `family` | Kreis | Kalender, Listen, Essensplan, Fotos und Wichtiges zum Nachschlagen, ohne Ortung |
| Verein | `club` | Kreis | Aushang, Termine mit Zusagen, Schichten, Abstimmungen, Kasse, Gruppen und Ämter |
| Treffen | `meetups` | Runde | wenige Personen, ein Anlass, ein Ort |
| Mitspieler | `players` | Runde | Brettspiel, Sport und Computerspiel nach Zeit und Können |
| Mitfahren | `rides` | Runde | einmalige und regelmäßige Fahrten |

Zwei Grundlagen tragen alle fünf Bereiche. Ein **Kreis** ist eine dauerhafte Gruppe
bekannter Personen. Eine **Runde** ist ein einmaliges oder regelmäßiges Vorhaben, für
das noch Personen gesucht werden.

## Kreis (`lib/src/plugin/kit/circle/`)

### Aufbau

Ein Kreis besteht aus zwei Räumen: einer Tafel, die nur Eingeladene betreten können,
und einem Gruppengespräch. Die Tafel nennt die Kennung des Gesprächs. Einladung,
Ausschluss und Aufsicht gelten jeweils für beide Räume. Wer der Tafel beigetreten
ist, nimmt die Einladung in das zugehörige Gespräch selbsttätig an.

### Gemeinsam änderbare Einträge

`AreaStore` lässt Änderungen nur durch die Person zu, die einen Eintrag eingestellt
hat. Kalender und Einkaufsliste erfordern dagegen, dass mehrere Personen denselben
Eintrag ändern. `CircleStore` verfährt wie folgt:

- Jeder Eintrag trägt eine Kennung und einen Zeitstempel. Eine Änderung ist eine neue
  Karte mit derselben Kennung.
- Gültig ist die Karte mit dem jüngsten Zeitstempel. Bei Gleichstand entscheiden der
  Zeitpunkt des Eintreffens und zuletzt die Kennung der Karte, sodass alle Geräte zum
  selben Ergebnis kommen.
- Zeitstempel in der Zukunft werden auf den Zeitpunkt des Eintreffens begrenzt. Eine
  falsch gehende Uhr kann einen Eintrag daher nicht dauerhaft festschreiben.
- Gelöschtes wird durch eine Karte mit dem Merkmal `gone` ersetzt, sofern ältere
  Fassungen bestehen. Andernfalls würden diese wieder gültig.
- Überholte Karten entfernt das Gerät der Person, die sie eingestellt hat.

Ändern zwei Personen denselben Eintrag gleichzeitig, bleibt nur die jüngere Fassung
erhalten. Eine Zusammenführung einzelner Felder findet nicht statt.

### Vertrauen

In der Familie zählen Karten aller Mitglieder. Im Verein zählen Termine,
Mitteilungen, Gruppen und Ämter nur, wenn die einstellende Person zum Zeitpunkt der
Anzeige die Aufsicht innehat. Die Prüfung erfolgt auf dem Gerät jedes Mitglieds. Wird
jemandem die Aufsicht entzogen, stellt das Gerät der entziehenden Person dessen
gültige Einträge zuvor unter eigenem Namen erneut ein.

### Kalender

Tag und Uhrzeit gelten ohne Zeitzone: Ein Termin um 19 Uhr bleibt auch nach einer
Zeitumstellung um 19 Uhr. Wiederholungen werden bei der Anzeige berechnet, ausfallende
Tage einzeln vermerkt. Zu- und Absagen beziehen sich auf einen Tag eines Termins, sind
für alle Mitglieder sichtbar und werden nach 60 Tagen entfernt.

### Verein: Schichten, Abstimmung und Kasse

Diese drei Funktionen verwenden Helferliste, Umfrage und Kasse des Gruppengesprächs.
Der Bereich sammelt sie an einer Stelle. Simul berechnet Auslagen und Ausgleich; Geld
bewegt Simul dabei nicht. Eine Buchführung im Sinne des Vereins- oder Steuerrechts
ersetzt die Kasse nicht.

## Runde (`lib/src/plugin/kit/rounds/`)

### Ablauf

| Schritt | Ort | Inhalt | Lesbar für |
| --- | --- | --- | --- |
| Angebot (`round`) | Tafel | Titel, Zeit, Plätze, Postleitzahlgebiet | Mitglieder der Tafel |
| Gesuch (`wish`) | Tafel | Interesse, Zeiten, Umkreis | Mitglieder der Tafel |
| Anfrage (`ask`) | Zeichen | Kennung, Nachricht, Zahl der Plätze | anbietende Person |
| Einladung (`invite`) | Zeichen | Kennung | eingeladene Person |
| Absage (`no`, `out`) | Zeichen | Kennung | Gegenseite |
| Zusage | Einladung in eine Gruppe | Bezug auf die Runde | Gruppe |
| Treffpunkt (`meet`) | Gruppe | genauer Ort, Hinweise | Gruppe |

Ein Zeichen ist eine verschlüsselte Nachricht von Gerät zu Gerät außerhalb eines
Raums. Der genaue Treffpunkt steht zu keinem Zeitpunkt auf der Tafel. Vor jeder
Zusage steht eine Entscheidung der anbietenden Person; eine Ausnahme bilden Personen,
die sie zuvor selbst eingeladen hat.

Bei jeder Zusage wird der Treffpunkt neu gesendet und die vorherige Fassung entfernt.
Auf diese Weise ist er auch für später Hinzugekommene lesbar. Die Zahl der vergebenen
Plätze folgt aus den Mitgliedern der Gruppe. Verlässt jemand die Gruppe, wird der Platz
frei, sobald das Gerät der anbietenden Person verbunden ist.

### Ende einer Runde

Einmalige Angebote verschwinden nach dem Beginn von der Tafel, regelmäßige an ihrem
Ablaufdatum. Beim Treffen fragt die Gruppe nach dem Abend, wer verbunden bleiben
möchte. Solange nicht alle
zugestimmt haben, nennt die Gruppe die offenen Antworten; ablehnen heißt, sie zu
verlassen. Simul entfernt niemanden ohne dessen
Zutun, weil dafür ein zentraler Dienst erforderlich wäre.

### Mitfahren: Strecke, Suche und Anfrage

Eine Fahrt besteht aus der Hinfahrt und, falls angegeben, der Rückfahrt am selben Tag.
Beide Richtungen werden getrennt verglichen; eine Suche in Gegenrichtung findet daher die
Rückfahrt. Für Einstieg und Ausstieg wird jede Stelle der Strecke geprüft, und es gilt die
mit dem kleinsten Umweg. Überschreitet er den vom Fahrer erlaubten Wert, erscheint die
Fahrt nicht.

| Angabe | Ort | Lesbar für |
| --- | --- | --- |
| Start, Ziel, Zwischenhalte als Postleitzahlgebiet | Tafel | Mitglieder der Tafel |
| laufende und gemerkte Suche | Ablage des Geräts | niemanden sonst |
| Einstieg, Ausstieg, Richtung, Wochentage (`more` in `ask`) | Zeichen | anbietende Person |
| Abfahrtsort, Auto und Kennzeichen | Gruppe | Gruppe |

Eine gemerkte Suche vergleicht neue Fahrten auf dem Gerät und meldet jede einmal. Sie
setzt voraus, dass Simul läuft. Ein Gesuch steht dagegen auf der Tafel und ermöglicht
Einladungen.

Fahrzeiten sind Schätzungen aus der geschätzten Streckenlänge: die ersten 20 km mit
40 km/h, die folgenden 60 km mit 70 km/h, der Rest mit 100 km/h. Die Werte sind Annahmen
und berücksichtigen keinen Verkehr. Wer nur einen Teil der Strecke mitfährt, sieht den
entsprechenden Anteil der Beteiligung als Vorschlag, abgerundet auf zehn Cent.

Fällt eine regelmäßige Fahrt an einem Tag aus, steht dieser Tag auf der Karte (`off`), und
die Gruppe erhält eine Nachricht.

### Mitfahren: Kostenbeteiligung

Eine Beförderung bedarf keiner Genehmigung, wenn das Gesamtentgelt je Kilometer den in
§ 5 Abs. 2 Satz 1 BRKG genannten Betrag nicht übersteigt
([§ 1 Abs. 2 Nr. 1 PBefG](https://www.gesetze-im-internet.de/pbefg/__1.html)); er
beträgt [30 Cent](https://www.gesetze-im-internet.de/brkg_2005/__5.html) (Stand Dezember
2026). Der Bereich begrenzt die Summe aller Beteiligungen auf diesen Wert. Die
Streckenlänge wird aus der Luftlinie zwischen den Postleitzahlgebieten und dem Faktor
1,3 geschätzt. Der Faktor ist eine Annahme und nicht gemessen. Die Begrenzung ist eine
Hilfe und keine Rechtsberatung.

## Sichtbarkeit für den Server

Der Server kennt die Mitglieder und Namen aller Räume, die Zeitpunkte von Nachrichten
sowie Absender und Empfänger von Zeichen. Der Name einer Gruppe entspricht dem Titel der
Runde und ist damit für den Server lesbar. Beim Mitfahren würde er Start und Ziel nennen;
die Gruppe heißt dort deshalb nach der anbietenden Person („Fahrt mit Anna“). Lesbar sind
auch die zufällige Kennung der Runde und ihr Eigentümer. Inhalte von Karten,
Nachrichten und Zeichen sind verschlüsselt. Auf öffentlich auffindbaren Tafeln kann jede
Person beitreten und mitlesen.

## Grenzen

1. Eine Karte, die vor einem Beitritt gesendet wurde, wird für neue Mitglieder erst
   lesbar, wenn das Gerät der einstellenden Person sie erneut sendet. Bleibt dieses
   Gerät ausgeschaltet oder hat die Person den Raum verlassen, fehlen die Einträge.
2. Zusagen, Platzzahl und Einladungen erfordern ein verbundenes Gerät der anbietenden
   Person.
3. Die Matrix-ID ist für alle Mitglieder eines Raums sichtbar.
4. Können und Angaben zu Personen sind Selbstauskünfte und werden nicht geprüft.
5. Für den Betrieb öffentlicher Tafeln mit Fremden sind Moderation, ein Verfahren für
   Meldungen und eine rechtliche Prüfung erforderlich.

## Prüfung

| Test | Gegenstand |
| --- | --- |
| `test/plugin_kit/{when,rounds,circle}_test.dart` | Verfahren ohne Server |
| `test/plugins/{family,club,meetups,players,rides}_test.dart` | Oberfläche und Abläufe |
| `integration_test/circles_test.dart` | zwei Konten nacheinander gegen den lokalen Testserver |

Der Test mit Server umfasst Gründung, Einladung, gemeinsame Einträge und Zusagen in der
Familie sowie Angebot, Anfrage, Zusage, Treffpunkt und Absage beim Treffen. Mehrere
gleichzeitig verbundene Geräte und der Betrieb zwischen verschiedenen Servern sind
nicht Teil der Tests.
