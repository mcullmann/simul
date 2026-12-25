# Notfall-Betrieb: Übertragung ohne Internet

Stand 25.12.2026. Beschreibung der Umsetzung zu SPEC Phase 6 und Abschnitt 6.2,
mit der zugrunde liegenden Analyse. Keine Rechtsberatung. Datenrate, Reichweite
und Durchsatz für CB-Funk sind Erfahrungswerte aus dem Packet-Radio-Betrieb und
nicht selbst gemessen.

## Zusammenfassung

Fällt der Homeserver oder das Internet aus, überträgt Simul kurze Textnachrichten
privater Chats über mehrere voneinander unabhängige Wege: lokales Netz (WLAN,
Hotspot), Bluetooth Low Energy, LoRa-Funk, Funkmodem, Datei auf einem Datenträger,
QR-Code sowie Text, etwa per SMS. Alle Wege tragen dieselben, Ende-zu-Ende
verschlüsselten Pakete. Fremde Geräte dürfen sie zwischenspeichern und
weiterreichen, ohne sie lesen zu können. Nach dem Ausfall ersetzt die gewöhnliche
Matrix-Nachricht das Paket, ohne dass sie doppelt erscheint.

Der Notfall-Betrieb ist anfangs ausgeschaltet. Er setzt voraus, dass beide Seiten
ihn vor dem Ausfall eingeschaltet haben, weil die Schlüssel über Matrix
ausgetauscht werden. **Er ersetzt nicht den Notruf 112.**

## Vergleich vorhandener Anwendungen

| Anwendung | Wege | Bewährtes | Grenze | Folgerung für Simul |
| --- | --- | --- | --- | --- |
| Briar [1, 2, 3] | WLAN, Bluetooth, Tor, Datenträger | Geräte gleichen ihren Bestand direkt ab; „Mailbox“ hält Nachrichten auf einem Zweitgerät vor | nur Android; eigenes Netz ohne Bezug zu Matrix | Abgleich von Beständen, Export in Datei, Ortsknoten als Zwischenspeicher |
| Bitchat [4, 5] | Bluetooth-Netz über höchstens sieben Stationen, sonst Nostr | arbeitet ohne Einrichtung | veröffentlichte Kritik an Sicherheitslücken und fehlender Prüfung | Begrenzung der Stationen; Schlüssel aus bestehenden Chats statt spontaner Bekanntschaft |
| Bridgefy [6] | Bluetooth-Netz | große Verbreitung bei Protesten | trotz libsignal angreifbar: Identitätstäuschung, Verfolgbarkeit | keine dauerhaften Kennungen in Paketen; Bindung des Absenders an den Schlüssel |
| Meshtastic [7] | LoRa-Netz | mehrere Kilometer ohne Infrastruktur, preiswerte Geräte | sehr geringe Datenrate, Sendezeit begrenzt | Anbindung als Weg, nicht als eigenes Protokoll |

Keine der Anwendungen deckt alle Wege ab. Gemeinsam ist ihnen das Prinzip
*store and forward*: Geräte speichern Pakete und geben sie bei der nächsten
Begegnung weiter. Dieses Prinzip übernimmt Simul.

## Übertragungswege

| Weg | Voraussetzung | Reichweite | Findet Gegenstellen selbst | Stand der Prüfung |
| --- | --- | --- | --- | --- |
| WLAN, Hotspot | dasselbe Netz, kein Internet nötig | Netz | ja, durch Rundruf | mit zwei Konten bei gekappter Serververbindung geprüft |
| Bluetooth LE | Android, iOS, macOS, Windows; Linux nur suchend | einige zehn Meter, stark umgebungsabhängig | ja | Ablauf nur mit nachgebildetem Funk geprüft, **nicht mit echten Geräten** |
| LoRa | Meshtastic-Gerät im WLAN | wenige Kilometer, über Zwischenstationen mehr | entfällt | gegen zwei Instanzen des amtlichen Simulators `meshtasticd` geprüft, nicht über Funk |
| Funkmodem | KISS über TCP, etwa Dire Wolf | je nach Funkgerät | entfällt | gegen zwei Instanzen von Dire Wolf über simulierte Tonverbindung geprüft, nicht über Funk |
| Feste Adresse | IP-Adresse eines Geräts oder Ortsknotens | Netz oder Richtfunk | nein | automatisierter Test |
| Datei | Datenträger | beliebig | nein | mit zwei Konten geprüft |
| QR-Code | Bildschirm und Kamera | Sichtweite | nein | Erkennung an künstlich verzerrtem Bild geprüft |
| Text, SMS | SMS-Versand oder jeder andere Textweg | Mobilfunk | nein | Umwandlung geprüft, SMS-Versand ungeprüft |

Gemessene Laufzeiten in den Simulationen: 90 Byte Inhalt benötigten über LoRa
0,1 s und über das Funkmodem 2,3 s, 500 Byte 111 s beziehungsweise 72 s. Die
langen Zeiten entstehen durch absichtliche Sendepausen zwischen den Teilstücken
(30 s und 20 s), welche die Belegung des Kanals begrenzen.

## Aufbau

