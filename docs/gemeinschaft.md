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

### Ohne Verbindung

Änderungen ohne Verbindung wirken auf dem eigenen Gerät sofort und stehen in der
Sende-Warteschlange des SDK. Solange eine Karte dort liegt, lässt sie sich ändern und
zurücknehmen, ohne dass die übrigen Mitglieder die Zwischenfassung erhalten. Nach vier
Sekunden trägt sie das Zeichen „Noch nicht gesendet“ (`UnsentMark`). Überholte
eigene Karten werden erst entfernt, wenn die ersetzende Karte beim Server ist. Die
Änderung einer bereits gesendeten Karte (`PluginHost.edit`) erscheint dagegen erst nach
dem Senden; Kreise sind davon nicht betroffen, weil sie jede Fassung als neue Karte
führen.

### Vertrauen

In der Familie zählen Karten aller Mitglieder. Im Verein zählen Termine,
Mitteilungen, Gruppen und Ämter nur, wenn die einstellende Person zum Zeitpunkt der
Anzeige die Aufsicht innehat oder als Gruppenleitung zuständig ist (siehe unten). Die Prüfung erfolgt auf dem Gerät jedes Mitglieds. Wird
jemandem die Aufsicht entzogen, stellt das Gerät der entziehenden Person dessen
gültige Einträge zuvor unter eigenem Namen erneut ein.

### Kalender

Tag und Uhrzeit gelten ohne Zeitzone: Ein Termin um 19 Uhr bleibt auch nach einer
Zeitumstellung um 19 Uhr. Wiederholungen werden bei der Anzeige berechnet, ausfallende
Tage einzeln vermerkt. Zu- und Absagen beziehen sich auf einen Tag eines Termins, sind
für alle Mitglieder sichtbar und werden nach 60 Tagen entfernt.

Von einer Wiederholung lässt sich ein einzelner Tag ändern. Er wird in der Reihe als
ausgelassen vermerkt und als eigener Termin geführt.

Wer einen Termin ändert oder streicht, übermittelt für die Meldung zusätzlich die
bisherigen Angaben (`was`), bei einer Streichung ohne Ort. Sie werden nach sieben Tagen
entfernt, sobald das Gerät der ändernden Person verbunden ist.

### Erinnerungen

Voreinstellung ist der Vorabend; je Termin sind andere Zeitpunkte oder keine Erinnerung
möglich. Das Betriebssystem erhält höchstens 40 Erinnerungen im Voraus. In der Familie
nennen Meldungen Termine der Art „Arzt“ in der Voreinstellung nicht beim Namen, weil sie
auf dem Sperrbildschirm erscheinen können.

### Einladen

In geschlossene Tafeln und die zugehörigen Gespräche lädt nur die Aufsicht ein. Der
Server setzt dies über die Berechtigungsstufe `invite` durch. In älteren Räumen fehlt die
Regel zunächst; das Gerät der Aufsicht setzt sie beim Start nachträglich
(`PluginHost.restrictInvites`). Dazu ist die Berechtigungsstufe 100 erforderlich, die in
der Regel nur die gründende Person besitzt. Bis dahin bleibt die Lücke in einem solchen
Raum bestehen. Die Auswahl der Person zeigt Simul selbst an
(`PluginHost.pickPerson`): Der Bereich erfährt nur, wer gewählt und bestätigt wurde,
nicht jedoch, mit wem sonst Direktchats bestehen.

### Fremde Kalender

| Weg | Quelle | Sichtbar für |
| --- | --- | --- |
| Einbinden | Kalender-Abo (ICS) oder CalDAV | nur dieses Gerät |
| Einlesen | Kalenderdatei oder eingebundener Kalender, nach Auswahl | den ganzen Kreis |
| Speichern | gemeinsame Termine als Kalenderdatei | wer die Datei erhält |

1. Eingebundene Kalender werden nur gelesen. Eine Abfrage erfolgt, wenn der Kalender
   geöffnet wird und der letzte Stand älter als sechs Stunden ist, sonst nur auf
   ausdrücklichen Wunsch. Der Anbieter erfährt dabei IP-Adresse und Zeitpunkt.
