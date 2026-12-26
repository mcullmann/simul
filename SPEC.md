# SPEC: Simul (vorläufiger Name)

Stand: 20.12.2026. Grundlage: SPEC-Interview mit dem Projektgründer und das Doc
„Matrix-Client: Funktionsvergleich und Pflichtenheft-Vorschlag“.
Diese Datei ist verbindlich. `docs/pflichtenheft-vorschlag.md` ist der ältere Entwurf und gilt nur noch als Historie.

## 1. Mission

Ein Messenger für jede Art von Kommunikation: Alltag, Familie, Beruf, Gaming, Vereine und Organisationen.
Er soll WhatsApp, Signal, Telegram und Discord langfristig überflüssig machen.

Leitsatz: **Performant, funktioniert einfach, kann alles, bleibt aber einfach.**
Wer will, stellt ihn sich unter „Erweitert“ so ein, wie er ihn gern hätte.

## 2. Leitlinien

1. **Ein Messenger für alles.** Privatchats, Gruppen, Communities mit Kanälen, Anrufe.
2. **Es funktioniert einfach.** Leistung und Zuverlässigkeit sind Muss-Kriterien, kein Feinschliff.
3. **Einfacher Standard, alles Weitere unter „Erweitert“.**
4. **Sicher ohne Nachdenken.** Ende-zu-Ende-Verschlüsselung immer an, keine Telemetrie.
5. **Offen.** Open Source, keine Werbung, kein Datenverkauf.
6. **Nur Matrix.** Der Client spricht ausschließlich das Matrix-Protokoll. Bridges sind Übergang, nicht Fundament.

## 3. Entscheidungen aus dem Interview

| Nr. | Thema | Entscheidung |
|---|---|---|
| 1 | Name | Vorläufiger Name „Simul“. Endgültiger Name offen, siehe Abschnitt 10. |
| 1 | Erscheinungsbild | Material 3, Hell- und Dunkelmodus, Akzentfarbe vom Nutzer einstellbar. |
| 2 | Lizenz | AGPL-3.0 mit CLA für fremde Beiträge. |
| 3 | Verschlüsselung | Olm/Megolm über matrix-rust-sdk (vodozemac). Keine eigene Kryptografie. MLS und Post-Quanten werden beobachtet und über SDK-Updates übernommen. |
| 4 | Homeserver | Eigene Nutzung: Synapse mit MAS (OIDC). Tests zusätzlich gegen Conduit, damit der Client nicht von einem Server abhängt. |
| 5 | Plattformen | Linux, Android, Windows, macOS und iOS aus einer Codebasis. Von Anfang an so gebaut, dass alle zeitnah gleichwertig lieferbar sind. Reihenfolge der Alltagsnutzung: Linux-Desktop, dann Android, dann der Rest. |
| 6 | Alleinstellungsmerkmal | Stabile, flüssige Anrufe; spürbar schneller als Element X; Aufbau, der auch als Discord-Ersatz taugt. Siehe Abschnitt 4. |
| 7 | Nutzerkreis | Stufe 1: der Projektgründer (Alpha). Stufe 2: sein enger Kreis (Beta). Öffentlich erst nach externer Sicherheitsprüfung. |
| 8 | Stories/Status | Nein (Nicht-Ziel). Neubewertung, falls Matrix dafür einen Standard bekommt. |
| 9 | KI | Standardmäßig aus. Kommt nicht in Phase 1, die Architektur sieht aber eine Anbieter-Schnittstelle vor (lokal oder extern). Siehe Abschnitt 7. |
| 10 | Bridges | Phase 3, Reihenfolge: WhatsApp, Signal, Telegram, Discord. |
| 11 | „Eine Person, alle Chats“ | Datenmodell in Phase 1 vorbereitet, Funktion in Phase 3. Eigene Kontaktnamen schon in Phase 1. |
| 12 | Kaltstart | Ziel unter 1 s, harte Grenze 2 s (Annahme, noch nicht bestätigt). |

## 4. Schwerpunkte aus Frage 6

