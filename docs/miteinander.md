# Miteinander im Chat

Dieses Dokument beschreibt vier Funktionen des privaten Bereichs: kleine
Programme, Briefe und Zeitkapseln, das gemeinsame Schauen und Hören sowie die
„offene Tür“. Es erläutert das zugrunde liegende Datenmodell, die Schnittstelle
für eigene Programme und die bekannten Grenzen.

## 1. Datenmodell

### 1.1 Karte und Zug

Alle Funktionen außer der offenen Tür beruhen auf zwei Ereignisarten:

| Ereignis | Bedeutung |
| --- | --- |
| `m.room.message` mit dem Feld `app.simul.together` | **Karte.** Sie erscheint im Verlauf. Andere Clients zeigen den gewöhnlichen Text der Nachricht. |
| `app.simul.move` mit Bezug `m.reference` auf die Karte | **Zug.** Er erscheint nicht im Verlauf und verändert den Stand der Karte. |

Die Karte trägt folgende Angaben:

| Feld | Inhalt |
| --- | --- |
| `v` | Version des Formats, derzeit 1 |
| `kind` | Name des Programms |
| `title` | Überschrift, höchstens 120 Zeichen |
| `data` | Anfangsangaben als JSON-Text, höchstens 20 KB |
| `opens_ms` | optional: Zeitpunkt, bis zu dem der Inhalt verborgen bleibt |

JSON steht als Text im Ereignis, weil Matrix in Ereignissen keine
Gleitkommazahlen zulässt und Programme davon unabhängig bleiben sollen.

### 1.2 Bestimmung des Standes

Ein zentraler Schiedsrichter existiert nicht. Jedes Gerät berechnet den Stand
aus der Karte und allen Zügen in der Reihenfolge des Servers. Daraus folgen zwei
Anforderungen an jedes Programm:

1. **Determinismus.** Der Stand darf nur von Karte und Zügen abhängen. Zufall
   gehört in die Angaben der Karte oder in einen Zug, nicht in die Berechnung.
2. **Prüfung.** Züge stammen von fremden Geräten. Unzulässige, doppelte oder
   verspätete Züge werden übergangen, nicht korrigiert.

Zeitabhängige Regeln verwenden `ProgramTable.now()`, eine Schätzung der
Serverzeit aus der Bestätigung eigener Züge.

## 2. Ein eigenes Programm

### 2.1 Schnittstelle

Ein Programm erweitert `ChatProgram` (`lib/src/together/program.dart`):

| Bestandteil | Aufgabe |
| --- | --- |
| `id` | unveränderlicher Name; er steht in den Karten |
| `name`, `tagline`, `icon` | Eintrag in der Auswahl „Miteinander“ |
| `setUp` | erfragt Anfangsangaben und liefert eine `NewCard` |
| `buildCard` | Ansicht im Verlauf, ohne Rahmen und Überschrift |
| `buildPage` | optionale große Ansicht |

Zugang zu den Daten erhält es ausschließlich über `ProgramTable`: die eigene
Karte, deren Züge und die Namen der Anwesenden. Der übrige Chat, Kontakte,
Dateien und das Netz sind nicht erreichbar. Ein Test in `test/programs_test.dart`
erzwingt diese Trennung, indem er die Importe aller Dateien unter
`lib/src/together/programs/` prüft.

### 2.2 Beispiel

Das folgende Programm zählt, wer beim Vereinsabend mitkommt.

```dart
import 'package:material_ui/material_ui.dart';

import '../program.dart';

class HeadCount extends ChatProgram {
  const HeadCount();

  @override
  String get id => 'wer-kommt';
  @override
  String get name => 'Wer kommt';
  @override
  String get tagline => 'Alle tragen sich selbst ein.';
  @override
  IconData get icon => Icons.how_to_reg_outlined;

  @override
  Future<NewCard?> setUp(BuildContext context) async =>
      const NewCard(title: 'Wer kommt', text: 'Wer kommt? Bitte antworten.');

  @override
  Widget buildCard(BuildContext context, ProgramTable table) {
    final coming = <String>{};
    for (final move in table.moves) {
      switch (move.data['coming']) {
        case true:
          coming.add(move.by);
        case false:
          coming.remove(move.by);
      }
    }
    final mine = coming.contains(table.me);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          coming.isEmpty ? 'Noch niemand' : coming.map(table.nameOf).join(', '),
        ),
        TextButton(
          onPressed: () => table.play(context, {'coming': !mine}),
          child: Text(mine ? 'Absagen' : 'Zusagen'),
        ),
      ],
    );
  }
}
```

### 2.3 Vorgehen

1. Eine Datei unter `lib/src/together/programs/` anlegen.
2. Das Programm in die Liste `chatPrograms` in `lib/src/together/together.dart`
   eintragen.
3. Die Auswertung der Züge als reine Funktion schreiben und mit ungültigen,
   doppelten und vertauschten Zügen testen.
4. Bausteine und Regeln aus [gestaltung.md](gestaltung.md) verwenden.