2. Gemerkt werden höchstens 1000 Vorkommen je Kalender, von 31 Tagen vor bis 400 Tagen
   nach dem Tag der Abfrage. Wird der Dienst getrennt, entfernt Simul sie.
3. Vor dem Eintragen zeigt Simul die Termine und nennt den Kreis, der sie lesen wird.
   Notizen bleiben ohne ausdrückliche Wahl außen vor, weil sie Zugangsdaten für
   Videokonferenzen oder Namen Dritter enthalten können. Höchstens 100 Termine werden
   auf einmal eingetragen; bei mehr als drei entfallen die Meldungen an die anderen.
4. Die Kennung eines eingelesenen Termins folgt aus seiner UID. Beim erneuten Einlesen
   wird Bekanntes erkannt und Geändertes ersetzt.
5. Eine Wiederholungsregel wird nur übernommen, wenn die übersetzte Reihe über zwei
   Jahre dieselben Tage ergibt. Andernfalls entstehen einzelne Termine.
6. Eine gespeicherte Kalenderdatei ist unverschlüsselt. Sie enthält Titel, Zeit und Ort,
   aber keine Notizen, Antworten und Personen.

### Familie: Vikunja und Immich

Aufgaben aus einer eigenen Vikunja sieht nur, wer sie verbunden hat. Auf eine Liste der
Familie gelangen sie nach Auswahl, ohne Beschreibung und Anhänge. Sofern Änderungen
erlaubt sind, lassen sich übernommene Aufgaben in Vikunja abhaken und Aufgaben der
Familie dorthin kopieren. Ein laufender Abgleich findet nicht statt.

Bilder aus einer eigenen Immich stehen bei der Bildauswahl zur Verfügung und werden vor
dem Einstellen von Aufnahmeort und Gerätedaten befreit. Umgekehrt lassen sich Fotos des
Kreises nach Bestätigung in ein neues Album der eigenen Immich legen. Dieser Weg folgt
der veröffentlichten Schnittstelle (`@immich/sdk` 4.0.1) und wurde nicht gegen einen
echten Server geprüft.

### Bearbeitete Karten

Matrix erlaubt es, eine gesendete Nachricht nachträglich zu ersetzen (`m.replace`).
Kennung und Zeitpunkt bleiben dabei erhalten. In Familie und Verein ändert Simul Einträge
ausschließlich durch neue Karten; ersetzte Karten bleiben unberücksichtigt. Andernfalls
könnte jemand mit einem anderen Client eine als gültig bekannte Karte umschreiben und
durch ein Gerät der Aufsicht übernehmen lassen.

### Verein: Gruppen und ihre Leitung

Gruppen bestimmen, wem ein Eintrag gezeigt und gemeldet wird und wer um Antwort gebeten
wird. Sie begrenzen nicht, wer ihn lesen kann: Alle Mitglieder erhalten denselben
Schlüssel. Die Oberfläche weist darauf hin.

Die Aufsicht kann Mitgliedern die Leitung einzelner Gruppen übertragen. Der Server kennt
diese Rolle nicht; jedes Gerät prüft sie selbst (`ClubStore.counts`). Ein Eintrag einer
Gruppenleitung zählt nur, wenn alle Bedingungen erfüllt sind:

1. Es handelt sich um einen Termin, eine Mitteilung, eine Reihenfolge der Zusagen oder
   eine Bitte um Antwort.
2. Die Person ist Mitglied und leitet jede Gruppe, für die der Eintrag gilt. Einträge für
   den gesamten Verein sind ausgeschlossen.
3. Die Kennung beginnt mit der Kennung einer geleiteten Gruppe. Einträge mit anderer
   Kennung lassen sich daher weder ersetzen noch löschen.
4. Die jüngste Fassung der Aufsicht unter derselben Kennung, sofern vorhanden, betrifft
   ausschließlich geleitete Gruppen.

Endet die Leitung, übernimmt das Gerät der Aufsicht die bis dahin gültigen Einträge.
Bevor jemand die Aufsicht oder eine Leitung erhält, entfernt das übertragende Gerät
Einträge dieser Person, die bis dahin nicht zählten. Sie würden sonst rückwirkend gültig.
Die Oberfläche nennt vorher die Anzahl und fragt nach.

