# Bausteine für Tafeln, Einträge und Schutz

Dieses Dokument beschreibt die nicht sichtbaren Bausteine unter
`lib/src/plugin/kit/`. Die sichtbaren behandelt `docs/gestaltung.md`. Alle
Bausteine kennen nur `lib/src/plugin/api.dart` und einander; ihre Verwendung ist
freigestellt.

## Einträge: `AreaStore`

Ein Eintrag ist eine Karte mit einer dauerhaften Kennung. Der Speicher eines
Bereichs erbt von `AreaStore` und erhält damit:

- **Laden.** Ältere Karten werden abschnittsweise nachgeladen, bis `life`
  überschritten oder der Anfang erreicht ist.
- **Zusammenfassen.** Zu jeder Kennung gilt ausschließlich die jüngste Fassung
  desselben Absenders. Die Kennung wird mit der Matrix-ID verbunden
  (`entryId`), sodass niemand fremde Einträge ersetzen kann.
- **Erneuern.** Auf verschlüsselten Tafeln sind Karten für später Beigetretene
  nicht lesbar. Wächst die Mitgliederzahl, sendet jedes Gerät die eigenen
  Einträge, für die `keepsAlive` gilt, erneut und entfernt die alte Fassung. Das
  ursprüngliche Datum bleibt in `since` erhalten. Die Wartezeit beträgt je nach
  Größe der Tafel eine Minute, eine Stunde oder sechs Stunden.

- **Entfernen.** `removeCard` entfernt alle Fassungen eines eigenen Eintrags,
  `removeOwn` alles Eigene einer Tafel. Ein direkter Aufruf von `host.remove`
  ließe ältere Fassungen wieder sichtbar werden; `CardMenu` erhält deshalb
  `onRemove: store.removeCard`. Beim Verlassen einer Tafel bietet `BoardsView`
  das Entfernen als erste Möglichkeit an, da es danach nicht mehr möglich ist.
- **Ablage.** Scheitert das Lesen in `restore`, wiederholt der Speicher es in
  wachsenden Abständen. Bis dahin lehnt der Host jedes Schreiben ab, sodass ein
  vermeintlich leerer Bestand den vorhandenen nicht überschreibt.

Folge des Verfahrens: Einträge werden für neue Mitglieder erst sichtbar, sobald
ein Gerät der einstellenden Person verbunden war.

## Schutz: `guard.dart`

| Baustein | Aufgabe |
| --- | --- |
| `risksIn`, `RiskNotice` | erkennt in der jüngsten Nachricht Muster bekannter Betrugsformen und zeigt eine Warnung |
| `tooPersonal`, `checkPersonal` | fragt vor dem Veröffentlichen von Telefonnummer, Mail, IBAN oder Adresse nach |
| `CardMenu` | Bearbeiten, Entfernen, Melden, Blockieren, Ausschließen |

Die Prüfung erfolgt ausschließlich auf dem Gerät. Es handelt sich um reguläre
Ausdrücke für deutsche Texte; sie sind weder vollständig noch frei von
Fehlalarmen. Eine Warnung hält deshalb nie eine Handlung auf.

## Weitere

| Datei | Inhalt |
| --- | --- |
| `data.dart` | Lesen ungeprüfter Angaben (`Readable`), Kennungen, Datums- und Zeitangaben |
| `boards.dart` | Suche, Beitritt, Gründung und Einladung (`BoardsView`), eigene Schritte davor über `beforeJoin` und `beforeLeave`, Auswahl (`BoardPicker`, `pickBoard`) |
| `talk.dart` | Bezug eines Gesprächs auf einen Eintrag (`aboutEntry`, `entryOf`), `FormPage`, `FormText` |
| `place.dart` | Ort als Postleitzahlgebiet mit gerundeten Koordinaten |
| `proposal.dart`, `next_date.dart` | Terminvorschlag zu zweit und Anzeige des nächsten zugesagten Termins |
| `when.dart` | Auswahl von Tag und Uhrzeit |
| `phone.dart` | Rufnummer mit Erläuterung, Antippen kopiert sie |
| `own_data.dart` | Eigenes kopieren oder entfernen (`OwnData`), für die Einstellungen eines Bereichs |

Die Schnittstelle selbst bietet zwei reine Rechenhilfen (`codes.dart`), damit kein
Bereich weitere Pakete einbindet: `contentMark` bildet einen Prüfwert über einen
Inhalt, auf den sich eine Zustimmung bezieht, `qrCode` liefert die Felder eines
QR-Codes.

## Regeln beim Lesen fremder Karten

1. Jede Angabe wird mit einem Höchstmaß gelesen; Unbekanntes entfällt.
2. Fristen werden auf die im Bereich vorgesehene Höchstdauer begrenzt.
3. Zeitangaben in der Zukunft gelten nicht als Einstelldatum.
4. Verweise auf Einträge enthalten Kennung und Eigentümer.
