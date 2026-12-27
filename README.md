# Simul (vorläufiger Name)

Matrix-Client für Linux, Android, Windows, macOS und iOS.
Ziel und Funktionsumfang stehen in [SPEC.md](SPEC.md).

## Aufbau

| Pfad | Inhalt |
|---|---|
| `lib/` | Flutter-Oberfläche (Dart) |
| `lib/src/rust/` | von flutter_rust_bridge erzeugt, nicht von Hand ändern |
| `rust/src/core/` | Fachlogik des Kerns auf Basis des matrix-rust-sdk |
| `lib/src/core/` | Schnittstelle der Oberfläche zum Kern und Schlüsselbund |
| `lib/src/chat/` | Chatliste und Chat-Ansicht |
| `lib/src/skin/` | Skins: Aussehen als Werte, getrennt von der Logik, siehe [docs/skins.md](docs/skins.md) |
| `lib/src/ui/` | Austauschbare Bausteine der Oberfläche (Rahmen, Chatliste, Nachricht, Eingabefeld), siehe [docs/bausteine.md](docs/bausteine.md) |
| `lib/src/meeting/`, `lib/src/status/` | Besprechungen mit Erinnerung, Status |
| `lib/src/helpers/` | Helferlisten |
| `lib/src/forum/` | Foren mit Beiträgen, Stimmen und Kommentaren, siehe [docs/foren.md](docs/foren.md) |
| `lib/src/people/` | Gruppen, Mitglieder, Profil, Blockieren |
| `lib/src/gif/` | Suche nach GIFs und Stickern, eigene Sticker, siehe [docs/gifs.md](docs/gifs.md) |
| `lib/src/video/`, `lib/src/files/` | Videos abspielen, Dateien hineinziehen und einfügen, siehe [docs/videos.md](docs/videos.md) |
| `lib/src/together/`, `lib/src/letter/`, `lib/src/watch/`, `lib/src/door/` | Kleine Programme, Briefe, gemeinsam Schauen, offene Tür, siehe [docs/miteinander.md](docs/miteinander.md) |
| `lib/src/location/` | Standorte senden und zeigen, siehe [docs/standort.md](docs/standort.md) |
| `lib/src/vanish/` | Verschwindende Nachrichten, siehe [docs/verschwindende-nachrichten.md](docs/verschwindende-nachrichten.md) |
| `lib/src/auth/`, `lib/src/connection/` | Anmelden, Abmelden, Sicherheitsschlüssel einrichten; Zustand der Verbindung zum Server |
| `lib/src/background/` | Weiterlaufen ohne Fenster und Start mit dem Rechner, siehe [docs/im-hintergrund.md](docs/im-hintergrund.md) |
| `lib/src/dock/` | Am Bildschirmrand anheften (Windows, Linux), siehe [docs/andocken.md](docs/andocken.md) |
| `lib/src/lock/` | App-Sperre mit der Entsperrung des Geräts, siehe [docs/app-sperre.md](docs/app-sperre.md) |
| `lib/src/sound/`, `lib/src/shortcuts/` | Ton-Mischer, Ton beim Teilen auswählen, Tasten, siehe [docs/ton.md](docs/ton.md) |
| `lib/src/settings/` | Einstellungen, nach Themen auf Seiten verteilt |
| `lib/src/notify/` | Benachrichtigungen des Betriebssystems |
| `rust/src/api/` | schmale Schnittstelle des Kerns nach Dart |
| `rust/tests/` | Integrationstests des Kerns gegen den Testserver |
| `test/` | Widget-Tests ohne Kern (mit Attrappe) |
| `integration_test/` | Ende-zu-Ende-Tests: Oberfläche, Kern, Testserver |
| `scripts/testserver.sh` | Wegwerf-Testserver (Conduit in Docker) |
| `scripts/testversion.sh` | stellt die Dateien einer Testversion zusammen, siehe [docs/testversion-erstellen.md](docs/testversion-erstellen.md) |
| `scripts/ipa.sh` | packt den iOS-Build als unsignierte IPA, siehe [docs/iphone-testversion.md](docs/iphone-testversion.md) |

