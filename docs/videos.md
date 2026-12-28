# Videos, Hineinziehen und Einfügen

## Senden

Vor dem Senden ermittelt Simul Maße und Dauer eines Videos (`measureVideo` in
`lib/src/video/video_files.dart`), unter Linux auch ein Vorschaubild. Beides
geht als `m.video` hinaus, in verschlüsselten Chats verschlüsselt. Lässt sich
das Video auf dem Gerät nicht lesen, fehlen diese Angaben, gesendet wird es
trotzdem. Forenbeiträge tragen wahlweise ein Bild oder ein Video.

## Abspielen

Das Paket `video_player` gibt die Schnittstelle vor. Dahinter steht je System
ein anderer Spieler:

| System | Spieler |
| --- | --- |
| Android, iOS, macOS | `video_player` |
| Windows | `video_player_win` (Media Foundation) |
| Linux | eigener auf GStreamer: `linux/runner/video_player.cc`, `lib/src/video/linux_video.dart` |

Welche Formate laufen, bestimmt das System. Unter Linux braucht H.264, also
fast jedes Handyvideo, das Paket `gstreamer1.0-libav`. Fehlt es, nennt Simul es
und bietet das Speichern an.

Die Spieler lesen nur Dateien. Ein geöffnetes Video liegt deshalb entschlüsselt
unter `videos/` im Datenordner der App, unter zufälligem Namen und nur, bis es
geschlossen wird. Reste nach einem Absturz entfernt der nächste Start.

Vor dem Abspielen prüft Simul den Anfang der Datei. Abspiellisten (HLS, DASH)
lehnt es ab: Sie ließen den Spieler fremde Adressen aufrufen und verrieten dem
Absender IP-Adresse und Zeitpunkt.

Videos ohne Vorschaubild lädt Simul nicht von selbst, sie zeigen nur Name,
Größe und Länge.

## Hineinziehen und Einfügen

Am Rechner nimmt jeder Chat, jede Unterhaltung und jeder Forenbeitrag Dateien
an, die jemand auf ihn zieht (Paket `desktop_drop`). `Strg+V` im Eingabefeld
sendet kopierte Dateien und Bilder (Paket `pasteboard`). Liegt neben dem Bild
auch Text in der Zwischenablage, wie bei Tabellen, gewinnt der Text. In beiden
Fällen fragt Simul vorher nach und bietet Platz für einen Text dazu. Ordner
lassen sich nicht senden.

Ein eingefügtes Bild liegt bis zum Senden als Datei im Zwischenordner des
Systems und wird danach entfernt.

## Ungeprüft

- Windows, macOS, Android und iOS: nur übersetzt, kein Video abgespielt.
- Hineinziehen und Einfügen unter Windows, macOS und Wayland.
- Zusammenspiel mit Element.
- Videos über einige hundert Megabyte. Sie werden beim Öffnen ganz geladen.
