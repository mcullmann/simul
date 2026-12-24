# Rückfragen per Matrix

## Gegenstand

Das Werkzeug `rueckfrage` (`rust/examples/rueckfrage.rs`) überträgt Rückfragen
aus einer Claude-Sitzung in einen Ende-zu-Ende-verschlüsselten Matrix-Raum und
liest die dort gegebenen Antworten aus. Es ist nicht Bestandteil der App. Wann
Claude es einsetzt, regelt der Skill `.claude/skills/rueckfrage-matrix`.

## Aufbau

Ein eigenes Bot-Konto führt mit dem Empfänger einen Direktchat. Jeder
Arbeitsthread meldet sich als eigenes Gerät des Bot-Kontos an. Beim ersten
Aufruf entstehen die Cross-Signing-Identität und eine Schlüssel-Sicherung;
jedes weitere Gerät wird mit `RUECKFRAGE_SCHLUESSEL` verifiziert.

Der Zustand eines Geräts liegt, mit demselben Schlüssel verschlüsselt, unter
`RUECKFRAGE_ORDNER/<vorgang>`. Er überdauert dadurch einen Wechsel des
Containers. Je Vorgang darf nur ein Aufruf zur selben Zeit laufen.

## Zuordnung der Antworten

1. Eine Antwort auf die Frage oder eine Nachricht in ihrer Unterhaltung gehört
   stets zu dieser Frage.
2. Eine Nachricht ohne Bezug gehört zur zuletzt gestellten Frage.
3. Eine nachträgliche Bearbeitung ersetzt den Text der Antwort.

Gewertet werden nur verschlüsselte Nachrichten des Empfängers, die von einem
durch ihn verifizierten Gerät stammen.

## Einrichtung

Die Werte werden in den Projekteinstellungen unter „Cloud environment“ als
Umgebungsvariablen eingetragen, niemals im Repository oder im Chat. Sie gelten
für neu gestartete Threads.

| Variable | Bedeutung |
| --- | --- |
| `RUECKFRAGE_BENUTZER` | Benutzername des Bot-Kontos |
| `RUECKFRAGE_PASSWORT` | Passwort des Bot-Kontos |
| `RUECKFRAGE_SCHLUESSEL` | frei gewählte, lange Zufallszeichenfolge; darf nicht dem Passwort gleichen |
| `RUECKFRAGE_EMPFAENGER` | Matrix-Kennung des Empfängers, `@name:server` |
| `RUECKFRAGE_HOMESERVER` | optional, Vorgabe `https://matrix-client.matrix.org` |
| `RUECKFRAGE_ORDNER` | optional, Vorgabe `/mnt/project-files/rueckfragen` |

Zusätzlich muss die Netzwerkfreigabe der Umgebung den Homeserver enthalten.

## Grenzen

- Die Umgebungsvariablen sind für jede Sitzung lesbar, die dieselbe Umgebung
  nutzt. Das Bot-Konto sollte deshalb ausschließlich diesem Zweck dienen.
- Der Betreiber des Homeservers sieht keine Inhalte, wohl aber Beteiligte und
  Zeitpunkte.
- Die Identität des Empfängers gilt beim ersten Kontakt eines Geräts als echt
  (Trust on First Use); ein Abgleich per Emoji findet nicht statt.
- Antworten werden in wachsenden Abständen abgeholt, nicht sofort zugestellt.
- Sprachnachrichten werden erkannt, aber nicht in Text umgewandelt.

## Prüfung

```bash
scripts/testserver.sh start
cd rust
cargo build --example rueckfrage && cargo test --test rueckfrage
```

Der vorangestellte Bau ist nötig, weil `cargo test --test` Beispiele nicht neu
übersetzt.
