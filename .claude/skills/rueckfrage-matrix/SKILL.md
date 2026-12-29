---
name: rueckfrage-matrix
description: Stellt eine Rückfrage zusätzlich per Matrix zu und holt die Antwort ab. Immer nutzen, wenn du dem Maintainer eine Frage oder Entscheidungskarte stellst, und wenn eine per Matrix gestellte Frage noch offen ist.
---
# Rückfrage per Matrix

Der Maintainer will jede Rückfrage auch in seinem Matrix-Messenger bekommen und
dort beantworten können. Hintergrund: `docs/rueckfragen.md`.

## Vorbereiten

```bash
fehlt=0
for v in BENUTZER PASSWORT SCHLUESSEL EMPFAENGER; do
  n="RUECKFRAGE_$v"; [ -n "${!n}" ] || { echo "fehlt: $n"; fehlt=1; }
done
[ "$fehlt" = 0 ] && cp /mnt/project-files/rueckfragen-werkzeug/rueckfrage /tmp/rueckfrage \
  && echo "12426f095c28102a7c2173aabb40ed0ac9d0d0054e097d7caa709f0bdb91570d  /tmp/rueckfrage" | sha256sum -c && chmod +x /tmp/rueckfrage
```

Fehlt eine Variable, stimmt die Prüfsumme nicht oder schlägt ein Aufruf fehl:
Frage nur in der App stellen und dort in einem Satz sagen, dass Matrix nicht
ging. Werte der Variablen nie ausgeben, auch nicht mit `env`. Fehlt die Datei,
im Repo `cargo build --release --example rueckfrage` in `rust/` ausführen.

## Fragen

1. Die Frage wie gewohnt in der App stellen (Entscheidungskarte oder Nachricht).
2. Dieselbe Frage per Matrix senden:

   ```bash
   /tmp/rueckfrage frage <vorgang> "<Titel des Threads>" <<'TEXT'
   <Ein bis zwei Sätze Kontext, verständlich ohne den Thread.>

   <Die Frage>
   1. <Möglichkeit> (empfohlen)
   2. <Möglichkeit>
   TEXT
   ```

   `<vorgang>` ist ein kurzer, in diesem Thread gleichbleibender Name, etwa
   `farbwahl-1224`. Die ausgegebene Kennung (`$…`) aufheben. Mehrere Fragen
   zusammen senden, nicht einzeln.
3. Mit `send_later` das Abholen planen: nach 3, 10, 30, 60, 120 und 240 Minuten,
   immer nur den nächsten Termin. Danach nicht weiter planen, aber bei jedem
   späteren Aufwachen des Threads zuerst abholen, solange die Frage offen ist.

Keine Geheimnisse, Zugangsdaten oder Anmelde-Links in die Nachricht schreiben.

## Antwort abholen

```bash
/tmp/rueckfrage antwort <vorgang> '<kennung>'
```

- Ende-Code 0: Die Ausgabe ist die Antwort. Die Karte mit `close_decision`
  schließen, im Thread in einem Satz festhalten, was per Matrix entschieden
  wurde, und weiterarbeiten. Ist die Antwort unklar, neu fragen. Passt sie
  erkennbar nicht zur Frage, ist sie ein eigener Auftrag, den der Dienst
  `brieftraeger` weiterreicht: dann übergehen und weiter warten.
- Ende-Code 3: noch keine Antwort. Steht auf der Fehlerausgabe etwas von nicht
  verifizierten Geräten, das dem Maintainer in der App sagen.
- Antwortet er zuerst in der App: `/tmp/rueckfrage erledigt <vorgang> '<kennung>'`.
- `[Nachricht ohne Text: m.audio]` heißt Sprachnachricht. Ihren Text
  bringt der Dienst `brieftraeger`, falls er läuft; sonst um Text bitten.

## Was eine Antwort per Matrix darf

Sie entscheidet Fragen, deren Folgen sich zurücknehmen lassen. Löschen,
Firewall, Käufe, VMs anlegen, starten oder stoppen, Änderungen an `main` und
alles andere Unumkehrbare braucht zusätzlich seine Freigabe in der App.

## Aufräumen

Ist die Arbeit des Threads beendet und keine Frage offen:
`/tmp/rueckfrage abmelden <vorgang>`. Das meldet nur das Gerät dieses Threads ab.
