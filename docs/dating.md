# Plugin „Kennenlernen“

Das Plugin vermittelt Kontakte in drei Betriebsarten: Beziehung, One-Night und
Freundschaft. Es nutzt ausschließlich die Plugin-Schnittstelle
(`docs/plugins.md`) und hat keinen Zugriff auf private Chats oder Kontakte. Eine
Verbindung zu bestehenden Dating-Diensten besteht nicht.

## Betriebsarten

| Merkmal | Beziehung | One-Night | Freundschaft |
| --- | --- | --- | --- |
| Darstellung | wenige vollständige Profile am Tag, dazu freie Suche | Kartenstapel zum Wischen, stets dunkel | Einstieg über Interessen |
| Grundlage der Auswahl | Wertefragen, Bedingungen, Interessen | gemeinsame Absichten, Verfügbarkeit am selben Abend | Interessen mit Intensität, Wunsch und Zeiten |
| Bilder | sofort, bei gegenseitigem Interesse oder nach Freigabe | immer sofort sichtbar, mindestens eines | wie Beziehung |
| Kontaktaufnahme | Bezug auf eine Antwort, ein Bild oder ein Interesse | Zustimmung oder Ablehnung | konkreter Vorschlag aus Interesse und Zeit |

Geschlecht, Alter und Umkreis wirken beidseitig: Zwei Personen sehen einander
nur, wenn beide Profile die Kriterien des jeweils anderen erfüllen. Diese drei
Kriterien stehen deshalb im Profil. Bedingungen zu Wertefragen und Angaben
wirken dagegen einseitig und verbleiben auf dem Gerät. Ein beidseitiger
Ausschluss würde ihre Veröffentlichung voraussetzen.

Das Plugin zeigt überprüfbare Gründe für einen Vorschlag, jedoch keine berechnete
Passung in Prozent, da eine solche Zahl eine nicht belegte Vorhersagekraft
nahelegen würde.

## Abbildung auf Matrix

| Teil | Umsetzung |
| --- | --- |
| Treffpunkt | verschlüsselte Tafel (`BoardAccess.sealed`) je Region, gemeinsam für alle Betriebsarten |
| Profil | Karte `profile`, Betriebsart im verschlüsselten Feld `mode` |
| Interesse | Zeichen `like` mit `mode`, `about`, `text`, bei unsichtbarer Suche zusätzlich `profile` |
| Rücknahme des Interesses | Zeichen `unlike` mit `mode` |
| Gespräch | beginnt erst bei gegenseitigem Interesse, erste Karte `match` |
| Bildfreigabe | Karte `photos` |
| Frage für beide | Karten `ask` und `answer` |
| Treffen | Karten `date` und `reply`, Gegenvorschlag über das Feld `instead` |
| Ergänzende Angaben im Gespräch | Karte `more` |

Profile gelten 30 Tage. Sie werden bei Änderungen, nach sieben Tagen und nach
Beitritten erneuert, weil neue Mitglieder ältere Ereignisse nicht entschlüsseln
können. In großen Treffpunkten erfolgt die Erneuerung gebündelt (bis 49
Mitglieder nach einer Minute, bis 499 nach einer Stunde, darüber nach sechs
Stunden). Offen lesbare Tafeln werden für Profile nicht verwendet.

### Erneuerung und Rücknahme von Profilen

Jede Profilkarte trägt ein zufälliges Kennzeichen (128 Bit), das je Treffpunkt
und Betriebsart bei jedem Senden neu erzeugt wird. Das Gerät erkennt daran die
eigenen Karten. Die Zuordnung hängt somit nicht von der Geräteuhr ab, und das
Kennzeichen verknüpft keine Profile derselben Person.

Fehlt eine Karte, lädt das Plugin zunächst den Verlauf bis zu dem Zeitpunkt nach,
an dem sie zuletzt vorlag. Erst danach gilt sie als auf einem anderen Gerät
entfernt. Fehlt sie an allen Treffpunkten, pausiert die Betriebsart, andernfalls
entfällt nur der betroffene Treffpunkt. Eine neuere Karte eines anderen eigenen
Geräts wird nicht selbsttätig ersetzt.

### Unsichtbare Suche

In den Betriebsarten Beziehung und Freundschaft kann das Profil verborgen
bleiben. Es wird dann ausschließlich zusammen mit dem Interesse an die
angeschriebene Person übertragen. Die Gegenseite berücksichtigt es nur, wenn die
absendende Person Mitglied eines gemeinsamen Treffpunkts ist. Für One-Night
entfällt die Möglichkeit, weil dort Bilder stets sichtbar sind. Mitgliedschaft
und Matrix-ID bleiben auch bei unsichtbarer Suche erkennbar.

### Beginn eines Gesprächs

Eine Gesprächsanfrage wird nur angezeigt und angenommen, wenn zuvor eigenes
Interesse bestand. Bilder mit der Freigabe „bei gegenseitigem Interesse“ werden
erst übertragen, wenn die unveränderte Karte `match` der Gegenseite eine
Betriebsart nennt, in der tatsächlich eigenes Interesse bekundet wurde.

Beginnen beide Seiten gleichzeitig ein Gespräch, bleibt dasjenige mit der
lexikografisch kleineren Raumkennung bestehen. In der Betriebsart Beziehung sind
höchstens acht Gespräche zugleich möglich.