Eine geänderte Karte führt mit, was vorher galt (`was`), damit auch zuvor Betroffene die
Änderung erfahren. Bei Karten einer Gruppenleitung zählt diese Angabe nur, wenn sie
ausschließlich geleitete Gruppen betrifft. Andernfalls ließe sich über eine erfundene
frühere Fassung der gesamte Verein benachrichtigen.

### Verein: Kinder und Zusagen

Mitglieder tragen Kinder ohne eigenes Konto ein und antworten für sie. Erfasst werden
Vorname und Gruppen; alle Mitglieder lesen beides. Antworten zählen nur für Kinder, die
die antwortende Person selbst angegeben hat, und erscheinen stets mit deren Namen.

Bei begrenzten Plätzen entscheidet die Reihenfolge der Zusagen. Sie wird vom Gerät einer
Person mit Aufsicht oder Gruppenleitung festgehalten, damit alle Geräte dasselbe Ergebnis
zeigen und eine selbst angegebene Zeit nichts bewirkt. Ist kein solches Gerät verbunden,
gilt für neue Zusagen vorläufig der Zeitpunkt des Eintreffens beim Server.

Gründe für eine Absage werden nicht vorgegeben, da sie Gesundheitsdaten sein können
(Art. 9 DSGVO). Am freien Hinweis steht, dass alle ihn lesen.

### Verein: Anwesenheit und Beiträge

Beides steht in einem eigenen geschlossenen und verschlüsselten Raum
(`app.simul.area.club.closed.desk`), dem nur Personen mit Aufsicht angehören
(`DeskStore`). Welcher Raum gilt, legt eine Karte der Aufsicht auf der Vereinstafel fest;
eine untergeschobene Tafel bleibt wirkungslos.

- Anlegen kann ihn, wer den Verein gegründet hat. Nur diese Person darf später
  Mitgliedern mit Aufsicht den Zugang entziehen.
- Wird die Aufsicht entzogen, werden zuerst die Einträge übernommen, dann der Zugang zu
  diesem Raum beendet, zuletzt die Aufsicht entzogen. Bereits Gelesenes verbleibt auf dem
  Gerät der betreffenden Person.
- Verlässt jemand mit Aufsicht den Verein auf anderem Weg, nennt Simul die Person und
  bietet an, sie zu entfernen. Selbsttätig geschieht dies nicht, weil eine unvollständig
  geladene Mitgliederliste sonst zu falschen Ausschlüssen führen könnte.
- Anwesenheit wird nach 400 Tagen entfernt. Beiträge bestehen, bis die Aufsicht sie
  entfernt.
- Für Auskünfte (Art. 15 DSGVO) stellt „Auskunft kopieren“ alle Angaben zu einer Person
  und ihren Kindern zusammen.

Gruppenleitungen ohne Aufsicht haben keinen Zugang und können Anwesenheit nicht erfassen.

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
| Absage (`no`, `out`) | Zeichen | Kennung, bei `no` auch, ob die ganze Runde ausfällt | Gegenseite |
| Zusage (`yes`) | Zeichen und Einladung in eine Gruppe | Kennung der Runde und der Gruppe | anfragende Person |
| Treffpunkt (`meet`) | Gruppe | genauer Ort, Hinweise, bei einer Verlegung auch die bisherige Zeit | Gruppe |
| Meldung (`coming`) | Gruppe | kommt, kommt später, ist da, kommt nicht; mit dem Termin, für den sie gilt | Gruppe |

Ein Zeichen ist eine verschlüsselte Nachricht von Gerät zu Gerät außerhalb eines
Raums. Der genaue Treffpunkt steht zu keinem Zeitpunkt auf der Tafel. Vor jeder
Zusage steht eine Entscheidung der anbietenden Person; eine Ausnahme bilden Personen,
die sie zuvor selbst eingeladen hat.

Bei jeder Zusage wird der Treffpunkt neu gesendet und die vorherige Fassung entfernt.
Auf diese Weise ist er auch für später Hinzugekommene lesbar. Die Zahl der vergebenen
Plätze folgt aus den Mitgliedern der Gruppe. Verlässt jemand die Gruppe, wird der Platz
frei, sobald das Gerät der anbietenden Person verbunden ist.