## Tests

Die Tests laufen nur gegen einen lokalen Testserver auf `127.0.0.1`, nie gegen echte Konten.

```bash
scripts/testserver.sh start          # entfällt, wenn schon ein Testserver auf Port 6167 läuft
scripts/calltest.sh start            # Anrufe: Synapse (6168), LiveKit (7880), Test-Zugangsdienst (6169)
(cd rust && cargo test)
flutter test
flutter test integration_test -d linux
scripts/testserver.sh stop
scripts/calltest.sh stop
```

Der Ende-zu-Ende-Test für Anrufe verbindet sich wirklich mit dem
LiveKit-Testserver und braucht dafür einen Tondienst (PulseAudio oder
PipeWire). Ohne Bildschirm und Soundkarte genügt
`pulseaudio --daemonize=yes --exit-idle-time=-1 --load="module-null-sink sink_name=test" --load="module-remap-source master=test.monitor source_name=mic"`.
Der Test für Sprachnachrichten nimmt darüber wirklich auf und spielt ab. Er
braucht zusätzlich `ffmpeg` und `paplay` (Paket `pulseaudio-utils`), der
Test für Ton und Bild (`integration_test/call_media_test.dart`) auch `python3`,
`xterm` und `x11-utils`.
Der Test-Zugangsdienst (`scripts/calltest_token.py`) ersetzt nur in Tests den
lk-jwt-service eines echten Servers.

Verlangt der Testserver ein Registrierungstoken, lesen die Tests es aus der
Umgebungsvariable `MESSENGER_TEST_REGISTRATION_TOKEN`. Eine andere Adresse
setzt `MESSENGER_TEST_HOMESERVER`.

## Stand

Anmelden (Sitzung bleibt gespeichert), Chatliste mit Suche nach Namen, Verlauf
lesen, Text senden, antworten, reagieren, Bilder und Dateien senden, ansehen
und speichern, Benachrichtigungen bei neuen Nachrichten (solange die App
läuft), Direktchat per Matrix-ID starten, Einladungen annehmen, ältere
Nachrichten mit dem Sicherheitsschlüssel lesbar machen. Die Chatliste zeigt
die letzte Nachricht jedes Chats. Abgeglichen wird über Sliding Sync, wenn der
Server es kann, sonst auf dem ursprünglichen Weg. Aussehen über Skins
wählbar, eigene Skins als JSON-Datei. Alles Ende-zu-Ende-verschlüsselt über das
matrix-rust-sdk.

Den Sicherheitsschlüssel richtet Simul auf Wunsch ein. Es zeigt ihn einmal und
speichert ihn nicht. Fällt die Verbindung aus, steht das über der Chatliste und
im Chat; wartende Nachrichten gehen danach von selbst hinaus. Was endgültig
scheitert, lässt sich noch einmal senden oder verwerfen. Hat der Server die
Anmeldung des Geräts beendet, sagt Simul das und bietet die Neuanmeldung an.
Webadressen in Nachrichten lassen sich antippen. Adressen, die über ihr Ziel
täuschen können (Zugangsdaten vor dem Servernamen, unsichtbare Zeichen,
Buchstaben fremder Schriften im Servernamen), bleiben einfacher Text.

Gruppen anlegen, umbenennen, mit Bild versehen und verlassen. Mitglieder
einladen, entfernen, sperren und zu Moderatoren oder Admins machen. Eigener
Name und eigenes Profilbild; Bilder werden vor dem Senden quadratisch
zugeschnitten, Aufnahmeort und andere Angaben bleiben zurück. Namen und Bilder
sind bei Matrix nicht verschlüsselt. Leute blockieren: Simul blendet ihre
Nachrichten, Anrufe und Einladungen auch dann aus, wenn der Server sie liefert.