### Vereinbarungen

Eine Zusage zählt nur, wenn sie von der eingeladenen Person stammt. Nachträglich
bearbeitete Karten (`m.replace`) begründen keine Zusage, da Kennung und Zeitpunkt
bei einer Bearbeitung erhalten bleiben. Ein bearbeiteter Vorschlag verliert seine
Gültigkeit und wird entsprechend gekennzeichnet.

## Schutz der Daten

Angaben zu Geschlecht, gesuchtem Geschlecht und Absichten können Rückschlüsse auf
das Sexualleben zulassen und gehören damit zu den besonderen Kategorien nach
Art. 9 DSGVO. Das Plugin verlangt vor der ersten Angabe eine ausdrückliche
Einwilligung und trifft folgende Maßnahmen:

- Der Ort wird vor dem Senden auf ein Raster von 0,05° mal 0,08° gerundet (rund
  5 km). Andere sehen nur Entfernungsstufen.
- Geburtsdatum, übersprungene Personen, Bedingungen und die Ortsangabe im
  Klartext verbleiben auf dem Gerät.
- Nicht freigegebene Bilder verbleiben auf dem Gerät. Übertragen werden 6 mal 8
  Farbwerte.
- Angaben zur Gesundheit und eine freie Notiz stehen nicht im Profil. Sie werden
  einzeln ausgewählt und nur in ein bestehendes Gespräch übertragen.
- Befinden sich private Kontakte an einem Treffpunkt, wird das Profil dort erst
  nach Zustimmung eingestellt. Die Zählung erfolgt auf dem Gerät und nennt nur
  die Anzahl.
- Fremde Bilder in Gesprächen werden erst auf Wunsch angezeigt.
- Ein Ja in der Betriebsart One-Night wird nach vier Sekunden gesendet und lässt
  sich bis dahin zurücknehmen.
- Profile lassen sich je Betriebsart kopieren, pausieren und löschen.
- Meldungen des Systems nennen weder Betriebsart noch Person.

### Grenzen

- Jedes Mitglied eines Treffpunkts kann Profile lesen und kopieren. Ohne
  Beitritt auf Anfrage steht der Treffpunkt jedem offen. Die Verschlüsselung
  schützt vor dem Server, nicht vor Mitgliedern.
- Eine Beitrittsanfrage macht Matrix-ID und Anzeigenamen für den Server und die
  Mitglieder sichtbar. Das Plugin überträgt deshalb keine Begründung.
- Bereits gelesene Profile, Bilder und Interessensbekundungen lassen sich nicht
  zurückholen.
- Matrix-ID und Mitgliedschaft sind für den Server und alle Mitglieder sichtbar,
  ebenso für den Server, zwischen wem Gespräche bestehen.
- Das Alter beruht auf Selbstauskunft. Matrix bietet keinen verlässlichen
  Altersnachweis. Identität und Echtheit der Bilder werden nicht geprüft.
- Zeichen erreichen nur Geräte, die beim Senden angemeldet sind.
- Verdeckte Antworten einer „Frage für beide“ werden nur in der Darstellung
  zurückgehalten.
- Die Warnung vor Betrug und vor Minderjährigen sucht nach typischen
  Formulierungen in Interessensbekundungen und in der jeweils letzten Nachricht.
  Sie bleibt bestehen, bis sie bestätigt wird. Sie kann Fälle übersehen, etwa
  wenn mehrere Nachrichten zwischen zwei Abgleichen eintreffen, oder fälschlich
  anschlagen.

Vor einem öffentlichen Betrieb mit fremden Personen sind deshalb mindestens ein
Altersnachweis, eine besetzte Moderation sowie eine rechtliche Prüfung
einschließlich Datenschutz-Folgenabschätzung erforderlich.

## Moderation

Jedes Profil lässt sich melden. Die Meldung geht an den Betreiber des eigenen
Servers, danach wird die Person blockiert und ein gemeinsames Gespräch verlassen.
Diese Reihenfolge ist notwendig, weil Synapse Ereignisse blockierter Absender
nicht mehr herausgibt. Scheitert die Meldung, wird dennoch blockiert, und das
Ergebnis wird genannt. Unsichtbare Profile lassen sich nur blockieren, da keine
Karte an einem Treffpunkt vorliegt.

Wer einen Treffpunkt betreut, entfernt beim Melden die Profile der Person und
schließt sie dort aus. Ein Treffpunkt kann den Beitritt an eine Zusage der
Aufsicht binden. Die Aufsicht lässt sich weitergeben.

## Prüfung

`integration_test/dating_test.dart` prüft Einlass, Gründung eines Treffpunkts,
Veröffentlichung und Löschung eines Profils gegen einen lokalen Synapse-Server.
`scripts/dating_pair.sh` führt den Ablauf zwischen zwei Konten in zwei Programmen
aus, von der Beitrittsanfrage bis zum Ausschluss.
`flutter test test/plugins` prüft Auswahl, Ablauf und Oberfläche gegen eine
Attrappe der Schnittstelle. Mit `DATING_SHOTS=<Ordner>` entstehen dabei
Bildschirmfotos.