### Vertrauen

Die Angaben, mit denen eine Gruppe angelegt wird (`about`), wählt die anlegende Person
frei. Sie belegen deshalb nicht, zu wessen Runde die Gruppe gehört. Es gelten folgende
Regeln:

1. Eine Gruppe wird einer Runde nur zugeordnet, wenn sie von der anbietenden Person
   angelegt wurde. Maßgeblich ist der Absender des Ereignisses `m.room.create`
   (`PluginChat.founder`), den der Server prüft. Andernfalls könnte eine fremde Person
   den genauen Treffpunkt in ihre eigene Gruppe umlenken.
2. Simul tritt nur derjenigen Gruppe selbsttätig bei, deren Kennung die Zusage nennt.
   Jede andere Einladung bleibt eine Anfrage, auch von derselben Person. Fehlt das
   Zeichen, lässt sich die Einladung im Postfach annehmen.
3. Anfragen zählen nur von Mitgliedern der Tafel und höchstens für so viele Personen,
   wie der Bereich vorsieht.
4. Eine Einladung zu einer Runde gilt einmal und nur, solange Anfragen angenommen
   werden. Nach dem Verlassen oder einem Ausschluss entscheidet wieder die anbietende
   Person.
5. In die Gruppe einer Runde lädt nur die Aufsicht ein. Dies gilt für Gruppen, die
   seit Einführung dieser Regel angelegt wurden.
6. Zusagen zu derselben Runde werden nacheinander bearbeitet, sodass kein Platz doppelt
   vergeben wird.

Absagen an Anfragende und der Stand in der Gruppe werden nachgeholt, wenn sie nicht
sofort zugestellt werden können.

### Termin

Eine Runde findet einmalig, wöchentlich oder an bestimmten Wochen des Monats statt.
Ende und Mindestzahl sind freiwillige Angaben. Ändert sich der Beginn, nennt die Gruppe
die bisherige und die neue Zeit. Eine Meldung (`coming`) bezieht sich auf genau einen
Termin. Nach einer Verlegung werden deshalb diejenigen sofort neu gefragt, die zuvor
zugesagt hatten. Im Übrigen erfolgt die Frage am Vortag, bei regelmäßigen Runden drei
Tage vorher. Erinnerungen erscheinen um 18 Uhr des Vortags
und eine Stunde vor dem Beginn.

Vor einer Anfrage weist Simul auf zeitliche Überschneidungen hin. Berücksichtigt werden
ausschließlich eigene Zusagen und Angebote desselben Bereichs. Ohne angegebenes Ende
werden zwei Stunden angenommen. Der Kalender des Geräts wird nicht gelesen.

### Warteliste

Anfragen an eine volle Runde stehen auf der Warteliste. Wird ein Platz frei, erhält die
anbietende Person eine Meldung mit den Wartenden in der Reihenfolge des Eingangs. Über
das Nachrücken entscheidet sie selbst. Dies gilt auch für Eingeladene, die erst
anfragen, wenn die Runde bereits voll ist.

### Kalenderdatei

Wer teilnimmt oder anbietet, kann den Termin als iCalendar-Datei (RFC 5545) speichern:

1. Alle Zeiten stehen in UTC. Eine Wiederholungsregel in UTC ergäbe nach der
   Zeitumstellung eine falsche Ortszeit. Regelmäßige Runden werden daher als einzelne
   Termine bis zu ihrem Ablaufdatum geschrieben.
2. Die Datei enthält Titel und Zeit. Namen, Matrix-IDs sowie Kennungen von Räumen und
   Runden sind nicht enthalten; die UID ist zufällig.
3. Der Treffpunkt wird nur auf ausdrücklichen Wunsch eingetragen, weil viele Kalender
   mit einem Dienst im Netz abgleichen.
4. Eine geänderte oder abgesagte Runde wird unter derselben UID mit höherer `SEQUENCE`
   geschrieben. Entfallene Termine erhalten den Status `CANCELLED`. Simul weist darauf
   hin, dass die gespeicherte Datei veraltet ist, und schreibt nicht von selbst.