Diese drei Punkte haben Vorrang vor Funktionsbreite.

### 4.1 Anrufe, die halten
- Niemand fliegt aus einem Anruf, wenn eine weitere Person beitritt oder geht.
- Kurze Netzunterbrechung oder Netzwechsel (WLAN zu Mobilfunk) trennt den Anruf nicht; die Verbindung wird ohne Zutun wiederhergestellt.
- Technik: MatrixRTC mit LiveKit als SFU, nativ angebunden statt eingebetteter Web-Ansicht. Kompatibel mit Element Call.
- Abnahme: automatischer Test mit mindestens 4 Teilnehmern, die nacheinander beitreten und gehen; kein bestehender Teilnehmer verliert die Verbindung.
- Voraussetzung auf dem Server: LiveKit und der MatrixRTC-Autorisierungsdienst. Das ist Aufgabe des Homeservers, nicht des Clients.

### 4.2 Flüssig wie die Konkurrenz
- Messbare Grenzen aus Abschnitt 8, in der CI geprüft.
- Lokaler Cache zuerst: Chatliste und Verlauf erscheinen sofort aus der lokalen Datenbank, der Server gleicht danach ab.
- Senden ist sofort sichtbar (optimistische Anzeige), mit Warteschlange bei fehlender Verbindung.

### 4.3 Ein Aufbau für Messenger und Community
- **Chats:** eine schlichte Liste wie bei WhatsApp oder Signal. Das ist die Standardansicht.
- **Communities:** Spaces erscheinen wie Server bei Discord, mit Seitenleiste, Kanälen und Kategorien.
- Kanäle stehen in ihrer Community und nicht in der Chatliste; eine Einstellung zeigt sie auch dort. Direktchats und Einladungen stehen immer in der Chatliste.
- Eigene Communities sind privat: Beitreten kann, wer eingeladen ist. Ihre Kanäle sind Ende-zu-Ende-verschlüsselt und für alle Mitglieder offen.
- Beide Ansichten nutzen dieselben Räume. Wer nur chattet, sieht nie eine Community-Ansicht.
- Voice-Räume zum Betreten (wie Discord-Voice-Kanäle) folgen in Phase 2.

## 5. Funktionsumfang

### Phase 1: Reiner Matrix-Client (Muss)
1. Anmeldung an jedem Matrix-Homeserver (Passwort, OIDC), Registrierung mit Benutzernamen ohne Telefonnummer, Geräteverifizierung per QR oder Emoji, Schlüssel-Backup und Wiederherstellung.
2. Chatliste mit Filtern (ungelesen, Favoriten, Direktnachrichten, Gruppen), gespeicherte Filter, Archiv.
3. Nachrichten: Text mit Formatierung, Bilder, Videos, Dateien, Sprachnachrichten, Antworten, Zitate, Reaktionen, Bearbeiten, Löschen, Weiterleiten, Lesebestätigungen, Tippanzeige, Entwürfe je Chat.
4. Gruppen mit Rollen und Rechten, Einladungslinks und QR-Codes.
5. Threads, Spaces mit Community-Ansicht (4.3), angeheftete Nachrichten, Umfragen.
6. Sprach- und Videoanrufe 1:1 und in Gruppen, Bildschirm teilen, Anruf-Links (4.1).
7. Selbstlöschende Nachrichten, Einmal-Ansicht für Medien, soweit der Matrix-Standard es trägt.
8. Volltextsuche über alle Chats, auch verschlüsselte (lokaler Index).
9. Benachrichtigungen je Chat (alle, Erwähnungen, stumm), Ruhezeiten.
10. Ende-zu-Ende-Verschlüsselung immer an, klarer Verifizierungsstatus.
11. Mehrere Geräte und mehrere Konten.
12. Eigene Kontaktnamen.
13. Oberfläche: einfach und aufgeräumt; Bereich „Erweitert“ für alle Anpassungen. In Phase 1 mindestens: Akzentfarbe, Hell/Dunkel, Schriftgröße, Skins und austauschbare Bausteine nach 6.1.
14. Einfaches Einladen: ein Link oder QR-Code führt neue Nutzer in wenigen Schritten zum ersten Chat.