### Paket

Ein Paket umfasst höchstens 1.024 Byte: 14 Byte Kopf und verschlüsselter Inhalt.
Der Kopf enthält Vorrangstufe, verbleibende Stationen (höchstens 12), Zeitpunkt
und acht zufällig wirkende Byte, an denen Empfänger mit passendem Schlüssel
erkennen, dass das Paket für sie bestimmt ist. Absender, Empfänger und Raum stehen
nicht im Klartext. Pakete verfallen nach drei Tagen.

### Verschlüsselung

Verwendet wird Megolm aus der Bibliothek `vodozemac`, die auch der gewöhnlichen
Matrix-Verschlüsselung zugrunde liegt. Je Chat und Gerät besteht eine eigene
Sitzung. Ihr Schlüssel gelangt vorab als Olm-verschlüsselte Gerätenachricht an die
Mitglieder; erst nach deren Bestätigung gilt ein Mitglied als „bereit“. Verlässt
jemand den Chat oder sind 30 Tage vergangen, entsteht eine neue Sitzung. Der
Empfänger ordnet den Absender über die Sitzung zu, nicht über eine Angabe im
Paket.

### Ablage und Abgleich

Jedes Gerät hält eigene und, sofern erlaubt, fremde Pakete vor (höchstens 1.000
fremde, davon höchstens 600 je Vorrangstufe). Bei einer Begegnung teilen beide
Seiten die Kennungen ihres Bestands mit und übertragen nur Fehlendes, Dringendes
zuerst. Über Funk entfällt dieser Abgleich; dort werden eigene Pakete nach 3
Minuten, 20 Minuten und 2 Stunden wiederholt, bis eine Bestätigung vorliegt.

### Ablauf

1. Der Kern prüft alle 20 Sekunden, ob der Server antwortet. Nach zwei
   Fehlversuchen nimmt er die Wege in Betrieb, nach drei erfolgreichen Prüfungen
   stellt er sie wieder ein.
2. Jede Textnachricht entsteht doppelt: als Paket und als wartende
   Matrix-Nachricht. Beide tragen dieselbe Kennung.
3. Der Empfänger zeigt das Paket im gewohnten Chat mit Angabe des Weges und
   bestätigt in Chats bis sechs Personen den Empfang.
4. Ist der Server wieder erreichbar, ersetzt die Matrix-Nachricht das Paket.

### Vorrang

Hilferuf vor Lebenszeichen vor Text. Hilferuf und Lebenszeichen gehen auch bei
erreichbarem Server hinaus, dann als gewöhnliche Matrix-Nachricht mit
Kennzeichnung. Der Standort wird nur auf Wunsch und einmalig beigefügt.

### Quelltext

- `rust/src/core/emergency/`: `packet.rs`, `depot.rs`, `net.rs` (Abgleich),
  `lan.rs`, `radio.rs` (LoRa, KISS/AX.25), `chat.rs` (Schlüssel, Chats, Ablauf).
- `lib/src/emergency/`: Seite, Hilferuf, Hinweise im Chat, `bluetooth.dart`.

## Bedienung

Menü über den Chats, „Notfall“. Die Seite nennt, welche Kontakte bereit sind,
zeigt den Zustand jedes Weges und enthält die Übergabe von Hand. „Immer mitlaufen“
benutzt die Wege auch bei erreichbarem Server und eignet sich zum Erproben.

### Ortsknoten

Ein Ortsknoten ist ein dauerhaft laufender Rechner, der Pakete aufhebt und
zwischen Netzen und Orten weiterreicht. Er benötigt kein Konto und besitzt keine
Schlüssel. Auf dem Rechner, der als Knoten dienen soll, im Ordner `rust`:

```sh
cargo run --release --example notfallknoten -- --datei ~/notfall.pakete --lora 192.168.1.50
```

Weitere Angaben: `--funkmodem`, `--gegenstelle` (mehrfach), `--ohne-wlan`. Er
benutzt TCP 47710 für den Abgleich und UDP 47711 zum Auffinden. Eine Firewall auf
dem Rechner muss beides im eigenen Netz zulassen.

### Funkprüfung wiederholen

Auf dem Entwicklungsrechner im Ordner `rust`, mit je zwei laufenden Gegenstellen:

```sh
FUNK_LORA=127.0.0.1:4403,127.0.0.1:4404 cargo test --test emergency_radio lora -- --ignored
FUNK_MODEM=127.0.0.1:8011,127.0.0.1:8012 cargo test --test emergency_radio funkmodem -- --ignored
```

## Grenzen

- Nur Text bis 600 Byte in verschlüsselten privaten Chats mit 2 bis 50 Personen.
  Bilder, Anrufe, Unterhaltungen (Threads) und Bereiche sind ausgenommen.
- Wer den Notfall-Betrieb erst während des Ausfalls einschaltet, ist nicht
  erreichbar.
- Android kann Simul im Hintergrund anhalten, iOS tut es regelmäßig. Dort arbeitet
  der Notfall-Betrieb verlässlich nur bei geöffneter App.
