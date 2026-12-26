# Zwischenablage zwischen eigenen Geräten

Übertragen wird Text bis 32 KB, Ende-zu-Ende-verschlüsselt und nur zwischen
Geräten desselben Kontos, die mit dem Sicherheitsschlüssel bestätigt sind. Beide
Schalter sind anfangs aus und stehen in den Einstellungen unter „Eigene Geräte“:

- **Zwischenablage austauschen:** Dieses Gerät übernimmt, was andere senden, und
  zeigt im Menü „Zwischenablage senden“.
- **Alles Kopierte von selbst senden:** Jeder neu kopierte Text geht ohne
  Knopfdruck hinaus. Vor dem Einschalten erscheint eine Warnung. Der Schalter
  gilt nur für das Gerät, auf dem er steht.

## Gefahr durch Passwörter

Beim Senden von selbst verlässt auch ein kopiertes Passwort das Gerät. Der Weg
ist verschlüsselt, aber am Ziel liegt es offen in der Zwischenablage. Dort können
es andere Apps lesen, und das Zielgerät kann es in seinen Verlauf der
Zwischenablage oder in die Cloud von Microsoft oder Apple übernehmen.

Von selbst sendet Simul nicht:

| Was | Woran erkannt |
|---|---|
| Vertrauliches unter Windows | `ExcludeClipboardContentFromMonitorProcessing`, `Clipboard Viewer Ignore`, `CanIncludeInClipboardHistory` oder `CanUploadToCloudClipboard` mit dem Wert null |
| Vertrauliches unter macOS | Typen nach nspasteboard.org, dazu die älteren von 1Password und Textbausteinen |
| Vertrauliches unter Linux | `x-kde-passwordManagerHint` mit dem Inhalt `secret` |
| Vertrauliches unter Android | `ClipDescription.EXTRA_IS_SENSITIVE` |
| Vertrauliches auf dem iPhone | Apple bietet dafür keine Kennzeichnung, die andere Apps lesen könnten. Erkannt werden nur Apps, die auch dort die Namen vom Mac benutzen. |
| Der Sicherheitsschlüssel von Matrix | Form: „Es“ und 48 Zeichen |

Die Kennzeichnung setzt die App, aus der kopiert wird. Nicht jeder
Passwort-Manager tut das, Erweiterungen im Browser können es oft nicht, und ein
von Hand markiertes Passwort ist nicht zu erkennen. Der Knopf „Zwischenablage
senden“ prüft keine Kennzeichnung: Dort hat der Nutzer selbst entschieden.

Kopiert Simul selbst etwas Vertrauliches, etwa Angaben zur Gesundheit, geht das
über `copyPrivate`. Der Text trägt dann die Kennzeichnungen aus der Tabelle, auf
dem iPhone die vom Mac, und geht auch nicht über Apples Abgleich an andere Geräte.

## Handy

iOS und Android erlauben das Lesen nur der App, die vorne ist. Kopiertes geht
deshalb erst hinaus, wenn man Simul öffnet. Simul meldet dann, welche Geräte es
übernommen haben. iOS hält Simul im Hintergrund an, daher kommt auch Text von
anderen Geräten dort erst beim Öffnen an, sofern er nicht älter als zehn Minuten
ist.

iOS fragt vor jedem Lesen nach. Abstellen lässt sich das unter Einstellungen,
Apps, Simul, „Aus anderen Apps einsetzen“, „Erlauben“. Der Eintrag erscheint, nachdem
iOS einmal gefragt hat.

macOS sieht eine ähnliche Nachfrage vor, siehe Systemeinstellungen, Datenschutz
& Sicherheit. Unter Wayland erfährt Simul vom Kopieren nur, während sein Fenster
vorne ist.

## Aufbau

- `lib/src/devices/clipboard_sync.dart` sieht jede Sekunde nach, ob sich die
  Kennung des Inhalts geändert hat. Gelesen wird der Inhalt nur bei einer
  Änderung. Am Handy ruht das, solange Simul nicht vorne ist.
- `lib/src/devices/system_clipboard.dart` spricht über den Kanal
  `app.simul/clipboard` mit dem System: `change` liefert die Kennung, `read` den
  Text oder `secret`, und `writeSecret` schreibt mit Kennzeichnung.
- Was beim Einschalten oder beim Start am Rechner schon in der Zwischenablage
  liegt, wird nicht gesendet. Am Handy steht die letzte Kennung in den
  Einstellungen, nie der Inhalt.
- Übernommener Text geht nicht zurück. Derselbe eigene Text gilt zehn Sekunden
  lang nicht als neu, damit sich Simul und der Abgleich von Apple oder Microsoft
  nicht gegenseitig anstoßen.

## Geprüft und ungeprüft

`test/auto_clipboard_test.dart` prüft die Regeln mit einer nachgebildeten
Zwischenablage, `integration_test/clipboard_test.dart` die echte unter Linux mit
X11. Ungeprüft: der Ablauf unter Windows, macOS, Android, iOS und Wayland sowie
echte Passwort-Manager.