### Phase 2: Aufholen und Übertreffen (Soll)
- Kanäle zum Senden an viele Empfänger, Voice-Räume zum Betreten.
- Nachrichten planen, Erinnerungen an Nachrichten.
- Sticker- und Emoji-Pakete, datenschutzfreundliche GIF-Suche.
- Bots und Integrationen (Matrix-Bots, Widgets, Webhooks).
- KI optional (Abschnitt 7).
- Erweitert: Themes, Dichte der Liste, Gesten, Tastenkürzel, Benachrichtigungsregeln, Speicher- und Cache-Verwaltung, Proxy, Entwickleroptionen.

### Phase 3: Bridges (Übergang)
- Anmeldung bei WhatsApp, Signal, Telegram, Discord über mautrix-Bridges direkt aus dem Client (QR-Code).
- Herkunft je Chat sichtbar, Filter je Dienst.
- „Eine Person, alle Chats“: Kontakte über Dienste zusammenführen.
- Hilfe beim Umzug: Kontakte einladen, auf Matrix zu wechseln.

### Phase 4: Eigene Geräte verbinden (Soll)
- Zwischenablage zwischen den eigenen Geräten übertragen, Ende-zu-Ende-verschlüsselt, nur zwischen verifizierten Geräten desselben Kontos. Gesendet wird auf Knopfdruck, denn in der Zwischenablage stehen oft Passwörter. Auf Wunsch sendet Simul alles Kopierte von selbst; davor steht eine Warnung, und was als vertraulich gekennzeichnet ist, bleibt auf dem Gerät.
- Weitere Funktionen nach dem Vorbild von KDE Connect, jede einzeln ein- und ausschaltbar: Dateien und Links an ein eigenes Gerät senden, Benachrichtigungen spiegeln, Gerät klingeln lassen, Medien fernsteuern.
- Standardmäßig aus. Ein Gerät sendet nur, was sein Besitzer dort freigegeben hat.

### Phase 5: Bezahlen (Kann)
- Geld bei Kontakten anfordern und Ausgaben in einer Gruppe teilen (Gruppenkasse).
- Simul fasst kein Geld an und löst keine Zahlung aus. Es zeigt einen Überweisungs-QR-Code für die Banking-App (EPC069-12) oder öffnet den Link, den der Empfänger selbst hinterlegt hat (PayPal.Me oder Wero). Bezahlt und bestätigt wird immer dort.
- Nur in verschlüsselten Chats. Ändert sich die Bankverbindung eines Kontakts seit der letzten Zahlung, warnt Simul, bevor es sie zeigt.
- Standardmäßig aus. Eingehende Anfragen sind immer sichtbar, in anderen Clients als normaler Text.

### Phase 6: Notfall-Betrieb (Kann, zuletzt)
- Alternative Übertragungswege einschaltbar, wenn Internet oder Homeserver ausfallen: von Gerät zu Gerät (WLAN, Bluetooth), über Funk im Ort (LoRa) und von Ort zu Ort (Funkmodem, etwa CB-Funk), von Hand als Datei, QR-Code oder SMS.
- Ein Ortsknoten sammelt die Nachrichten eines Ortes und reicht sie verschlüsselt an den nächsten Ort weiter. Knoten können die Inhalte nicht lesen.
- Nur kurze Textnachrichten mit Vorrangstufen (Notruf, Lebenszeichen, Text). Nach dem Ausfall werden sie in die Matrix-Räume übernommen.
- Der Notfall-Betrieb wird in ruhigen Zeiten eingerichtet (Schlüssel, Knotenliste), nicht erst im Ernstfall.
- Lebenszeichen und Hilferuf gehen an ausgewählte Chats, auf Wunsch mit Standort. Sie ersetzen nicht den Notruf 112.
- Anfangs aus. Aufbau, Prüfstand, Grenzen und Rechtslage: `docs/notfall-uebertragung.md`.

