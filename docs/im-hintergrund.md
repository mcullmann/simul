# Weiterlaufen im Hintergrund

Schließt man am Rechner das Fenster, läuft Simul weiter: Neue Nachrichten werden
gemeldet, Anrufe klingeln. Beim ersten Mal sagt eine Meldung das dazu.

| | Linux | Windows | macOS |
|---|---|---|---|
| Fenster zurückholen | Symbol in der Leiste, Simul noch einmal starten, Meldung antippen | ebenso | Symbol im Dock, Meldung antippen |
| Beenden | Menü über den Chats | Menü über den Chats, Rechtsklick auf das Symbol | Menü über den Chats, Cmd+Q |
| Start mit dem Rechner | Einstellungen | Einstellungen | Systemeinstellungen, Anmeldeobjekte |

Das Symbol zeigen unter Linux KDE, Cinnamon, Xfce und Ubuntu, reines GNOME ohne
Erweiterung nicht. In den Einstellungen unter „Im Hintergrund“ lässt sich das
Weiterlaufen abschalten. Schließen beendet Simul dann wie früher.

## Handy

Unter Android hält ein Dienst im Vordergrund die Verbindung. Android zeigt dafür
eine dauerhafte Meldung. Der Dienst startet auch nach dem Einschalten des Geräts
und lässt sich mit „Verbunden bleiben“ abschalten. Liegt das Handy eine Weile,
hält Android das Netz trotzdem an, wenn Simul nicht vom Stromsparen ausgenommen
ist; die Einstellungen bieten das an. Einen Push-Dienst von Google benutzt Simul
nicht: Der erführe, wann jemand Nachrichten bekommt.

In einem Anruf hält derselbe Dienst das Mikrofon offen, während eine andere App
vorne ist. Ohne ihn schaltete Android es stumm.

Auf dem iPhone geht das nicht. Apple lässt Apps im Hintergrund nur über den
eigenen Push-Dienst wecken, und der setzt ein bezahltes Entwicklerkonto voraus.

## Aufbau

- `lib/src/background/app_window.dart` spricht über den Kanal `app.simul/window`
  mit dem Fenster. Die Gegenstellen sind `linux/runner/my_application.cc`,
  `windows/runner/flutter_window.cpp` und `macos/Runner/MainFlutterWindow.swift`.
- Ohne sichtbares Fenster zeichnet Flutter nicht, und Dialoge wie der eingehende
  Anruf entstünden erst beim nächsten Öffnen. `keep_running.dart` fordert deshalb
  ein Bild je Sekunde an. Das gilt auch für ein minimiertes Fenster.
- Android: `SimulEngine.kt` hält die eine laufende App des Prozesses, die sich
  Fenster und `BackgroundService.kt` teilen. Das Fenster bekommt sie über
  `getCachedEngineId`; über `provideFlutterEngine` würde eine
  `FlutterFragmentActivity` sie beim Schließen beenden.
- Das Symbol unter Linux folgt der Vorgabe „StatusNotifierItem“ ohne weitere
  Pakete.
- In fertigen Paketen läuft Simul je Benutzer nur einmal. Ein zweiter Start holt
  das Fenster des ersten nach vorn. Debug-Fassungen dürfen mehrfach laufen, damit
  Tests neben einem offenen Simul gehen.
- Der Start mit dem Rechner benutzt `--hidden`. Unter Linux steht er in
  `~/.config/autostart/app.simul.client.desktop`, unter Windows im Schlüssel
  `Run` des Benutzers. Wer das Programm verschiebt, schaltet ihn einmal aus und
  wieder ein.

## Geprüft und ungeprüft

Unter Linux am echten Fenster geprüft: Schließen, Klingeln und Meldung ohne
Fenster, zweiter Start, Start mit `--hidden`, Klick auf das Symbol. Die Leiste war
dabei nachgebildet. Ungeprüft: Wayland, echte Leisten sowie der Ablauf unter
Windows, macOS und Android, dort ist bisher nur das Übersetzen geprüft.
