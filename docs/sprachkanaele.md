# Sprachkanäle

Ein Sprachkanal ist ein Kanal einer Community, der vorrangig dem Gespräch dient.
Der Beitritt erfolgt mit einem Klick, ohne Klingelzeichen; die Teilnahme besteht
unabhängig davon, ob weitere Personen anwesend sind.

## Abgrenzung zum Anruf

| | Anruf | Sprachkanal |
| --- | --- | --- |
| Beginn | Klingelzeichen bei den übrigen Mitgliedern | kein Klingelzeichen |
| Ende | mit dem Auflegen des letzten Gegenübers | nur durch eigenes Verlassen |
| Wechsel in einen anderen Raum | zuvor auflegen | Klick auf den anderen Sprachkanal |
| Eingehender Anruf währenddessen | wird nicht gemeldet | klingelt; Annehmen verlässt den Kanal |

Medientransport und Ende-zu-Ende-Verschlüsselung sind in beiden Fällen identisch.

## Datenmodell

- Raumart `org.matrix.msc3417.call` (MSC3417). Das Zusammenspiel mit anderen
  Matrix-Programmen ist nicht geprüft.
- Die Anwesenheit ergibt sich aus den Teilnahme-Ereignissen
  `org.matrix.msc3401.call.member`. `Account::channels` liefert sie je Kanal als
  `callers`, jedoch nur für bereits betretene Kanäle.
- Eine Teilnahme gilt vier Stunden und wird alle drei Stunden unter Beibehaltung
  ihres Beginns erneuert (`Membership::renew`). Eine gehobene Hand bezieht sich
  auf das vorherige Ereignis und entfällt dabei.

## Mikrofon

Der gewünschte Zustand folgt aus vier Größen: offen ist das Mikrofon genau dann,
wenn es weder stummgeschaltet noch der Ton abgeschaltet ist und, bei aktiver
Sprechtaste, diese gehalten wird. `CallController._applyMicrophone` führt
Änderungen nacheinander aus, sodass nach schnellem Drücken und Loslassen der
letzte Zustand gilt. Nach dem Loslassen bleibt das Mikrofon 200 ms offen.

Linux meldet das Loslassen über `XGrabKey`. Windows meldet nur das Drücken;
der Zustand der Taste wird dort alle 30 ms abgefragt. Ist er nicht feststellbar,
schließt das Mikrofon. Die belegte Taste erreicht das Spiel nicht. Zulässig sind
F1 bis F12 sowie Kombinationen mit Strg, Alt oder Super, keine Maustasten.

## Datenschutz

- Der Homeserver erkennt, wer wann in welchem Sprachkanal ist; dies gilt ebenso
  für Anrufe. Der Inhalt des Gesprächs bleibt ihm verborgen.
- Alle Mitglieder des Kanals sehen, wer anwesend ist.
- Die Lautstärke einzelner Personen wird mit deren Matrix-ID ausschließlich
  lokal in `settings.json` gespeichert.
- Welches Spiel läuft, wird weder ermittelt noch übertragen.

## Aufbau

- `rust/src/core/community.rs`, `call.rs`: Raumart, Anwesenheit, Teilnahme.
- `lib/src/voicechannel/`: Teilnehmerzeilen, Kacheln, Sprachleiste, Einstellungen.
- `lib/src/call/call_controller.dart`: Zustand der Teilnahme, Mikrofon, Ton.
