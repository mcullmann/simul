# Simul als Startbildschirm

Unter Android kann Simul den Startbildschirm des Telefons ersetzen. iOS lässt das
keiner App zu; dort bleibt es bei der Startseite innerhalb von Simul.

## Einschalten

`Bereiche > Startbildschirm dieses Telefons`. Android fragt vorher nach. Ohne
Zustimmung bleibt alles, wie es war. Derselbe Schalter gibt den Platz wieder frei;
danach gilt der vorherige Startbildschirm oder Android fragt.

## Was sich ändert

- Die Starttaste öffnet die Startseite, auch über offenen Fenstern. „Zurück“ führt
  dorthin und nicht aus Simul hinaus.
- Unter den Kacheln stehen ausgewählte Apps und „Alle Apps“ mit Suche. Langes
  Drücken legt eine App auf die Startseite oder öffnet ihre Angaben im System,
  auch zum Entfernen.
- Die Suche der Startseite findet auch Apps.

Welche Apps installiert sind, liest Simul erst, wenn es der Startbildschirm ist. Die
Liste bleibt auf dem Gerät.

## Aufbau

| Teil | Aufgabe |
| --- | --- |
| `AndroidManifest.xml`, `HomeActivity` | Zweitname von `MainActivity` für die Starttaste, anfangs abgeschaltet |
| `HomeScreen.kt` | Apps nennen und öffnen, Platz übernehmen und freigeben |
| `MainActivity.kt` | Starttaste weiterreichen; mehrere Fenster teilen sich eine laufende App |
| `lib/src/home/phone_apps.dart` | Schnittstelle `PhoneHome`, in Tests ersetzt |
| `lib/src/home/all_apps.dart` | Übersicht aller Apps |

## Grenzen

- Kein Arbeitsprofil, keine Widgets anderer Apps, keine Ordner.
- Hintergrundbild und Farben kommen aus dem Skin, nicht vom System.
