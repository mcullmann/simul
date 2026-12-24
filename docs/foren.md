# Foren

Ein Forum ist ein Kanal einer Community, in dem Beiträge mit Titel stehen. Über
Beiträge und Kommentare stimmen die Mitglieder ab, Kommentare sind verschachtelt.
Angelegt wird es über `Community verwalten > Forum anlegen`.

## Aufbau in Matrix

| Teil | Umsetzung |
| --- | --- |
| Forum | Raum mit dem Typ `app.simul.forum`, eingehängt wie ein Kanal |
| Beitrag | `m.room.message` (`m.text` oder `m.image`) mit dem Feld `app.simul.post` |
| Kommentar | Antwort in der Unterhaltung (`m.thread`), die mit dem Beitrag beginnt |
| Antwort auf einen Kommentar | dieselbe Unterhaltung, `m.in_reply_to` nennt den Kommentar |
| Stimme | Reaktion ⬆️ oder ⬇️, je Mitglied höchstens eine |

Das Feld eines Beitrags enthält `v` (1), `title` und auf Wunsch `link`. Der Text
steht nur im `body`, dort folgen Titel, Text und Link als Absätze aufeinander.
Clients ohne Foren zeigen deshalb einen lesbaren Text. Umgekehrt gilt eine
gewöhnliche Nachricht, die jemand mit einem anderen Client in das Forum schreibt,
als Beitrag ohne Titel.

Angaben aus fremden Ereignissen werden vor der Anzeige geprüft. Als Link gelten
nur Adressen mit `http` oder `https`; angezeigt wird der tatsächliche Zielrechner.

## Sortierung

| Name | Maß |
| --- | --- |
| Angesagt | Logarithmus der Differenz der Stimmen plus Alter; das Zehnfache an Stimmen entspricht 12,5 Stunden |
| Neu | Zeitpunkt |
| Beste | untere Grenze des Wilson-Intervalls (80 %) für den Anteil an Zustimmung |
| Umstritten | viele Stimmen bei ausgeglichenem Verhältnis |

Gerechnet wird auf dem Gerät. Neue Stimmen ändern die Zahlen sofort, die
Reihenfolge aber erst, wenn Beiträge hinzukommen, wegfallen oder anders sortiert
wird. „Beste“ und „Umstritten“ laden dafür den Verlauf weiter nach, höchstens 40
Abschnitte je Schritt.

## Verschlüsselung und Sichtbarkeit

Beim Anlegen ist zu wählen:

- **Verschlüsselt** (Voreinstellung): Inhalte lesen nur Mitglieder. Wer später
  beitritt, kann ältere Beiträge nicht entschlüsseln.
- **Nicht verschlüsselt:** Auch spätere Mitglieder lesen alles, der Server
  ebenfalls.

In beiden Fällen sehen der Server und alle Mitglieder, wer wie abgestimmt hat,
denn Matrix verschlüsselt Reaktionen nicht. Anonyme Stimmen sind damit nicht
möglich.

## Meldungen

Nach dem Anlegen oder Beitreten meldet ein Forum nur Erwähnungen und Antworten an
einen selbst. Umstellen lässt sich das wie bei jedem Chat.
