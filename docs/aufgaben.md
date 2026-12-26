# Aufgaben

Das Plugin `tasks` führt eigene Listen, mit anderen geteilte Listen und die Projekte
einer selbst gewählten Vikunja-Instanz in einer Ansicht zusammen. Der Quelltext liegt
in `lib/src/plugins/tasks/`, der wiederverwendbare Zugang zu Vikunja in
`lib/src/plugin/kit/vikunja.dart`.

## Schutzziele

1. Eigene und geteilte Aufgaben sind Ende-zu-Ende verschlüsselt. Listennamen stehen
   ausschließlich in verschlüsselten Einträgen; der Raum trägt einen neutralen Namen.
2. Der Heimserver erfährt Zeitpunkte und Größen von Änderungen sowie die Mitglieder
   geteilter Listen, nicht aber Inhalte.
3. Aus Vikunja gelangt nichts selbsttätig nach Matrix und umgekehrt. Das Verschieben
   einer Aufgabe nach Vikunja setzt eine Bestätigung voraus, weil deren Betreiber
   die Inhalte lesen kann.
4. Adresse und Token der Instanz sind dem Plugin nicht bekannt
   (`docs/externe-dienste.md`).
5. Die Eingabe wird auf dem Gerät ausgewertet. Erinnerungen nennen den Titel erst
   nach ausdrücklicher Einstellung.

## Eigene und geteilte Listen

Alle eigenen Listen liegen in einem gemeinsamen Raum, der mit dem ersten Eintrag
entsteht. Als eigener Raum gilt nur, was das eigene Konto laut dem ersten Ereignis des
Raums allein angelegt hat; Name und Art bestimmt dagegen, wer einen Raum anlegt. Tritt
dem eigenen Raum ein weiteres Mitglied bei, schreibt das Plugin nicht mehr hinein. Jede geteilte Liste erhält einen eigenen Raum. Ein Eintrag besteht aus
Feldern mit je einem Zeitstempel. Treffen zwei Fassungen zusammen, gilt je Feld die
jüngere; gleichzeitige Änderungen verschiedener Felder bleiben dadurch beide
erhalten. Zeitstempel aus der Zukunft werden auf den Sendezeitpunkt begrenzt. Ändern zwei
Personen zugleich dieselbe Notiz, bleiben beide Fassungen im Text stehen.
Gelöschtes verbleibt 30 Tage im Papierkorb.

Verlässt die letzte Aufsicht eine geteilte Liste, bestimmt sie zuvor eine Nachfolge
unter den Mitgliedern; andernfalls könnte niemand mehr jemanden einladen oder
ausschließen. Die Nachfolge darf die Aufsicht ihrerseits weitergeben. Neu Eingeladene
sehen ältere Einträge erst, wenn das Gerät eines anderen Mitglieds sie erneut
verschlüsselt sendet; eine leere Liste weist darauf hin.
Ein Ausschluss ist eine Sperre; eine erneute Einladung hebt sie nach Rückfrage auf.

## Vikunja

Vorausgesetzt wird Fassung 2.4 oder neuer (`/api/v2/`). Beobachtetes Verhalten der
Fassung 2.9.1, das den Aufbau bestimmt:

| Beobachtung | Folge |
| --- | --- |
| `PATCH` ändert nur genannte Felder, wertet `If-Match` aber nicht aus | Vor jeder Änderung wird gelesen; weicht eines der betroffenen Felder vom bekannten Stand ab, entscheidet der Nutzer |
| Ein Fälligkeitstag ohne Uhrzeit ist nicht vorgesehen | Er wird als 12:00:01 Uhr Ortszeit abgelegt; auch 00:00 und 23:59 gelten beim Lesen als Tag ohne Uhrzeit |
| Fehlt dem Token ein einzelnes Recht, lautet die Antwort 401 wie bei ungültigem Token | Eine zweite Leseanfrage unterscheidet beide Fälle |
| Der Server verschiebt wiederkehrende Aufgaben beim Abhaken selbst | Nach unklarem Ausgang wird ein Haken nicht erneut gesendet, sondern erst der Stand gelesen |

Ohne Verbindung warten Änderungen in einer verschlüsselten Warteschlange auf dem
Gerät. Gelöscht wird nur in den Papierkorb von Vikunja; endgültiges Löschen ist
nicht vorgesehen. Trennt der Nutzer den Dienst oder nimmt er die Freigabe zurück,
entfernt Simul nach Bestätigung sofort alles von dort. Fehlt der Dienst ohne eine solche
Bestätigung, etwa bei gesperrtem Schlüsselbund, wird der Zwischenstand gelöscht; nur
Ungesendetes bleibt höchstens sieben Tage erhalten und lässt sich vorher verwerfen. Notizen
über 4000 Zeichen sind nur lesbar, da ein Zurückschreiben sie kürzen würde.
Beschreibungen werden in linearer Zeit in Text umgewandelt, damit fremde Inhalte die
Oberfläche nicht blockieren. Bei geöffneter Seite wird alle fünf Minuten abgeglichen, sonst
stündlich.

## Eingabe

Die Eingabezeile erkennt deutsche Angaben zu Tag, Uhrzeit und Wiederholung sowie
`+Liste`, `#Schlagwort`, `@Person` und `!Priorität`. Erkanntes wird hervorgehoben und
lässt sich einzeln abwählen; es verbleibt dann im Titel.

## Prüfung

| Gegenstand | Verfahren |
| --- | --- |
| Eingabe, Wiederholung, Zusammenführung, Oberfläche | `flutter test test/plugins/tasks_quick_test.dart test/plugins/tasks_store_test.dart test/plugins/tasks_review_test.dart test/plugins/tasks_test.dart` |
| Zugang zu Vikunja, nachgestellt | `flutter test test/plugins/tasks_remote_test.dart` |
| Zugang zu Vikunja 2.9.1, lokale Instanz | derselbe Test mit `VIKUNJA_TEST` und `VIKUNJA_TEST_TOKEN` |

## Grenzen

- Unter Linux und Windows erscheinen Erinnerungen nur, solange Simul läuft, sonst beim
  nächsten Start. Android kann sie um einige Minuten verschieben.
- Geladen werden höchstens 3000 Aufgaben je Instanz, die ältesten entfallen mit Hinweis.
- Bei Vikunja ist zwischen Lesen und Ändern ein kurzer Zeitraum ungeschützt, da der
  Server keine bedingten Änderungen auswertet.
- Kommentare und Anhänge aus Vikunja werden nicht angezeigt; Zuständige lassen sich
  dort nicht ändern.
- Nicht geprüft sind der Betrieb auf Telefonen sowie geteilte Listen mit mehreren
  Konten an einem echten Heimserver.
