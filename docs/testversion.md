Simul ist ein Messenger für das offene Netz Matrix. Diese Fassung dient dem Testen: Sie kann Fehler enthalten und sollte nicht der einzige Weg zu wichtigen Menschen sein.

## Voraussetzung

Benötigt wird ein Matrix-Konto mit Benutzername und Passwort. Simul meldet nur an, ein Konto legt man beim Anbieter an; „Noch kein Konto?“ auf der Anmeldeseite führt zu matrix.org. Konten ohne Passwort (Anmeldung über Google, Apple oder ähnliche Dienste) werden nicht unterstützt. Besteht für das Konto bereits ein Sicherheitsschlüssel, sollte er bereitliegen: Ohne ihn sind ältere verschlüsselte Nachrichten auf einem neuen Gerät nicht lesbar. Fehlt er noch, bietet Simul nach der Anmeldung an, ihn einzurichten.

## Installation

Die Dateien stehen am Ende dieser Seite unter „Assets“.

**Windows 10 und 11** (`simul-windows.zip`): Archiv vollständig entpacken und im Ordner „Simul“ die Datei `messenger.exe` starten. Windows warnt, weil die Fassung nicht signiert ist. Weiter geht es mit „Weitere Informationen“ und „Trotzdem ausführen“.

**Linux, 64 Bit** (`simul-linux.tar.gz`): gebaut unter Ubuntu 24.04, ältere Systeme können zu alt sein. Entpacken und starten:

```bash
tar -xzf simul-linux.tar.gz
./Simul/messenger
```

**iPhone ab iOS 15** (`simul-iphone-unsigniert.ipa`): nur für Geübte. Die Datei muss mit einer eigenen Apple-ID signiert und alle 7 Tage erneuert werden, siehe [Anleitung](https://github.com/mcullmann/simul/blob/dev/docs/iphone-testversion.md).

## Herkunft prüfen

Die Warnungen der Betriebssysteme bedeuten hier, dass kein kostenpflichtiges Zertifikat vorliegt. Simul sollte deshalb nur von dieser Seite geladen werden. `SHA256SUMS.txt` nennt die Prüfsummen. Zum Vergleich unter Windows (PowerShell, im Ordner des Downloads):

```powershell
Get-FileHash simul-windows.zip
```

## Aktualisieren

Programm beenden und die neue Fassung an die Stelle der alten legen. Anmeldung und Verlauf liegen getrennt davon und bleiben erhalten.

## Bekannte Grenzen

- Ist Simul beendet, kommen keine Benachrichtigungen an. Auf dem iPhone gilt das, sobald die App nicht mehr vorne ist.
- Beim Beitreten in einen Sprachkanal ist das Mikrofon sofort an.
- Das Anheften an den Bildschirmrand geht unter Windows und Linux, unter Wayland nur nach dem Start mit `GDK_BACKEND=x11 ./Simul/messenger`.
- Für Anrufe muss der Matrix-Server Anrufe über LiveKit anbieten.
- Geprüft ist vor allem die Linux-Fassung.

## Rückmeldung

Fehler lassen sich unter [Issues](https://github.com/mcullmann/simul/issues) melden. Die Seite ist öffentlich: Bitte keine Namen, Matrix-IDs, Nachrichten oder Schlüssel hineinschreiben, auch nicht auf Bildern.

Lizenz: AGPL-3.0. Der Quelltext genau dieser Fassung liegt als „Source code“ bei.
