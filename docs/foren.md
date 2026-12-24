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
| Themen, Regeln, gesperrte Beiträge | Zustandsereignis `app.simul.forum` mit `topics`, `rules` und `locked` |
| Beschreibung, Angepinntes | `m.room.topic`, `m.room.pinned_events` |

Das Feld eines Beitrags enthält `v` (1), `title` und auf Wunsch `link`, `topic`
und `spoiler`. Der Text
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

## Moderation

Rechte folgen den Rollen in Matrix. Ab der Rolle Moderator lassen sich
Beschreibung, bis zu 20 Themen und 15 Regeln festlegen, Beiträge anpinnen,
Kommentare sperren und fremde Beiträge löschen.

- Beschreibung, Themen, Regeln und die Kennungen gesperrter Beiträge stehen
  unverschlüsselt auf dem Server, auch in verschlüsselten Foren. Matrix
  verschlüsselt Zustandsereignisse nicht. Das Thema eines einzelnen Beitrags ist
  Teil der Nachricht und damit verschlüsselt.
- Die Sperre von Kommentaren ist eine Abmachung der Clients. Wer einen Client
  ohne Foren benutzt, kann weiter antworten.
- Simul fragt die Einrichtung beim Öffnen ab. Änderungen anderer erscheinen erst
  dann.
- Eine Meldung geht wahlweise als Direktnachricht an bis zu drei Personen der
  Moderation, die damit erfahren, wer gemeldet hat, oder an den Betreiber des
  eigenen Servers. Letzterer kann den Inhalt in verschlüsselten Foren nicht lesen.

## Startseite, Gemerktes und Punkte

„Für dich“ mischt die Beiträge der 30 zuletzt genutzten Foren und sortiert sie
nach denselben Maßen wie ein einzelnes Forum.

Gemerkte Beiträge und Kommentare stehen als Paare aus Raum- und
Nachrichtenkennung in den Kontodaten (`app.simul.saved`, höchstens 500). Sie sind
dadurch auf allen Geräten verfügbar. Der Server sieht, was gemerkt ist, aber
weder Titel noch Text.

Die Punkte einer Person sind die Summe der Stimmen für ihre Beiträge und
Kommentare, abzüglich der Gegenstimmen und ohne die eigene Stimme. Gerechnet wird
auf dem Gerät aus dem geladenen Verlauf. Die Zahl kann daher je Gerät abweichen.

## Öffentliche Foren

Ein öffentliches Forum gehört zu keiner Community. Jeder kann es finden, lesen
und betreten; es ist nicht verschlüsselt. Beim Anlegen entsteht eine Adresse der
Form `#name:server`.

Die Suche fragt das Verzeichnis des eigenen oder eines genannten Servers nach
Räumen vom Typ `app.simul.forum`. Ein gemeinsames Verzeichnis aller
Matrix-Server gibt es nicht. Ob ein Server neue Räume in sein Verzeichnis
aufnimmt, entscheidet sein Betrieb; Synapse lehnt es ohne eigene Regel ab. Simul
prüft das nach dem Anlegen und nennt dann die Adresse, über die andere das Forum
trotzdem finden.