### Phase 7: Bereiche (Plugins)
- Simul lässt sich um eigene Bereiche erweitern, zum Beispiel einen Marktplatz. Jeder Bereich hat eigene Seiten, ein eigenes Postfach und eine eigene Farbe. Er ist erst sichtbar, wenn jemand ihn einschaltet.
- Private Chats und Bereiche mischen sich nie: weder in Listen und Suche noch beim Weiterleiten oder in der Schnittstelle für Plugins.
- Jeder Bereich kann ein eigenes Matrix-Konto haben. Dann erfährt dort niemand die private Adresse, und Simul weicht nie auf das private Konto aus.
- Eine Leiste wechselt zwischen Start, Chats und Bereichen. Wer keinen Bereich nutzt, sieht sie nicht.
- Eine Startseite zeigt Suche, Lieblingsmenschen, Termine und Bereiche auf einen Blick. Sie hat ein Ende und schlägt nichts vor.
- Unter Android kann die Startseite den Startbildschirm des Telefons ersetzen, mit allen installierten Apps. Aufbau: `docs/startbildschirm.md`.
- Eigene Bereiche lassen sich ohne Programmieren als JSON-Datei bauen und weitergeben (`docs/bereich-aus-datei.md`). Die Datei enthält nur Angaben, nie Programmcode.
- Kein zentraler Dienst: Tafeln und Gespräche sind Matrix-Räume, Suche und Filter laufen auf dem Gerät.
- Bereiche können eigene Dienste des Nutzers einbinden, zum Beispiel Vikunja oder Immich. Zugangsdaten bleiben auf dem Gerät und für Bereiche unsichtbar, jede Freigabe gilt für einen Bereich, Ändern wird getrennt erlaubt (`docs/externe-dienste.md`).
- Schnittstelle und Anleitung: `docs/plugins.md`.
- Mitgelieferte Bereiche für Gruppen (Familie, Verein, Treffen, Mitspieler, Mitfahren): `docs/gemeinschaft.md`. Familie ohne Ortung.
- Mitgelieferte Bereiche für Hilfe und Austausch (Frag jemanden, Nachbarschaft, Wohnen, Sprachtandem, Generationen, Selbsthilfe): `docs/menschen.md`. Selbsthilfe mit Fremden nur mit einem Träger.

### Phase 8: Miteinander im Chat
- Kleine Programme laufen direkt im Chat, zum Beispiel Einkaufsliste, Spiele und Quiz. Ein Programm sieht nur seine eigene Karte, nie den Chat oder Kontakte.
- Gemeinsam schauen und hören: Eigene Dateien laufen bei allen an derselben Stelle, dazu der Ton der Runde.
- Briefe und Zeitkapseln kommen erst zu einem gewählten Zeitpunkt an.
- Offene Tür: Ausgewählte Menschen sehen für begrenzte Zeit, dass jemand gern reden würde. Ein Tipp ruft an.
- Keine Serien, Abzeichen, Ranglisten über Karten hinweg oder Aufforderungen zurückzukommen.
- Aufbau und Anleitung: `docs/miteinander.md`.

### Nicht-Ziele
- Anrufe aus WhatsApp, Signal, Telegram oder Discord (technisch nicht überbrückbar).
- Homeserver oder Bridges im Client selbst.
- Stories/Status.
- Werbung, Tracking, Telemetrie, Datenverkauf.

## 6. Architektur

