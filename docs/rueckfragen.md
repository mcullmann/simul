# Rückfragen und Aufträge per Matrix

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

Legt ein Client wie Element das Bot-Konto an, erzeugt er dabei eine eigene
Cross-Signing-Identität, auf die das Werkzeug keinen Zugriff hat. In diesem Fall
ersetzt `rueckfrage zuruecksetzen <vorgang>` diese Identität. Bei matrix.org ist
das innerhalb von zehn Minuten unter der ausgegebenen Adresse mit dem Bot-Konto
zu bestätigen. Der Befehl darf nur auf ein Konto angewendet werden, das
ausschließlich dem Bot dient.

Zusätzlich muss die Netzwerkfreigabe der Umgebung den Homeserver enthalten.

## Grenzen

- Die Umgebungsvariablen sind für jede Sitzung lesbar, die dieselbe Umgebung
  nutzt. Das Bot-Konto sollte deshalb ausschließlich diesem Zweck dienen.
- Der Betreiber des Homeservers sieht keine Inhalte, wohl aber Beteiligte und
  Zeitpunkte.
- Die Identität des Empfängers gilt beim ersten Kontakt eines Geräts als echt
  (Trust on First Use); ein Abgleich per Emoji findet nicht statt.
- Ohne den Dienst `brieftraeger` werden Antworten nur in wachsenden Abständen
  abgeholt, und Sprachnachrichten bleiben unübersetzt.

## Dienst `brieftraeger`

### Aufgabe

Der Dienst (`rust/examples/brieftraeger.rs`) läuft dauerhaft auf einem eigenen
Rechner, liest im selben Raum mit und übergibt jede Nachricht des Empfängers
unmittelbar an eine geplante Aufgabe von Claude. Er baut ausschließlich
ausgehende Verbindungen auf: zum Homeserver und zu `api.anthropic.com`.

### Ablauf

1. Eine Marke bezeichnet die zuletzt weitergereichte Nachricht. Sie rückt erst
   nach erfolgreicher Übergabe vor. Nachrichten während eines Ausfalls werden
   daher nachgeholt; im Fehlerfall ist eine doppelte Übergabe möglich.
2. Sprachnachrichten wandelt whisper.cpp lokal in Text um. Der erkannte Text
   wird zur Kontrolle in den Raum zurückgeschrieben.
3. Übergeben werden Text, Kennung, die Nachricht, auf die sich der Text bezieht,
   und die zuletzt gestellte Frage. Ein 👀 bestätigt die Übergabe.
4. Den Empfänger innerhalb von Claude bestimmt der Skill `matrix-post`.

Der Inhalt verlässt damit die Ende-zu-Ende-Verschlüsselung von Matrix und wird
über TLS an Anthropic übertragen, wie jede Eingabe in Claude.

### Einrichtung

`scripts/brieftraeger-installieren.sh <Programm>` installiert Dienst,
whisper.cpp und Sprachmodell für den angemeldeten Benutzer. Die Zugangsdaten
trägt der Benutzer selbst in `~/.config/simul-brieftraeger/env` ein. Zu den
Werten aus der obigen Tabelle kommen `BRIEFTRAEGER_URL` und
`BRIEFTRAEGER_TOKEN` hinzu; beide zeigt Claude beim Anlegen des API-Auslösers
der geplanten Aufgabe an.

### Messwert

Eine synthetisch erzeugte deutsche Aufnahme von etwa sieben Sekunden wurde auf
vier CPU-Kernen der Cloud-Umgebung mit `large-v3-turbo-q5_0` in 44 Sekunden bis
auf ein Wort richtig erkannt. Das kleinere Modell `small-q5_1` benötigte
10 Sekunden, veränderte jedoch den Sinn.

## Prüfung

```bash
scripts/testserver.sh start
cd rust
cargo build --examples && cargo test --test rueckfrage --test brieftraeger
```

Der vorangestellte Bau ist nötig, weil `cargo test --test` Beispiele nicht neu
übersetzt.
