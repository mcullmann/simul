# Verschwindende Nachrichten

In den Angaben zu einem Chat lässt sich festlegen, nach welcher Zeit
Nachrichten verschwinden: nach einer Stunde, einem, 7, 30 oder 90 Tagen. Die
Einstellung gilt für alle im Chat. Ändern darf sie, wer im Raum die Rechte dafür
hat. Neben dem Namen des Chats steht eine Uhr mit der Dauer.

Die Dauer gilt auch für ältere Nachrichten. Der Dialog warnt davor, weil
Gelöschtes nicht wiederkommt.

## Was genau geschieht

| Wo | Wirkung |
|---|---|
| Verlauf, Suche, Chatliste | Simul blendet abgelaufene Nachrichten aus, auch in offenen Chats und ohne Verbindung. |
| Server, eigene Nachrichten | Simul löscht sie, solange es läuft. Was in der Zwischenzeit abgelaufen ist, folgt nach dem nächsten Start. Danach fehlt der Inhalt in jedem Client. |
| Server, Nachrichten anderer | Löscht deren Simul oder der Server selbst, wenn sein Betreiber das eingeschaltet hat. |

Der Verlauf beim Server wird höchstens einmal am Tag durchgesehen. Dort liegen
auch eigene Nachrichten, die dieses Gerät nie geladen hat. Je Durchgang werden
höchstens 20 gelöscht, weil Server sonst bremsen. Bei langen Verläufen dauert
das Nachholen deshalb.

## Format

Die Dauer steht nach
[MSC1763](https://github.com/matrix-org/matrix-spec-proposals/pull/1763) im
Raumzustand. Simul setzt sie unter zwei Namen: `m.room.retention` lesen Server
wie Synapse, `org.matrix.msc1763.retention` lesen Clients, solange der Vorschlag
nicht verabschiedet ist. Beides ist für den Server lesbar, der Inhalt der
Nachrichten bleibt verschlüsselt. Umsetzung: `rust/src/core/vanish.rs`.

## Grenzen

- Niemand kann verhindern, dass jemand eine Nachricht vorher abschreibt oder ein
  Bildschirmfoto macht. Clients, die den Vorschlag nicht kennen, zeigen
  Nachrichten anderer weiter an, bis sie beim Server gelöscht sind.
- Hochgeladene Dateien verlieren mit der Nachricht ihren Schlüssel. Die
  verschlüsselten Daten selbst liegen weiter beim Server, denn Matrix kennt keinen
  Weg, sie als Nutzer zu löschen.
- Zahlungen und Einträge der Gruppenkasse bleiben, weil sonst ihr Stand nicht
  mehr stimmt. Reaktionen bleiben beim Server liegen, sind aber nicht mehr zu
  sehen. Löscht der Server selbst, betrifft das auch diese Einträge.
- In Foren bietet Simul die Einstellung nicht an.

## Geprüft und ungeprüft

Geprüft sind Ausblenden, Löschen und Ausschalten gegen Conduit und Synapse.
Ungeprüft sind Server mit eigener Löschung und andere Clients.