- **Oberfläche:** Flutter, eine Codebasis für alle fünf Plattformen.
- **Kern:** Rust mit matrix-rust-sdk. Sync, Krypto, lokale Datenbank und Suche liegen im Kern, nicht in Dart.
- **Brücke:** flutter_rust_bridge. Die Oberfläche kennt nur die eigene, schmale Kern-API, nicht das SDK direkt.
- **Plattformgleichheit:** Kein plattformspezifischer Code in der Fachlogik. Was je Plattform verschieden ist (Push, Schlüsselbund, Anruf-Integration, Hintergrundbetrieb), liegt hinter Schnittstellen mit je einer Umsetzung pro Plattform. Alle fünf Plattformen bauen ab dem ersten Commit in der CI.
- **Bridge-Vorbereitung:** Datenmodell mit Feld „Herkunft“ je Raum und Kontakt; Kontakt-Zusammenführung als eigene Schicht; keine Annahme, dass jeder Raum reines Matrix ist.
- **Sliding Sync** (MSC4186) als Standard für die Chatliste.

### 6.1 Oberfläche aus Bausteinen
Die Oberfläche soll sich vollständig anpassen lassen, ohne die Fachlogik zu berühren. Dafür gelten drei Ebenen:

1. **Werte (Skin):** Farben, Rundungen, Schrift, Abstände. Reine Daten (JSON), ohne Programmcode.
2. **Aufbau (Layout):** Welche Variante eines Bausteins wo erscheint, zum Beispiel Chatliste links oder rechts, Sprechblasen oder flache Zeilen, Eingabefeld als Pille oder Leiste. Ebenfalls reine Daten im Skin.
3. **Bausteine (Code):** Jeder sichtbare Teil (Rahmen, Chatlisten-Eintrag, Nachricht, Eingabefeld, Anrufleiste) ist ein Baustein mit fester Schnittstelle und wird über ein Verzeichnis nachgeschlagen. Eine neue Variante ist eine neue Datei plus ein Eintrag im Verzeichnis.

Regeln: Bausteine erhalten nur Daten und Rückrufe, sie greifen nie selbst auf den Kern zu. Seiten setzen Bausteine zusammen und enthalten kein eigenes Aussehen. Tests prüfen jede Variante gegen dieselbe Schnittstelle.

### 6.2 Übertragungswege
Matrix ist der erste, aber nicht der einzige Weg. Der Kern trennt deshalb „was gesendet wird“ von „worüber“:

- Eine Transport-Schnittstelle im Kern; Matrix ist die erste Umsetzung. Weitere Wege (Phase 6) melden sich dort an, ohne dass Chatliste oder Verlauf sich ändern.
- Jede Nachricht trägt intern den Weg, über den sie kam. Die Oberfläche kann ihn anzeigen.
- Für schmale Wege gibt es ein eigenes, kleines Nachrichtenformat, getrennt vom Matrix-Format.

### 6.3 Dienste zwischen Geräten und Bezahlen
- Geräte-Funktionen (Phase 4) laufen als verschlüsselte Nachrichten zwischen den eigenen, verifizierten Geräten. Jede Funktion ist ein eigenes Modul mit eigenem Schalter und eigenen Plattform-Umsetzungen.
- Bezahlen (Phase 5): Eine Zahlungsnachricht ist eine normale Textnachricht mit dem Zusatzfeld `app.simul.payment`. Zugangsdaten zu Zahlungsdiensten braucht Simul nicht. Die eigenen Empfangsdaten liegen im verschlüsselten Speicher des Kontos. Würde Simul Zahlungen später selbst auslösen, käme das hinter eine Anbieter-Schnittstelle wie die KI in Abschnitt 7.

## 7. KI (vorbereitet, nicht in Phase 1)

- Standardmäßig aus. Ohne ausdrückliches Einschalten verlässt kein Nachrichteninhalt das Gerät in Richtung einer KI.
- Eine Anbieter-Schnittstelle im Kern, mit drei möglichen Umsetzungen: lokal auf dem Gerät, eigener Server (z. B. im Heimnetz), externer Dienst mit eigenem Zugangsschlüssel des Nutzers.
- Externe KI hebt für die gesendeten Inhalte die Ende-zu-Ende-Verschlüsselung auf. Deshalb: Einschalten je Konto und zusätzlich je Chat, deutlicher Hinweis, sichtbares Symbol im Chat, Zugangsschlüssel nur im Betriebssystem-Schlüsselbund.

## 8. Nicht-funktionale Anforderungen

