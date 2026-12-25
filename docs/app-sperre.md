# App-Sperre

In den Einstellungen lässt sich Simul sperren. Es öffnet sich dann mit der
Entsperrung des Geräts, also Fingerabdruck, Gesicht, PIN oder Passwort. Ein
eigenes Passwort gibt es nicht, und Simul erfährt vom System nur, ob die
Entsperrung geklappt hat.

Gesperrt wird nach jedem Start und nach einer wählbaren Zeit im Hintergrund:
sofort, nach einer Minute, nach fünf Minuten oder nach einer Stunde. Am Rechner
zählt als Hintergrund, wenn das Fenster minimiert oder verdeckt ist, nicht der
bloße Wechsel in ein anderes Fenster.

## Was die Sperre tut

- Sie verdeckt die ganze App. Tastenkürzel wirken nicht mehr, ausgenommen die
  für die Lautstärke.
- Meldungen nennen weder Absender noch Text.
- Die Übersicht der offenen Apps zeigt keinen Inhalt. Vor Android 13 sind
  deshalb bei eingeschalteter Sperre auch Bildschirmfotos von Simul gesperrt.
- Abgleich und laufende Anrufe gehen weiter. Bei einem eingehenden Anruf
  klingelt es, annehmen lässt er sich nach dem Entsperren.
- Ist Simul unter Android der Startbildschirm, bleiben die Apps des Telefons über
  „Andere Apps“ erreichbar. Gesperrt ist nur Simul.
- Ein- und Ausschalten verlangt selbst die Entsperrung.

Gibt es die Sperre des Geräts nicht mehr, schaltet sich die App-Sperre ab. Wer
sie abschalten konnte, kannte sie, und sonst wäre der Besitzer ausgesperrt.

## Grenzen

Die Sperre schützt vor Blicken auf ein offenes Gerät. Sie verschlüsselt nichts
zusätzlich: Die Datenbank ist ohnehin verschlüsselt, ihr Schlüssel liegt im
Schlüsselbund des Systems. Wer Dateien des angemeldeten Benutzers ändern kann,
kann auch die Einstellung ändern.

Unter Linux fehlt eine einheitliche Schnittstelle dafür. Dort bietet Simul die
Sperre nicht an, es bleibt die Bildschirmsperre.

## Geprüft und ungeprüft

Die Abläufe sind mit einer nachgebildeten Entsperrung geprüft. Ungeprüft ist die
echte Abfrage unter Android, iOS, macOS und Windows. Umsetzung: `lib/src/lock/`,
Paket `local_auth`.
