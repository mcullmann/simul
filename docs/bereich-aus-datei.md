# Bereich aus einer Datei

Ein eigener Bereich lässt sich ohne Programmieren bauen. Eine JSON-Datei beschreibt
Namen, Felder und Beschriftungen; Liste, Suche, Filter, Formular, Detailseite,
Postfach und Gespräche stellt Simul. Die Datei enthält kein Programm und kann
deshalb nichts tun, was hier nicht steht.

## Schritte

1. In Simul `Bereiche > Vorlage speichern`. Die Vorlage ist ein vollständiger
   Bereich zum Verleihen von Gegenständen.
2. Die Datei in einem Texteditor ändern. Zuerst die `id`.
3. `Bereiche > Aus Datei hinzufügen`. Fehler nennt Simul mit Stelle und Grund.
4. Einschalten.

Weitergegeben wird ein Bereich als Datei, etwa im Chat. Alle mit derselben `id`
sehen dieselben Tafeln. Wer eine neue Fassung aufnimmt, behält Einträge und
Gespräche.

## Kleinstes Beispiel

```json
{
  "format": 1,
  "id": "x-buecherregal",
  "name": "Bücherregal",
  "tagline": "Bücher verschenken und tauschen.",
  "icon": "book",
  "entry": {
    "one": "Buch",
    "many": "Bücher",
    "title": "titel",
    "fields": [
      { "id": "titel", "label": "Titel", "type": "text", "required": true },
      {
        "id": "zustand",
        "label": "Zustand",
        "type": "choice",
        "options": ["Wie neu", "Gelesen", "Abgenutzt"],
        "filter": true
      }
    ]
  }
}
```

## Angaben zum Bereich

| Feld | Bedeutung |
| --- | --- |
| `format` | Pflicht. Derzeit `1`. |
| `id` | Pflicht. Beginnt mit `x-`, dann Kleinbuchstaben, Ziffern, Bindestriche, höchstens 40 Zeichen. Danach nicht mehr ändern. Ein eigener Zusatz wie `x-verein-leihkiste` vermeidet Verwechslungen. |
| `name` | Pflicht, bis 24 Zeichen. |
| `tagline` | Pflicht. Ein Satz für die Übersicht, bis 90 Zeichen. |
| `icon` | Name aus der Liste unten. |
| `color` | Farbe wie `"#5E5230"`. Ruhige, dunkle Töne passen zu den übrigen Bereichen. |
| `group` | Platz in der Übersicht: `close`, `together`, `people`, `local`, `help`. |
| `author` | Steht vor dem Einschalten dabei. |
| `discreet` | `true`: Meldungen nennen anfangs weder Namen noch Inhalt. |
| `calls` | `true`: In Gesprächen kann man anrufen. |
| `boards` | Wie Tafeln heißen (`one`, `many`) und welche es gibt (`access`): `closed` nur auf Einladung, `onRequest` für alle zu finden, Beitritt auf Anfrage, `sealed` offen für alle und verschlüsselt (Simul bietet dann auch „auf Anfrage“ an), `open` öffentlich lesbar. |
| `entry` | Pflicht. Was man einstellt, siehe unten. |
| `contact` | Knopf unter einem Eintrag: `label` und `hint` für das Textfeld. |
| `proposals` | Bis zu fünf Vorschläge für Gespräche, siehe unten. |

## Einträge (`entry`)

| Feld | Bedeutung |
| --- | --- |
| `one`, `many` | Pflicht. „Buch“ und „Bücher“. |
| `new` | Beschriftung des Knopfs zum Anlegen. |
| `fields` | Pflicht. Bis zu 24 Felder. |
| `title` | Pflicht. Das Feld für die Überschrift, Art `text` mit `required`. |
| `facts` | Bis zu vier Felder für die Zeile darunter. |
| `days` | So lange steht ein Eintrag, 1 bis 365 Tage, sonst 60. |
| `images` | Bis zu so viele Fotos, höchstens 10. Ohne Angabe keine. |
| `status` | Stände wie `["Zu haben", "Verliehen"]`. Der erste gilt anfangs. |

## Felder

| `type` | Eingabe | Filter |
| --- | --- | --- |
| `text` | eine Zeile, `max` Zeichen (bis 200) | nein |
| `long` | mehrere Zeilen, `max` Zeichen (bis 4000) | nein |
| `number` | Zahl mit `unit`, `min` und `max` | höchstens |
| `choice` | eins aus `options` | eins oder mehrere davon |
| `choices` | mehrere aus `options` | eins oder mehrere davon |
| `yesno` | Schalter; mit `required` eine Bestätigung | nur mit Ja |
| `date` | Tag | nein |
| `place` | Postleitzahl oder Ort in DE, AT, CH | Umkreis |

Jedes Feld braucht `id` und `label`. Dazu passen `hint`, `required` und `filter`.
`showIf` blendet ein Feld nur ein, wenn ein früheres so beantwortet ist:

```json
"showIf": { "field": "kosten", "is": [false] }
```

Für `choice` und `choices` stehen in `is` die Möglichkeiten, für `yesno` `true` oder
`false`.

Neue Felder und Möglichkeiten lassen sich später ergänzen. Umbenannte Möglichkeiten
und geänderte `id` von Feldern lassen alte Angaben verschwinden. Ein neues
Pflichtfeld blendet alte Einträge aus, bis ihr Besitzer sie ergänzt.

## Vorschläge

Ein Vorschlag hat `id`, `label`, `icon`, bis zu acht `fields` und die Antworten
`accept` und `decline`. Er erscheint als Knopf im Gespräch. Nur der andere kann ihn
beantworten, einmal.

## Was andere sehen

Den Hinweis vor dem Einschalten schreibt Simul selbst, nicht die Datei: Einträge
lesen alle Mitglieder einer Tafel, bei `open` jeder und der Server. Gespräche sind
Ende-zu-Ende verschlüsselt. Der Text eines Eintrags steht auch im Klartext der
Nachricht, damit andere Matrix-Clients ihn zeigen können.

## Grenzen

Keine eigenen Berechnungen, keine Verbindungen zu fremden Diensten, keine eigenen
Seiten. Wer das braucht, schreibt ein Plugin: `docs/plugins.md`. Der Bereich aus der
Datei ist selbst eines und zeigt den Aufbau mit Ablage, Seiten, Karten und Tests:
`lib/src/plugins/blueprint/` und `test/plugins/blueprint_test.dart`.

## Symbole

`animal`, `art`, `baby`, `bicycle`, `board`, `book`, `camera`, `car`, `clothes`,
`computer`, `event`, `food`, `game`, `garden`, `gift`, `health`, `heart`, `help`,
`hiking`, `home`, `idea`, `key`, `label`, `map`, `money`, `music`, `people`,
`plant`, `school`, `search`, `sport`, `swap`, `theatre`, `tool`, `travel`, `work`.
