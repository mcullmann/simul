# Gestaltung der Bereiche

Alle Bereiche sollen aussehen wie Teile derselben App: ruhig, sachlich, mit viel
Luft. Der Inhalt fällt auf, nicht die Oberfläche. Maßstab ist der Bereich
„Kennenlernen“.

## Regeln

1. **Neutrale Flächen.** Hintergrund, Karten und Felder kommen aus `context.skin`
   (`background`, `surface`, `surfaceRaised`). Keine bunten Flächen, keine
   Farbverläufe, keine gezeichneten Schmuckformen.
2. **Eine Farbe je Bereich, sparsam.** Sie steht nur auf der wichtigsten Handlung,
   auf Gewähltem und auf kleinen Symbolen. Eine zweite Farbe nur, wo sie etwas
   bedeutet: `skin.danger` für Warnungen.
3. **Je Seite eine Haupthandlung** als gefüllter Knopf. Alles andere ist umrandet
   oder nur Text.
4. **Bilder sind Fotos.** Fehlt eins, steht dort `NoPicture`: ein kleines graues
   Symbol auf neutraler Fläche.
5. **Symbole** aus Material, umrissen (`_outlined`), 18 bis 24 Pixel, je Zeile
   höchstens eins. Emojis nur in Texten der Nutzer.
6. **Zahlen und Preise sind Schrift**, fett unter dem Bild, kein Schild und kein
   Aufkleber.
7. **Texte** sind kurze, vollständige Aussagen im Du. Kein Ausrufezeichen, kein
   Witz, kein Lob, keine Verniedlichung. Knöpfe nennen die Handlung: „Anzeige
   aufgeben“, „Ablehnen“, „Zum Gespräch“. Leere Seiten sagen, was hier stehen wird,
   und bieten den ersten Schritt an.
8. **Bewegung** nur als Antwort auf eine Eingabe, höchstens 200 Millisekunden, und
   gar nicht, wenn das System Animationen abschaltet.

## Maße

| Was | Wert |
| --- | --- |
| Rand der Seite | 16 |
| Breite des Inhalts | höchstens 680, Raster bis 1100 |
| Innenabstand einer Karte | 16 |
| Abstand zwischen Karten | 12 |
| Abstand zwischen Auswahlknöpfen | 8 |
| Seitentitel | 22, Stärke 700 |
| Abschnitt | 17, Stärke 700 |
| Text | 15 bis 16 |
| Nebensächliches | 13 bis 14 in `textMuted` |
| Rundungen | nur `skin.cardRadius` und `skin.controlRadius` |

## Bausteine

Aus `lib/src/plugin/kit/kit.dart`. Was es dort gibt, baut kein Plugin noch einmal.

| Baustein | Wofür |
| --- | --- |
| `PageList` | Seite zum Rollen mit richtiger Breite |
| `Heading` | Überschrift eines Abschnitts |
| `Panel` | Karte in einer Liste oder Gruppe von Angaben |
| `Segments` | zwei bis vier Ansichten derselben Seite |
| `Choices` | Auswahl aus kurzen Wörtern, auch als Filter |
| `Picker` | Auswahl aus einer Liste, wenn die Wörter lang oder viele sind |
| `Tag`, `Facts`, `Details` | Merkmale, Kurzangaben, Tabelle aus Bezeichnung und Wert |
| `NoPicture` | Platzhalter für ein fehlendes Bild |
| `BottomActions` | feste Leiste unten: Nebensache links, Haupthandlung rechts |
| `WithAction` | schwebender Knopf für das Anlegen auf Übersichten |
| `Notice` | Hinweis; `strong` für Warnungen |
| `ChatPanel` | Karte im Gespräch |
| `DayTimeField`, `pickDay`, `pickTime`, `MonthGrid` | Tag und Uhrzeit, Monatsansicht |
| `Proposals` | Terminvorschlag zu zweit: Knopf und Karte im Gespräch |
| `OwnData` | Eigenes kopieren oder entfernen, für die Einstellungen eines Bereichs |
| `kit/rounds/` | Angebot mit Plätzen, Anfrage, Zusage und Gruppe (Treffen, Mitspieler, Mitfahren) |
| `kit/circle/` | fester Kreis mit gemeinsamem Kalender und Einträgen, die alle ändern (Familie, Verein) |
| `FormPage`, `FormText` | Seite zum Ausfüllen, sagt unten, was noch fehlt |
| `PlaceField`, `showPlace`, `showDistance` | Ort als Postleitzahlgebiet wählen und zeigen |
| `CardMenu`, `RiskNotice`, `checkPersonal` | melden und blockieren, vor Betrug warnen, vor Persönlichem nachfragen |
| `BoardsView`, `BoardPicker`, `BoardBar` | Tafeln finden, gründen, auswählen |
| `AreaStore`, `Entry` | Einträge eines Bereichs laden, ändern und für Neue lesbar halten |
| `ChatCards` | Karten eines Gesprächs mitlesen, etwa für eine Leiste darüber |
| `openPage`, `openSheet`, `confirm`, `askText`, `attempt` | Seiten, Blätter, Rückfragen, Fehler |

Knöpfe, Felder und Auswahlknöpfe haben ihr Aussehen aus dem Theme, eigene Stile
dafür sind nicht nötig.

`kit/rounds/` und `kit/circle/` haben eigene Bibliotheken und stehen nicht in
`kit.dart`; ihren Aufbau beschreibt `docs/gemeinschaft.md`.

Die Bausteine für Tafeln, Einträge und Schutz beschreibt `docs/plugin-bausteine.md`.

## Farben

Ruhige, dunkle Töne ähnlicher Stärke. Auf dunklem Grund hellt Simul sie selbst auf.

| Bereich | Farbe |
| --- | --- |
| Kennenlernen | `0xFF8E2C48` |
| Aufgaben | `0xFF34568B` |
| Marktplatz | `0xFF1E6470` |
| Treffen | `0xFF5A4A9C` |
| Familie | `0xFF8A5A1C` |
| Verein | `0xFF3E6B3A` |
| Mitspieler | `0xFF7A3A86` |
| Mitfahren | `0xFF2C5C8F` |
| Nachbarschaft | `0xFF5C6B1E` |
| Selbsthilfe | `0xFF4A6470` |
| Frag jemanden | `0xFF94482C` |
| Sprachtandem | `0xFF1D6B8A` |
| Generationen | `0xFF84506A` |
| Wohnen | `0xFF6B5A40` |

## Ausnahme

Im Bereich „Kennenlernen“ fühlen sich die drei Arten der Suche bewusst verschieden
an: Beziehung ruhig, One-Night dunkel und zum Wischen, Freundschaft nach
Interessen. Maße, Bausteine und Ton der Texte bleiben dieselben.