Programme werden mit Simul übersetzt. Ein Nachladen von Programmen aus dem Chat
ist nicht vorgesehen; es erforderte eine abgeschottete Laufzeitumgebung.

### 2.4 Verhaltensregeln

Meldungen (`notify`, `note`) sind nur zulässig, wenn jemand am Zug ist.
Ranglisten über mehrere Karten, Serien, Abzeichen und Aufforderungen zur Rückkehr
sind ausgeschlossen. Jedes Programm hat ein erkennbares Ende oder ruht ohne
Hinweis.

### 2.5 Mitgelieferte Programme

| Name | `kind` | Art |
| --- | --- | --- |
| Einkaufsliste | `einkaufsliste` | gemeinsam bearbeitete Liste |
| Vier gewinnt | `vier-gewinnt` | abwechselnd, zu zweit |
| Stadt, Land, Fluss | `stadt-land-fluss` | gleichzeitig, mit Frist |
| Quiz | `quiz` | jeder in eigenem Tempo |

## 3. Briefe und Zeitkapseln

Ein Brief (`brief`) enthält Text und Bilder und wird zu einem gewählten Zeitpunkt
sichtbar. In eine Zeitkapsel (`zeitkapsel`) können bis dahin alle Mitglieder des
Chats etwas hineinlegen; jede Beilage ist ein Zug.

**Grenze der Vertraulichkeit.** Der Inhalt wird sofort und Ende-zu-Ende-
verschlüsselt übertragen. Der Kern gibt ihn vor `opens_ms` nicht an die
Oberfläche weiter; er befindet sich jedoch bereits auf den Geräten der
Empfänger. Ein veränderter Client könnte ihn vorzeitig anzeigen. Ebenso wirkt
eine vorgestellte Geräteuhr. Die Funktion beruht daher auf Vereinbarung, nicht
auf einem kryptographischen Zeitschloss.

**Verschwindende Nachrichten.** Eine im Chat eingestellte Löschfrist gilt auch für
Karten. Ein Brief, dessen Ankunft nach dieser Frist läge, wird daher nicht
angenommen. Wird die Frist erst nachträglich gesetzt, kann ein Brief vor seiner
Ankunft verschwinden.

## 4. Gemeinsam schauen und hören

Die Karte (`gemeinsam-schauen`) nennt eine Folge von Filmen oder Musikstücken.
Diese liegen als Datei im Chat, oder jeder wählt seine eigene Kopie. Übertragen
werden nur Steuerbefehle (Wiedergabe, Pause, Stelle, Stück) und die Anwesenheit.
Jedes Gerät spielt lokal und gleicht seine Stelle mit der Serverzeit ab. Der Ton
der Runde entsteht durch einen gewöhnlichen Gruppenanruf im selben Chat.

Inhalte von Streamingdiensten werden nicht unterstützt. Welche Formate laufen,
bestimmt das Betriebssystem, siehe [videos.md](videos.md).

## 5. Offene Tür

Wer die Tür öffnet, zeigt ausgewählten Menschen für höchstens zwölf Stunden, dass
er gern reden würde. Die Mitteilung (`app.simul.door`) wird verschlüsselt von
Gerät zu Gerät gesendet und in keinem Raum gespeichert. Angenommen wird sie nur
von Menschen, mit denen bereits ein Chat zu zweit besteht. Mit Ablauf der Frist,
durch Schließen oder mit Beginn eines Anrufs endet sie. Kreise von Menschen
werden nur in den lokalen Einstellungen gespeichert.

## 6. Sichtbarkeit für den Server

| Funktion | Der Server erkennt | Der Server erkennt nicht |
| --- | --- | --- |
| Karten und Züge in verschlüsselten Chats | Absender, Zeit und den Bezug eines Ereignisses auf eine Nachricht | Programm, Titel, Inhalt, Öffnungszeitpunkt |
| Offene Tür | dass eine Gerätenachricht an bestimmte Personen ging | Art, Dauer und Notiz |

In unverschlüsselten Chats sind Karten und Züge für den Server lesbar.

## 7. Bekannte Grenzen

- Je Karte werden höchstens 5000 Züge gelesen.
- Der Testserver Conduit liefert Bezüge nicht seitenweise. Bleibt die Antwort
  leer, durchsucht der Kern den Verlauf bis zur Karte, höchstens 2000 Ereignisse.
- Offene Türen erreichen nur Geräte, die Simul verwenden.
- Eine Meldung über einen angekommenen Brief erscheint nur, während Simul läuft.
- Das gemeinsame Abspielen ist unter Linux mit einer echten Datei geprüft. Für
  Windows, macOS, Android und iOS steht eine Prüfung am Gerät aus.

## 8. Prüfung

```
(cd rust && cargo test --test together)
flutter test test/programs_test.dart test/letters_test.dart test/watch_test.dart test/door_test.dart
flutter test integration_test/together_test.dart -d linux
```

Der erste und der dritte Befehl benötigen den lokalen Testserver.
