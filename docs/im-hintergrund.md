# Weiterlaufen ohne Fenster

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

## Aufbau

- `lib/src/background/app_window.dart` spricht über den Kanal `app.simul/window`
  mit dem Fenster. Die Gegenstellen sind `linux/runner/my_application.cc`,
  `windows/runner/flutter_window.cpp` und `macos/Runner/MainFlutterWindow.swift`.
- Ohne sichtbares Fenster zeichnet Flutter nicht, und Dialoge wie der eingehende
  Anruf entstünden erst beim nächsten Öffnen. `keep_running.dart` fordert deshalb
  ein Bild je Sekunde an. Das gilt auch für ein minimiertes Fenster.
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
Windows und macOS, dort ist bisher nur das Übersetzen geprüft.
