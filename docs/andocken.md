# Andocken am Bildschirmrand

Unter Windows und Linux lässt sich Simul links oder rechts an den Bildschirmrand
heften. Es steht dann schmal in voller Höhe da und zeigt je Chat eine Zeile.
Öffnet man einen Chat, wächst das Fenster zur Bildschirmmitte hin; die Liste
bleibt am Rand stehen. „Chat zuklappen“ macht es wieder schmal.

Angeheftet wird über das Menü über den Chats, in den Einstellungen unter „Am
Bildschirmrand“ oder indem man ein schmales Fenster (bis 480 Punkte) an den Rand
zieht. Das Einrasten lässt sich abschalten.

| | Windows | Linux mit X11 | Linux mit Wayland | macOS |
|---|---|---|---|---|
| Links und rechts | ja | ja | nein | noch nicht |
| Andere Fenster machen Platz | ja | ja, wenn der Fensterverwalter es kann | nein | – |
| Titelleiste | die des Systems | eigene schmale Leiste | – | – |
| Vom Rand wegziehen löst | ja | nein, Knopf in der Leiste | – | – |

Oben und unten gibt es nicht: Eine Liste braucht Höhe.

Unter Wayland bestimmt kein Programm, wo sein Fenster steht. Die Einstellungen
sagen das. Mit `GDK_BACKEND=x11` gestartet, läuft Simul über XWayland und kann es
dort in der Regel doch.

## Verhalten

- „Platz freihalten“ reserviert nur die Breite der Liste. Der aufgeklappte Chat
  liegt über den anderen Fenstern und gerät dahinter, sobald man in eines davon
  klickt. Ohne die Einstellung liegt die Liste über allem.
- Ist das Fenster geschlossen oder minimiert, bleibt kein Platz frei.
- Liegt der gewählte Rand unter Linux an einem zweiten Monitor, bleibt kein Platz
  frei, denn X11 kennt nur die Außenränder aller Bildschirme zusammen.
- Vor der Anmeldung bleibt das Fenster ein gewöhnliches.

## Aufbau

- `lib/src/dock/dock.dart` hält das Fenster auf dem Stand der Einstellungen.
  `dock_window.dart` spricht dafür über den Kanal `app.simul/dock` mit dem System,
  `dock_state.dart` sagt der Oberfläche, ob es geklappt hat. Am Rand überstimmt
  `activeSkinProvider` den Aufbau des Skins: Liste außen, kompakte Einträge.
- Windows (`windows/runner/window_dock.cpp`): Mit „Platz freihalten“ meldet sich
  das Fenster als Leiste an (`SHAppBarMessage`), wie die Taskleiste.
- Linux (`linux/runner/window_dock.cc`): Das Fenster wird zur Leiste
  (`_NET_WM_WINDOW_TYPE_DOCK` mit `_NET_WM_STRUT_PARTIAL`). Fensterverwalter lesen
  die Art nur beim Erscheinen, deshalb verschwindet es beim Anheften kurz.

## Prüfen

`integration_test/dock_test.dart` misst am echten Bildschirm nach: Lage, Höhe und
den Platz, der anderen Fenstern bleibt. Unter Linux braucht er openbox, xdotool und
xprop.

Geprüft ist unter Linux: Anheften, Seitenwechsel, Auf- und Zuklappen, Breite
ziehen, Einrasten, Schließen und Wiederkommen mit openbox, Xfwm und Mutter,
dazu das Anheften über XWayland unter Mutter. Unter Windows lief der Test auf
einem Rechner der CI. Ungeprüft: mehrere Monitore, KDE sowie unter Windows das
Ziehen mit der Maus, Vollbildprogramme und ein Neustart des Explorers.
