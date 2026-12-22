# Notfall-Betrieb: Übertragung ohne Internet

Stand 22.12.2026. Analyse zu SPEC Phase 6 und Abschnitt 6.2. Keine
Rechtsberatung. Datenrate, Reichweite und Durchsatz für CB-Funk sind
Erfahrungswerte aus dem Packet-Radio-Betrieb und nicht selbst gemessen.

## Kurzfazit

- Von Ort zu Ort über CB-Funk ist machbar, aber nur für kurze Texte: rund
  1.200 bit/s, einige hundert Nachrichten pro Stunde und Strecke. Keine
  Bilder, Dateien oder Anrufe.
- Matrix selbst lässt sich nicht über Funk fahren, das Protokoll braucht zu
  viel Bandbreite. Der Notfall-Betrieb ist ein eigener, sparsamer Weg, dessen
  Nachrichten später in die Matrix-Räume übernommen werden.
- Der Notfall-Betrieb wird unabhängig vom Funkgerät gebaut: CB-Funk zwischen
  Orten, LoRa im Ort, WLAN und Bluetooth von Gerät zu Gerät, alle hinter
  derselben Schnittstelle.
- Offen ist, ob verschlüsselte Datenübertragung im CB-Funk zulässig ist. Die
  Allgemeinzuteilung verbietet sie nicht, erwähnt sie aber auch nicht.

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

## Alternativen und Ergänzungen

| Weg | Datenrate | Reichweite | Stärke | Schwäche |
| --- | --- | --- | --- | --- |
| CB-Funk Daten | etwa 1 kbit/s | 20 bis 50 km | Lizenzfrei, unbemannt erlaubt | Ein Sender zur Zeit, große Antenne |
| LoRa-Mesh auf 868 MHz | 1 bis 3,5 kbit/s | wenige km | Günstig, Akku und Solar | Sehr wenig Sendezeit erlaubt, bricht bei vielen Teilnehmern ein |
| Reticulum mit LXMF | ab etwa 250 bit/s | je nach Funkgerät | Verschlüsselt, speichert und leitet weiter, läuft über fast jedes Funkgerät | Eigene Adressen, kein Matrix |
| WLAN direkt, Bluetooth | MBit/s | 10 bis 100 m | Jedes Handy kann es | Nur in der Nähe |
| Datenträger, QR-Code | beliebig | so weit ein Mensch läuft | Geht immer | Langsam |

Reticulum löst Weiterleitung, Verschlüsselung und Zwischenspeichern bereits
und wäre ein möglicher Unterbau. Das wäre eine neue Abhängigkeit und ist noch
nicht entschieden.

## Aufbau in Simul

1. Das Gerät gibt ausgehende Nachrichten über WLAN, Bluetooth oder LoRa beim
   Ortsknoten ab.
2. Der Ortsknoten sortiert nach Vorrang, packt komprimierte Bündel und funkt
   sie zum nächsten Ort. Er kann die Inhalte nicht lesen.
3. Der nächste Knoten verteilt, was für seinen Ort bestimmt ist, und reicht
   den Rest weiter. Bündel haben eine Lebensdauer und eine Höchstzahl an
   Stationen.
4. Der Empfänger entschlüsselt, sieht die Nachricht im gewohnten Chat mit dem
   Hinweis auf den Weg und bestätigt auf demselben Weg.
5. Nach dem Ausfall werden die Nachrichten in die Matrix-Räume übernommen,
   Doppelte werden abgeglichen.

Grundsätze: Ende-zu-Ende-Verschlüsselung mit Schlüsseln, die vorher über
Matrix ausgetauscht wurden. Nur Text mit fester Obergrenze, binäres Format.
Vorrang: Notruf vor Lebenszeichen vor Text, Kontingent je Person. Jeder
Funkweg ist ein austauschbarer Baustein hinter derselben Schnittstelle.

## Schon jetzt im Kern einzuplanen

- Transport-Schnittstelle, Matrix als erste Umsetzung.
- Herkunftsweg je Nachricht.
- Kleines Nachrichtenformat für schmale Wege, getrennt vom Matrix-Format.

## Offene Fragen

- Zulässigkeit von Verschlüsselung im CB-Funk (Anfrage Bundesnetzagentur).
- Reticulum als Unterbau oder eigenes Format.
- Betrieb und Auffinden der Ortsknoten ohne Baken (vorab verteilte Liste).
- Adressierung ohne erreichbaren Homeserver.
- Feldversuch mit zwei CB-Stationen.

## Quellen

- Bundesnetzagentur, Allgemeinzuteilung CB-Funk, Vfg. 88/2026:
  https://www.bundesnetzagentur.de/DE/Fachthemen/Telekommunikation/Frequenzen/Allgemeinzuteilungen/_DL/MobilfunkDectWlanCBFunk/vfg88_2026.pdf
- DL9SAU, Vortrag Meshtastic und MeshCore, DARC, 08.03.2026 (Datenraten und
  Grenzen von LoRa-Netzen)
- Styrene, Matrix + Reticulum Integration:
  https://mesh-styrene-io.pages.dev/docs/research/matrix-reticulum-integration