| Bereich | Anforderung |
|---|---|
| Leistung | Kaltstart bis zur Chatliste: Ziel unter 1 s, harte Grenze 2 s mit Cache. Chat öffnen ohne sichtbare Verzögerung. Flüssiges Scrollen (60/120 fps) bei 100.000 Nachrichten. Messwerte in der CI auf festgelegter Referenz-Hardware; eine Verschlechterung um mehr als 10 % gegenüber main blockiert den Merge. |
| Zuverlässigkeit | Keine verlorenen Nachrichten, Sende-Warteschlange offline, sauberes Wiederverbinden, Absturzrate nahe null. Anrufe nach 4.1. |
| Bedienung | Jede Kernaktion in höchstens zwei Schritten. |
| Sicherheit | Lokale Daten verschlüsselt, Schlüssel im Betriebssystem-Schlüsselbund. Keine Geheimnisse in Logs. Externe Sicherheitsprüfung vor der öffentlichen Veröffentlichung. |
| Datenschutz | Keine Telemetrie. Verbindungen nur zu Homeserver und Push-Diensten. Push ohne Nachrichtentext. Absturzberichte nur freiwillig. |
| Barrierefreiheit | Screenreader, skalierbare Schrift, Tastaturbedienung, Kontrastmodus. |
| Qualität | Automatische Tests ausschließlich gegen einen lokalen Wegwerf-Testserver mit Testdaten, nie gegen echte Konten. Builds für alle Plattformen in GitHub Actions. Kein Merge auf main ohne grüne Tests. |
| Offenheit | AGPL-3.0, offene Roadmap, Beiträge von außen mit CLA. |
| Finanzierung | Falls eigene Server: selbsttragend über Spenden oder freiwilliges Abo, nie über Werbung oder Daten. |

## 9. Arbeitsweise

- Entwicklung und Tests in der Cloud-Umgebung mit eigenem Wegwerf-Testserver; CI über GitHub Actions.
- Der eigene Entwicklungsrechner ist von dort nicht erreichbar. Zu jedem Stand gibt es Befehle zum Kopieren für `git pull`, Build und Start.
- Es gelten die Regeln aus `CLAUDE.md`: nichts direkt auf main, keine neuen Abhängigkeiten ohne Rückfrage, nur Testdaten, keine Geheimnisse, Beweis mit Befehl und Ausgabe.
- Git: `main` ändert nur der Maintainer. `dev` ist der Integrations-Branch. Arbeit läuft auf `feat/*` oder `fix/*` und geht als PR gegen `dev`.
- Erst Test, dann Code. Fertig heißt: Tests grün.
- Befehle stehen copy-paste-fertig in einem Block, längere Skripte mit sha256-Prüfsumme.
- Zugangsdaten tippt nur der Maintainer selbst ein. Sie stehen weder im Code noch in Logs, Chats oder Dokumenten.
- Windows-Builds laufen in GitHub Actions oder auf einem Windows-Rechner.

## 10. Offene Punkte

1. Endgültiger Name, Logo, App-ID. Die App-ID lässt sich nach einer Veröffentlichung nicht mehr ändern.
2. Kaltstart-Grenze (Entscheidung 12) bestätigen.
3. Fernzugriff und Push für den eigenen Homeserver: Domain, Reverse Proxy, Push für Android (Google oder UnifiedPush) und iOS (Apple-Entwicklerkonto).
4. Text der CLA.
5. Notfall-Betrieb: Zulässigkeit verschlüsselter Datenübertragung im CB-Funk bei der Bundesnetzagentur klären; Reticulum als Unterbau oder eigenes Format; Feldversuch für Datenrate und Reichweite.
6. Bezahlen: Die gewählten Wege zeigen nur Daten an und lösen nichts aus. Ob das erlaubnisfrei ist, ist nicht amtlich geklärt. Zahlungen selbst auszulösen wäre zulassungspflichtig.
7. Geräte-Funktionen: Umfang je Plattform (iOS erlaubt im Hintergrund wenig).