Auf Android und iOS fehlt die Funktion, weil Simul Dateien dort im eigenen Ordner
ablegt, auf den Kalender keinen Zugriff haben (`PluginHost.canSaveFile`).

Ob ein Kalenderprogramm die neue Fassung eines bereits eingelesenen Termins übernimmt,
hängt von diesem Programm ab und wurde nicht geprüft.

Der Treffpunkt lässt sich in einer Karten-App öffnen. Zuvor zeigt Simul den Text, den
der Anbieter der Karte erhält, zum Kürzen an.

### Ende einer Runde

Einmalige Angebote verschwinden nach dem Beginn von der Tafel, regelmäßige an ihrem
Ablaufdatum. Beim Treffen fragt die Gruppe nach dem Abend, wer verbunden bleiben
möchte. Solange nicht alle
zugestimmt haben, nennt die Gruppe die offenen Antworten; ablehnen heißt, sie zu
verlassen. Simul entfernt niemanden ohne dessen
Zutun, weil dafür ein zentraler Dienst erforderlich wäre.

Dreißig Tage nach dem Ende, bei regelmäßigen Runden nach dem Ablaufdatum, löscht das
Gerät seine eigenen Aufzeichnungen zur Runde: Treffpunkt, Hinweise, Einladungen,
vergebene Plätze, eigene Anfragen und Angaben zur Kalenderdatei. Nachrichten in der
Gruppe bleiben davon unberührt.

### Mitspieler: Spieltisch

Die Gruppe einer Runde enthält zusätzlich drei Kartenarten. Sie stehen nie auf der Tafel.

| Karte | Inhalt | Geltung |
| --- | --- | --- |
| `play-pick` | mitgebrachte und gewünschte Spiele einer Person | jüngste Karte je Mitglied |
| `play-draw` | ausgeloste Teams oder Reihenfolge | jede Auslosung, fortlaufend gezählt |
| `play-result` | Spiel, Beteiligte, Sieger, Punkte | jede Karte, entfernbar durch die eintragende Person |

Die Auslosung verwendet den kryptografischen Zufallsgenerator des Geräts. Sie ist für die
Gruppe nachvollziehbar gezählt, aber nicht beweisbar unverfälscht. Namen erscheinen nur für
Kennungen, die der Gruppe angehören. Eine Auswertung je Person über Runden hinweg findet
nicht statt.

Eine Auswahl nennt die Mitglieder, die sie bei Erstellung lesen konnten. Kommt jemand
hinzu, sendet das Gerät der auswählenden Person sie beim nächsten Öffnen des Gesprächs
erneut. Das Regal mit eigenen Spielen liegt verschlüsselt auf dem Gerät und wird nicht
übertragen; die Gruppe erhält nur die ausgewählten Spiele. In den Einstellungen des
Bereichs lässt es sich als Text kopieren und leeren.

Runden nennen, ob sie in einer Wohnung stattfinden und ob sie sich nur an Erwachsene
richten. Beides sind Selbstauskünfte. Die Angabe zum Ort ist beim Anbieten verpflichtend
und hat keine Vorgabe; fehlt sie, etwa in älteren Karten, wird „Nicht angegeben“ mit einem
Hinweis angezeigt. Runden für Minderjährige werden bewusst nicht
gekennzeichnet, weil dies deren Aufenthaltsorte auffindbar machte.

Auf Wunsch legt der Bereich über Lichess eine offene, ungewertete Schachpartie an und
sendet deren Adresse in die Gruppe. Dies setzt die Freigabe des Dienstes voraus
(`docs/externe-dienste.md`) und geschieht nur auf Tippen. Lichess erfährt die IP-Adresse,
den Zeitpunkt und die Bedenkzeit, jedoch weder die Matrix-ID noch die Gruppe. Wer die
Adresse öffnet, wird für Lichess ebenso sichtbar. Eine Sammlung aus BoardGameGeek lässt
sich als CSV-Datei einlesen; eine Verbindung zu diesem Dienst entsteht dabei nicht.

### Mitfahren: Strecke, Suche und Anfrage

