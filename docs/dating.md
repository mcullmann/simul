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

Geschlecht, Alter, Umkreis und als Bedingung markierte Angaben wirken
beidseitig: Zwei Personen sehen einander nur, wenn beide Profile die Kriterien
des jeweils anderen erfüllen. Das Plugin zeigt überprüfbare Gründe für einen
Vorschlag, jedoch keine berechnete Passung in Prozent, da eine solche Zahl eine
nicht belegte Vorhersagekraft nahelegen würde.

## Abbildung auf Matrix

| Teil | Umsetzung |
| --- | --- |
| Treffpunkt | verschlüsselte Tafel (`BoardAccess.sealed`) je Region, gemeinsam für alle Betriebsarten |
| Profil | Karte `profile`, Betriebsart im verschlüsselten Feld `mode` |
| Interesse | Zeichen `like` mit `mode`, `about`, `text` |
| Gespräch | beginnt erst bei gegenseitigem Interesse, erste Karte `match` |
| Bildfreigabe | Karte `photos` |
| Frage für beide | Karten `ask` und `answer` |
| Treffen | Karten `date` und `reply` |

Profile gelten 30 Tage. Sie werden bei Änderungen, nach sieben Tagen und nach
Beitritten erneuert, weil neue Mitglieder ältere Ereignisse nicht entschlüsseln
können. In großen Treffpunkten erfolgt die Erneuerung gebündelt (bis 49
Mitglieder nach einer Minute, bis 499 nach einer Stunde, darüber nach sechs
Stunden). Offen lesbare Tafeln werden für Profile nicht verwendet.

Beginnen beide Seiten gleichzeitig ein Gespräch, bleibt dasjenige mit der
lexikografisch kleineren Raumkennung bestehen. In der Betriebsart Beziehung sind
höchstens acht Gespräche zugleich möglich.

## Schutz der Daten

Angaben zu Geschlecht, gesuchtem Geschlecht und Absichten können Rückschlüsse auf
das Sexualleben zulassen und gehören damit zu den besonderen Kategorien nach
Art. 9 DSGVO. Das Plugin verlangt vor der ersten Angabe eine ausdrückliche
Einwilligung und trifft folgende Maßnahmen:

- Der Ort wird vor dem Senden auf ein Raster von 0,05° mal 0,08° gerundet (rund
  5 km). Andere sehen nur Entfernungsstufen.
- Geburtsdatum, übersprungene Personen und die Ortsangabe im Klartext verbleiben
  auf dem Gerät.
- Nicht freigegebene Bilder verbleiben auf dem Gerät. Übertragen werden 6 mal 8
  Farbwerte.
- Profile lassen sich je Betriebsart kopieren, pausieren und löschen.
- Meldungen des Systems nennen weder Betriebsart noch Person.

### Grenzen

- Jedes Mitglied eines Treffpunkts kann Profile lesen und kopieren, und der
  Beitritt steht jedem offen. Die Verschlüsselung schützt vor dem Server, nicht
  vor Mitgliedern.
- Matrix-ID und Mitgliedschaft sind für den Server und alle Mitglieder sichtbar,
  ebenso für den Server, zwischen wem Gespräche bestehen.
- Das Alter beruht auf Selbstauskunft. Matrix bietet keinen verlässlichen
  Altersnachweis. Identität und Echtheit der Bilder werden nicht geprüft.
- Zeichen erreichen nur Geräte, die beim Senden angemeldet sind.
- Verdeckte Antworten einer „Frage für beide“ werden nur in der Darstellung
  zurückgehalten.
- Die Warnung vor Betrug sucht nach typischen Formulierungen in der letzten
  Nachricht und kann Fälle übersehen oder fälschlich anschlagen.

Vor einem öffentlichen Betrieb mit fremden Personen sind deshalb mindestens ein
Altersnachweis, eine besetzte Moderation sowie eine rechtliche Prüfung
einschließlich Datenschutz-Folgenabschätzung erforderlich.

## Moderation

Jedes Profil lässt sich melden. Die Meldung geht an den Betreiber des eigenen
Servers, zugleich wird die Person blockiert. Wer einen Treffpunkt betreut,
entfernt dabei ihre Profile und schließt sie dort aus.

## Prüfung

`integration_test/dating_test.dart` prüft Einlass, Gründung eines Treffpunkts,
Veröffentlichung und Löschung eines Profils gegen einen lokalen Synapse-Server.
`flutter test test/plugins` prüft Auswahl, Ablauf und Oberfläche gegen eine
Attrappe der Schnittstelle. Mit `DATING_SHOTS=<Ordner>` entstehen dabei
Bildschirmfotos.