Ton-Mischer für die Stimmen im Anruf und für andere Programme (Linux, Windows),
auch über Tasten, die während eines Spiels wirken. Beim Teilen des Bildschirms
lässt sich unter Linux auswählen, welche Programme die anderen mithören.

GIFs und Sticker suchen (KLIPY, anfangs aus, eigener Schlüssel nötig) und eigene
Sticker anlegen. Am Handy Fotos und Videos aus der Galerie wählen und Fotos
aufnehmen.

Videos im Chat und in Foren abspielen. Am Rechner Dateien in den Chat ziehen
oder mit `Strg+V` einfügen, auch Bilder. Was Simul davon auf die Platte legt,
steht in [docs/videos.md](docs/videos.md).

Unter „Miteinander“ im Chat gemeinsam eine Einkaufsliste führen, Vier gewinnt,
Stadt, Land, Fluss oder ein Quiz spielen, Filme und Musik im gleichen Takt
abspielen und Briefe schreiben, die erst später ankommen. Mit „Tür öffnen“ sehen
ausgewählte Menschen, dass man gern reden würde. Aufbau, Grenzen und Anleitung
für eigene Programme: [docs/miteinander.md](docs/miteinander.md).

Sprachnachrichten aufnehmen, senden, abspielen (auch schneller), an eine
Stelle springen. Aufnahmen liegen nur während des Aufnehmens und Abspielens
unverschlüsselt in einem Ordner, den nur der eigene Benutzer lesen kann.
Aufgenommen wird Opus in Ogg, wie Matrix es vorsieht, unter Windows, macOS und
iOS AAC. Geprüft unter Linux. Noch offen: macOS und iOS spielen Ogg
möglicherweise nicht ab, die Nachricht lässt sich dann speichern.

Emojis sehen unter Linux, Windows und Android gleich aus (mitgelieferte Schrift
Noto Color Emoji, siehe `NOTICE`), auf Apple-Geräten gilt die Schrift des
Systems. Auswahl mit deutscher Suche, Hauttönen und zuletzt benutzten, zum
Schreiben und zum Reagieren.

Personen mit `@` erwähnen, in Gruppen auch alle. Text formatieren über Knöpfe
oder Zeichen wie `**fett**`, `*kursiv*`, `` `Code` ``, `> Zitat` und `- Punkt`.
Formatierte Nachrichten anderer Clients erscheinen ebenso; angezeigt wird nur
Bekanntes, nachgeladen wird nichts, und Links nennen ihr wahres Ziel.
Lesebestätigungen und „schreibt gerade“, beides abschaltbar. Nachrichten für
alle anheften. Der Hinweis an einer Reaktion nennt, von wem sie ist. So will es
Matrix: Der Server sieht, wer wann gelesen, geschrieben, reagiert und was
angeheftet hat, aber nicht den Inhalt der Nachrichten.

Umfragen mit bis zu zwanzig Antworten, auf Wunsch mehrere Antworten je Person
und Ergebnis erst am Ende. „Erst am Ende“ ist eine Abmachung der Clients: Die
Stimmen liegen schon vorher auf den Geräten aller im Chat. Frage und Antworten
sind in verschlüsselten Chats verschlüsselt. Texte und Dateien in andere Chats
weiterleiten; geht es dabei in einen unverschlüsselten Chat, steht das dabei.

Besprechungen planen (Plus neben dem Eingabefeld): Titel, Zeit, Dauer, auf
Wunsch täglich oder wöchentlich, zu- und absagen, beitreten ab zehn Minuten
vorher. „Termine“ im Hauptmenü sammelt, was kommt. Simul erinnert zehn Minuten
vorher, solange die App läuft. Andere Clients zeigen die Besprechung als Text
mit Uhrzeit und Zeitzone. In verschlüsselten Chats ist sie verschlüsselt, die
Antworten sind Reaktionen und damit für den Server sichtbar.

