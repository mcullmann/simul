# Pflichtenheft-Vorschlag (Entwurf, 19.12.2026)

> Abgeloest durch [SPEC.md](../SPEC.md) (20.12.2026). Dieser Entwurf bleibt nur als Historie; bei Widerspruechen gilt SPEC.md.

Grundlage fuer das SPEC-Interview. Quelle: Doc "Matrix-Client: Funktionsvergleich und Pflichtenheft-Vorschlag".

## Kernidee
Gemeinsame Inbox fuer WhatsApp, Signal, Telegram und Discord ueber mautrix-Bridges auf dem eigenen Homeserver.
Der Client spricht nur Matrix. Anrufe der Fremddienste werden von den Bridges nicht uebertragen.

## Muss (1.0)
1. Login (Passwort, OIDC), Geraeteverifizierung (Emoji/QR), Schluessel-Backup
2. Gemeinsame Inbox, Herkunft je Raum per Symbol (WhatsApp, Signal, Telegram, Discord, Matrix)
3. Filter: ungelesen, Favoriten, DMs, Gruppen, je Dienst; gespeicherte Filter
4. Verlauf: Text, Bilder, Videos, Dateien, Sprachnachrichten, Antworten, Reaktionen, Bearbeiten, Loeschen, Lesebestaetigungen, Tippanzeige
5. Senden: Text, Medien, Dateien, Antworten, Reaktionen; Entwuerfe je Raum
6. Volltextsuche ueber alle Raeume inkl. verschluesselter (lokaler Index)
7. Benachrichtigungen je Raum, Ruhezeiten
8. E2EE standardmaessig, klare Statusanzeige
9. Linux und Android lauffaehig; Windows, macOS, iOS vorbereitet

## Soll (1.x)
Threads, Spaces, Umfragen, angeheftete Nachrichten, mehrere Konten, eigene Kontaktnamen und "Eine Person, alle Chats", Nachrichten planen, Bridge-Login per QR im Client

## Kann (spaeter)
Matrix-Anrufe (Element Call), Sticker-/Emoji-Pakete, lokale KI (Zusammenfassen, Antwortvorschlaege), Web-Version

## Nicht-Ziele
Anrufe aus Fremddiensten, Homeserver/Bridges im Client, Werbung, Tracking, Telemetrie

## Nicht-funktional
Matrix-Rust-SDK fuer Krypto (keine eigene Kryptografie), lokale DB verschluesselt mit Schluessel im OS-Schluesselbund, keine Geheimnisse in Logs,
Push ohne Nachrichtentext, Start bis Inbox < 2 s mit Cache, Sliding Sync, Offline-Lesen und Sende-Warteschlange, Barrierefreiheit,
Tests gegen lokalen Testserver, CI-Builds fuer alle Plattformen, kein Merge auf main ohne gruene Tests

## Offene Fragen fuer das Interview
1. Nutzerkreis (nur der Gruender, enger Kreis, spaeter andere)?
2. Homeserver: eigener (Synapse/Continuwuity) oder Anbieter? (Fernzugriff, Push)
3. Welche Bridges zuerst?
4. Erste Alltagsplattform: Android oder Linux-Desktop?
5. Groesster Aergernis-Punkt der heutigen Apps (Alleinstellungsmerkmal)?
6. Wie wichtig ist "Eine Person, alle Chats"?
7. Lokale KI in 1.0 oder spaeter?
8. Name und Erscheinungsbild?