- Unter iOS ist der Empfang von Rundrufen eingeschränkt. Findet ein iPhone im WLAN
  niemanden, hilft eine feste Adresse.
- Zwischenstationen können Pakete weder lesen noch auf Echtheit prüfen. Wer Netze
  mit Unsinn flutet, belegt Speicher; die Obergrenzen je Vorrangstufe begrenzen
  den Schaden.
- Beobachter in Funkreichweite erkennen, dass Simul benutzt wird, sowie Zeitpunkt,
  Größe und Vorrangstufe der Pakete.
- Eine unabhängige Sicherheitsprüfung hat nicht stattgefunden.

## CB-Funk: Technik

| Größe | Wert | Bedeutung |
| --- | --- | --- |
| Kanalbreite | 10 kHz | Mehr als etwa 1.200 bit/s ist kaum robust möglich |
| Sendeleistung Daten (FM) | 4 W | Mit Feststation und Dachantenne etwa 20 bis 50 km, im Gelände weniger |
| Betriebsart | Halbduplex | Es sendet immer nur eine Station |
| Nachricht verschlüsselt | etwa 150 bis 250 Byte | Kurzer Text mit Absender, Empfänger, Zeit, Prüfsumme |
| Durchsatz je Strecke | etwa 800 bis 1.500 Nachrichten pro Stunde | Nur bei freiem Kanal |

Ein Ort mit 2.000 Einwohnern, von denen jeder Zehnte pro Stunde eine
Nachricht nach außen schickt, braucht rund zehn bis fünfzehn Minuten
Sendezeit pro Stunde. Eine Kleinstadt passt nicht mehr auf eine Strecke und
braucht Vorrangregeln und Kontingente.

## CB-Funk: Rechtslage in Deutschland

Grundlage ist die Allgemeinzuteilung der Bundesnetzagentur (Vfg. 88/2026,
gültig bis 31.12.2036).

| Punkt | Regel | Folge |
| --- | --- | --- |
| Datenkanäle | 6, 7, 24, 25, 52, 53, 76, 77 | Nur diese acht Kanäle |
| Leistung | FM-Daten 4 W, SSB-Daten 12 W (Kanäle 6, 7, 24, 25) | Strecken müssen geplant werden |
| Unbemannter Betrieb | Erlaubt, Betreiber behält die Kontrolle | Ortsknoten braucht eine verantwortliche Person und Abschaltung |
| Kopplung mit anderen Netzen | Für Daten erlaubt | Ein Knoten mit Restinternet darf Übergang sein |
| Baken | Verboten | Knoten melden sich nicht regelmäßig ohne Inhalt |
| Dauersendungen | Verboten | Bündel senden, Pausen lassen |
| Gewerbliche Nutzung | Nicht erlaubt | Kein bezahlter Dienst über CB |
| Verschlüsselung | Nicht erwähnt | Vor einem Einsatz schriftlich klären |

Amateurfunk scheidet aus: verschlüsselte Übertragung ist dort nicht zulässig.

## Verworfene Möglichkeit

Reticulum mit LXMF löst Weiterleitung und Zwischenspeicherung ebenfalls, bringt
aber eigene Adressen und Schlüssel mit, die neben den Matrix-Konten zu pflegen
wären. Das kleine eigene Paketformat verwendet stattdessen die vorhandenen Chats
und Geräteprüfungen.

## Offene Fragen

- Zulässigkeit von Verschlüsselung im CB-Funk (Anfrage Bundesnetzagentur). Das
  Funkmodem ist deshalb ohne Adresse außer Betrieb, und Simul weist beim
  Einrichten darauf hin.
- Erprobung mit echten Telefonen (Bluetooth, iOS), Meshtastic-Geräten und zwei
  CB-Stationen.
- Meshtastic-Geräte direkt über USB oder Bluetooth statt über WLAN.

## Quellen

Abgerufen am 25.12.2026, soweit nicht anders angegeben.

1. Briar, How it works: https://briarproject.org/how-it-works/
2. Briar 1.4: https://briarproject.org/news/2021-briar-1.4-released/
3. Briar Mailbox: https://briarproject.org/news/2023-briar-mailbox-released/
4. Bitchat, Quelltext und Beschreibung: https://github.com/permissionlesstech/bitchat
5. Kaspersky zu Mesh-Messengern: https://www.kaspersky.com/blog/mesh-messengers/54192/
6. Albrecht, Eikenberg, Paterson: Breaking Bridgefy, again. USENIX Security 2022:
   https://www.usenix.org/conference/usenixsecurity22/presentation/albrecht
7. Meshtastic, Client API: https://meshtastic.org/docs/development/device/client-api/
8. Bundesnetzagentur, Allgemeinzuteilung CB-Funk, Vfg. 88/2026 (Stand 22.12.2026):
   https://www.bundesnetzagentur.de/DE/Fachthemen/Telekommunikation/Frequenzen/Allgemeinzuteilungen/_DL/MobilfunkDectWlanCBFunk/vfg88_2026.pdf
9. DL9SAU, Vortrag Meshtastic und MeshCore, DARC, 08.03.2026 (Datenraten und
   Grenzen von LoRa-Netzen)