Eine Fahrt besteht aus der Hinfahrt und, falls angegeben, der Rückfahrt. Liegt deren
Uhrzeit vor der Abfahrt, gilt sie für den Folgetag. Beide Richtungen werden getrennt
verglichen; eine Suche in Gegenrichtung findet daher die Rückfahrt. Für Einstieg und
Ausstieg wird jede Stelle der Strecke geprüft, und es gilt die mit dem kleinsten Umweg.
Überschreitet er den vom Fahrer erlaubten Wert, erscheint die Fahrt nicht.

| Angabe | Ort | Lesbar für |
| --- | --- | --- |
| Start, Ziel, Zwischenhalte als Postleitzahlgebiet | Tafel | Mitglieder der Tafel |
| belegte Plätze je Richtung und Wochentag (`used`), ohne Namen | Tafel | Mitglieder der Tafel |
| laufende und gemerkte Suche, Auto der letzten Fahrt | Ablage des Geräts | niemanden sonst |
| Einstieg, Ausstieg, Richtung, Wochentage (`more` in `ask`) | Zeichen | anbietende Person |
| Abfahrtsort, Auto und Kennzeichen | Gruppe | Gruppe |

Den Titel bildet jedes Gerät aus Start und Ziel; ein abweichender Titel in einer Karte
bleibt unberücksichtigt. Ortsname und Koordinaten einer fremden Karte werden nicht
gegeneinander geprüft; eine manipulierte Karte kann daher einen Ort nennen, an dem ihre
Koordinaten nicht liegen. Das Ende einer Fahrt ergibt sich aus der geschätzten Ankunft und
gilt mit einem Puffer von zwei Stunden.

Einen Tag nach der Fahrt löscht das Gerät der anbietenden Person ihre Aufzeichnungen samt
Einstiegen und Nachrichten der Mitfahrenden und ersetzt die Karte in der Gruppe durch eine
ohne Abfahrtsort und Kennzeichen. Nach einer Absage oder wenn jemand die Gruppe verlässt,
geschieht dies sofort. Kopien auf anderen Geräten und Zitate in Nachrichten erreicht dieses
Verfahren nicht.

Eine gemerkte Suche vergleicht neue Fahrten auf dem Gerät und meldet jede einmal. Sie
setzt voraus, dass Simul läuft, und verfällt nach dem gesuchten Tag, ohne Tag nach
60 Tagen. Ein Gesuch steht dagegen auf der Tafel und ermöglicht Einladungen.

Fahrzeiten sind Schätzungen aus der geschätzten Streckenlänge: die ersten 20 km mit
40 km/h, die folgenden 60 km mit 70 km/h, der Rest mit 100 km/h. Die Werte sind Annahmen
und berücksichtigen keinen Verkehr. Wer nur einen Teil der Strecke mitfährt, sieht den
entsprechenden Anteil der Beteiligung als Vorschlag, abgerundet auf zehn Cent.

Fällt eine regelmäßige Fahrt an einem Tag aus, steht dieser Tag auf der Karte (`off`), und
die Gruppe erhält die neue Fassung.

Auf Wunsch berechnet ein selbst gewählter Routendienst (OSRM oder Valhalla) Länge und
Dauer. Er erhält die auf zwei Nachkommastellen gerundeten Mitten der Postleitzahlgebiete
sowie zwangsläufig die IP-Adresse und den Zeitpunkt, und nur auf Tippen
(`docs/externe-dienste.md`). Ein Dienst ist nicht voreingestellt.

### Mitfahren: Kostenbeteiligung