Helferlisten, etwa für ein Fest: bis zu zwanzig Aufgaben oder Schichten mit der
gesuchten Zahl an Leuten, eintragen mit einem Tipp. Volle Aufgaben sind gesperrt.
Tragen sich zwei gleichzeitig ein, bleiben beide stehen. In anderen Clients
steht die Liste als Text, dort trägt man sich mit einer Reaktion ein. Der Server
sieht, wer mit welchem Zeichen reagiert, in verschlüsselten Chats aber nicht,
wofür es steht.

Foren in Communities: Beiträge mit Titel, Text, Link oder Bild und Umfragen,
hoch und runter stimmen, sortieren nach „Angesagt“, „Neu“, „Beste“ und
„Umstritten“, verschachtelte Kommentare zum Zuklappen. Moderation mit Themen,
Regeln, Anpinnen, Sperren und Melden. Eine Startseite über alle eigenen Foren,
Gemerktes, Punkte und öffentliche Foren. Wer wie stimmt, sehen der
Server und alle im Forum. Aufbau und Grenzen: [docs/foren.md](docs/foren.md).

Status mit Emoji und Text, auf Wunsch mit Ablauf. Er steht im Profil: Jeder,
der die Matrix-ID kennt, und die beteiligten Server können ihn lesen. Der
Server muss eigene Profilfelder können. Simul fragt den Status anderer alle
fünf Minuten ab. Ob jemand gerade online ist, zeigt Simul nicht.

Unterhaltungen zu einer Nachricht (Threads) mit eigenem Verlauf. Damit nichts
untergeht, stehen die Antworten im Chat zusätzlich als kleine Zeile. Übersicht
der Dateien und Bilder eines Chats, soweit dieses Gerät sie schon geladen hat.

Texte später senden: Sie warten verschlüsselt auf dem Gerät. Läuft Simul zur
gewählten Zeit nicht, gehen sie beim nächsten Start hinaus.

Je Chat (Rechtsklick, langer Druck oder Menü im Chat): Favorit, als ungelesen
markieren, nur Erwähnungen melden, stummschalten. Das gilt auf allen eigenen
Geräten und der Server sieht es. Angefangene Texte bleiben je Chat stehen, nur
auf diesem Gerät.

Eigene Nachrichten bearbeiten und löschen. Suche in Nachrichten aller Chats,
nur auf dem Gerät: Gefunden wird, was dieses Gerät schon geladen und
entschlüsselt hat. Treffer und Zitate springen zur Nachricht.

Zwischenablage an die eigenen Geräte senden: in den Einstellungen einschalten,
dann „Zwischenablage senden“ im Menü. Nur Text bis 32 KB, Ende-zu-Ende-
verschlüsselt, nur zwischen Geräten desselben Kontos, die mit dem
Sicherheitsschlüssel bestätigt sind. Simul muss auf beiden Geräten laufen. Ein
Gerät, das länger als zehn Minuten aus war, übernimmt nichts Altes. Ein zweiter
Schalter sendet alles Kopierte von selbst, auch Passwörter. Was dabei auf dem
Gerät bleibt und was am Handy geht: [docs/zwischenablage.md](docs/zwischenablage.md).

Bezahlen unter Freunden: in den Einstellungen einschalten, dann über das
Geldsymbol im Chat Geld anfordern oder die Gruppenkasse öffnen. Wer zahlt,
scannt den QR-Code mit der Banking-App oder öffnet den PayPal- oder Wero-Link
des Empfängers. Simul bewegt selbst kein Geld und prüft keinen Zahlungseingang:
Den bestätigt der Empfänger. Nur in verschlüsselten Chats, nur Euro. In anderen
Clients erscheint eine Anfrage als Text. Der QR-Code folgt der Norm EPC069-12
und ist mit einem unabhängigen Leseprogramm geprüft, noch nicht mit einer echten
Banking-App. Auf dem Handy landet der Link in der Zwischenablage.

Communities (Matrix-Spaces): eigene Seitenleiste, sobald man in einer ist oder
eingeladen wird, Kanäle nach Kategorien, beitreten, anlegen, einladen,
verlassen. Noch nicht: Kanäle umsortieren oder entfernen, Rollen vergeben,
öffentliche Communities suchen.

Sprach- und Videoanrufe nach MatrixRTC über LiveKit: im Chat anrufen, annehmen, ablehnen,
stumm schalten, auflegen. Der Ton ist Ende-zu-Ende-verschlüsselt, jedes Gerät
hat seinen eigenen Medienschlüssel und schickt ihn nur an Geräte im Anruf.
Voraussetzung ist ein Homeserver, der Anrufe anbietet (LiveKit mit
Zugangsdienst). Verlässt jemand den Anruf, wechseln alle übrigen Geräte ihren
Schlüssel. Beim Angerufenen klingelt es (abschaltbar), der Anrufer hört das
Freizeichen; Mikrofon und Lautsprecher lassen sich auch während des Anrufs
wechseln. In neuen Kanälen dürfen alle Mitglieder anrufen; in älteren Räumen
kann das der Leitung vorbehalten sein. Geprüft gegen die eigene Testumgebung;
das Zusammenspiel mit Element X und matrix.org ist noch nicht geprüft.

Im Anruf die Hand heben, mit einem Emoji reagieren und in der Teilnehmerliste
sehen, wer spricht, stumm ist und sich in welcher Reihenfolge gemeldet hat. Hand
und Reaktionen haben dieselbe Form wie bei Element Call (nach dessen Quelltext,
noch nicht gegen Element geprüft). Die gehobene Hand sieht auch der Server, die
Reaktionen sind verschlüsselt.

Im Anruf lässt sich die Kamera einschalten und auf dem Rechner ein Bildschirm
oder ein einzelnes Fenster teilen, wahlweise für scharfen Text, Video (30
Bilder/s) oder Spiele (60 Bilder/s), unter Linux und Windows auch mit dem Ton
des Computers. Alles Ende-zu-Ende-verschlüsselt. Unter Linux gehen beim Ton
auch die Stimmen aus dem Anruf mit, wenn Simul denselben Lautsprecher benutzt.
Vor dem Teilen erinnert der Dialog daran, Vertrauliches zu schließen. In
Bereichen, wo man mit Fremden spricht, warnt er außerdem vor Fernwartung und
falschem Kundendienst.
Ein Tipp auf ein Bild macht es groß, einen geteilten Bildschirm kann man
vergrößern. Geprüft unter Linux mit X11, noch nicht mit Wayland, Windows und
macOS. Noch offen: Bildschirm teilen am Handy, Anrufe bei geschlossener App.

Noch nicht: Push bei geschlossener App.

## Build und Start (Linux)

Zum Bauen zusätzlich nötig: `libsecret-1-dev`, `libjsoncpp-dev`,
`libgstreamer1.0-dev`, `libgstreamer-plugins-base1.0-dev` und `libpulse-dev`
(ohne das letzte geht beim Teilen kein Ton mit).
Zur Laufzeit legt die App die Sitzung im Schlüsselbund ab (Secret Service,
zum Beispiel GNOME Keyring oder KWallet). Fehlt er, weicht sie auf eine Datei
aus, die nur der eigene Benutzer lesen darf, und zeigt einen Hinweis.
Anrufe brauchen ein Tongerät oder einen Tondienst (PulseAudio, PipeWire).
Sprachnachrichten brauchen `ffmpeg`, `pulseaudio-utils`,
`gstreamer1.0-plugins-base` und `gstreamer1.0-plugins-good`, für Aufnahmen von
Windows- und Apple-Geräten außerdem `gstreamer1.0-libav`.

```bash
flutter build linux --release
./build/linux/x64/release/bundle/messenger
```

## Schnittstelle zwischen Rust und Dart neu erzeugen

Nach Änderungen in `rust/src/api/`:

```bash
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
flutter_rust_bridge_codegen generate
```

## Lizenz

AGPL-3.0, siehe [LICENSE](LICENSE).