Eine Beförderung bedarf keiner Genehmigung, wenn das Gesamtentgelt je Kilometer den in
§ 5 Abs. 2 Satz 1 BRKG genannten Betrag nicht übersteigt
([§ 1 Abs. 2 Nr. 1 PBefG](https://www.gesetze-im-internet.de/pbefg/__1.html)); er
beträgt [30 Cent](https://www.gesetze-im-internet.de/brkg_2005/__5.html) (Stand Dezember
2026). Maßgeblich ist der gefahrene Kilometer. Der Bereich begrenzt die Summe aller
Beteiligungen je Richtung auf diesen Wert und rechnet dabei mit der Luftlinie zwischen den
Postleitzahlgebieten, weil keine Straße kürzer ist. Die Gebietsmitten weichen von den
tatsächlichen Adressen ab; auf kurzen Strecken kann der Wert daher um einige Kilometer
fehlgehen. Nennt die fahrende Person eine Streckenlänge, gilt diese und erscheint als ihre
Angabe. Längen über dem Doppelten der Luftlinie zuzüglich 30 km bleiben unberücksichtigt.

Für Umweg, Zeiten und die angezeigte Länge dient die Luftlinie mit dem Faktor 1,3. Der
Faktor ist eine Annahme und nicht gemessen. Karten anderer, deren Beteiligung den
Höchstwert überschreitet, tragen eine Warnung. Die Begrenzung ist eine Hilfe und keine
Rechtsberatung.

## Sichtbarkeit für den Server

Der Server kennt die Mitglieder und Namen aller Räume, die Zeitpunkte von Nachrichten
sowie Absender und Empfänger von Zeichen. Die Gruppe einer Runde trägt einen allgemeinen
Namen („Treffen“, „Fahrt“); der Titel steht nur in verschlüsselten Karten. Gruppen, die vor Einführung dieser Regel angelegt wurden, behalten ihren
Namen. Lesbar sind die zufällige Kennung der Runde und ihr Eigentümer. Inhalte von Karten, Nachrichten und Zeichen sind
verschlüsselt. Auf öffentlich auffindbaren Tafeln kann jede Person beitreten und
mitlesen.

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
6. Die Kalenderdatei steht auf Android und iOS nicht zur Verfügung, solange Simul dort
   keine Dateien an andere Programme übergeben kann.
7. Der Treffpunkt ist ab der Zusage lesbar. Eine Anzeige erst kurz vor dem Beginn und
   eine Weitergabe von Ort und Zeit an eine Vertrauensperson bestehen nicht.
8. Öffentliche Veranstaltungen, etwa aus Mobilizon, Gancio oder iCalendar-Feeds, lassen
   sich nicht als Anlass übernehmen.
9. Anfragen, Treffpunktnotizen und Angaben zur Kalenderdatei liegen nur auf einem Gerät
   und werden nicht zwischen eigenen Geräten abgeglichen.

## Prüfung

| Test | Gegenstand |
| --- | --- |
| `test/plugin_kit/{when,rounds,round_dates,circle}_test.dart` | Verfahren ohne Server |
| `test/plugins/{family,club,meetups,players,players_table,rides}_test.dart` | Oberfläche und Abläufe |
| `integration_test/players_test.dart` | Mitspieler: Zusage, Spieltisch und Ergebnis mit zwei Konten |
| `integration_test/circles_test.dart` | zwei Konten nacheinander gegen den lokalen Testserver |
| `test/plugins/club_rules_test.dart` | Verein: Gruppenleitung, Kinder, Warteliste, Tafel der Aufsicht, Meldungen |
| `test/plugins/club_pages_test.dart` | Verein: alle Seiten schmal, breit, dunkel und mit doppelter Schriftgröße |
| `scripts/club-trio.sh` | Verein: drei gleichzeitig angemeldete Konten, von Hand zu starten |

Der Ablauf mit drei Konten umfasst Beitritt, Gruppenleitung, Einträge für ein Kind,
Warteliste und Nachrücken, Verlegung und Ausfall, drei Fälschungsversuche der
Gruppenleitung, einen Einladungsversuch ohne Aufsicht sowie Vergabe und Entzug der
Aufsicht samt Zugang zu deren Tafel.

Der Test mit Server umfasst Gründung, Einladung, gemeinsame Einträge und Zusagen in der
Familie sowie Angebot, Anfrage, Zusage, Treffpunkt, Verlegung und Absage beim Treffen. Ein weiterer
Test legt eine Gruppe an, die sich als die einer anderen Person ausgibt, und prüft, dass
der Treffpunkt dort nicht erscheint. Mehrere
gleichzeitig verbundene Geräte desselben Kontos und der Betrieb zwischen verschiedenen Servern sind
nicht Teil der Tests.
