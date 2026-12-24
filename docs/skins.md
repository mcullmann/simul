# Skins

Das Aussehen der App ist von der Logik getrennt. Die Oberfläche kennt keine
festen Farben oder Rundungen, sie liest alles aus einem Skin
(`lib/src/skin/skin.dart`). Ein Skin ist eine Sammlung von Werten und enthält
keinen Programmcode. Deshalb kann jeder einen eigenen Skin als JSON-Datei
ablegen, ohne die App neu zu bauen.

## Eigenen Skin anlegen

1. In der App `Menü > Einstellungen` öffnen und unter „Skin“ den Skin wählen,
   der der eigenen Idee am nächsten kommt.
2. „Als Vorlage speichern“ schreibt ihn vollständig in eine `.json`-Datei.
   Ist er eingebaut, erhält die Datei eine eigene `id`.
3. Die Datei in einem Texteditor ändern.
4. „Skin importieren“ prüft die Datei, kopiert sie in den Skin-Ordner der App
   und wählt den Skin sofort aus. Fehler werden mit Grund und Zeile gemeldet.
   Gibt es schon einen eigenen Skin mit derselben `id`, fragt die App vor dem
   Ersetzen.

Weitergegeben wird ein Skin als Datei, etwa als Anhang im Chat. Der Ordner für
eigene Skins liegt unter Linux in der Regel in
`~/.local/share/app.simul.client/skins`. Dateien, die von Hand dort abgelegt
werden, erscheinen beim nächsten Öffnen der Einstellungen.

Eine Datei muss nur nennen, was anders sein soll als bei ihrer Grundlage
(`base`). Fehlt `base`, gilt der Standard-Skin „Klar“:

```json
{
  "format": 1,
  "id": "nordlicht",
  "name": "Nordlicht",
  "accent": "#3DDC97",
  "bubbleRadius": 12,
  "dark": {
    "background": "#0B1320",
    "surface": "#0F1A2B",
    "surfaceRaised": "#18263B",
    "bubbleOther": "#18263B"
  }
}
```

## Felder

| Feld | Bedeutung |
| --- | --- |
| `format` | Pflicht. Aufbau der Datei, derzeit `1`. |
| `id` | Pflicht. Kleinbuchstaben, Ziffern, `-`, `_`. Muss einmalig sein. |
| `name` | Pflicht. Anzeigename, bis 40 Zeichen. |
| `base` | Eingebauter Skin als Grundlage: `klar`, `papier`, `kante`, `linie`, `zeichenregen`, `nostalgie`. |
| `accent` | Feste Akzentfarbe. Fehlt sie, gilt die Farbe aus den Einstellungen. |
| `bubbleRadius`, `cardRadius`, `controlRadius` | Rundungen von 0 bis 40. |
| `roundAvatars` | `true` für runde Profilbilder, `false` für abgerundete Quadrate. |
| `compact` | `true` für engere Abstände. |
| `fontFamily` | Name einer Schrift, die auf dem Gerät installiert ist. |
| `brightness` | `light` oder `dark`, wenn der Skin nur eines davon unterstützt. Die Wahl in den Einstellungen ist dann gesperrt. |
| `backdrop` | Hintergrund des Verlaufs: `none` oder `rain` (fallende Zeichen in der Akzentfarbe). Steht still, wenn das System weniger Bewegung verlangt. |
| `bevel` | `true` für Kanten mit Licht und Schatten an Knöpfen, Feldern und Fenstern. |
| `light`, `dark` | Farben für helles und dunkles Erscheinungsbild. |
| `layout` | Aufbau der Oberfläche, siehe unten. |

Farben in `light` und `dark`, jeweils als `#RRGGBB` oder `#AARRGGBB`:

| Farbe | Wofür |
| --- | --- |
| `background` | Chat und Anmeldung |
| `surface` | Chatliste |
| `surfaceRaised` | Eingabefelder, Karten |
| `text`, `textMuted` | Schrift und Nebentext |
| `divider` | Trennlinien |
| `bubbleOwn`, `onBubbleOwn` | Eigene Sprechblase und ihre Schrift (Standard: Akzentfarbe) |
| `bubbleOther`, `onBubbleOther` | Fremde Sprechblase und ihre Schrift |
| `header`, `onHeader` | Kopfzeilen und ihre Schrift (Standard: wie der Hintergrund) |
| `nameOther` | Name des Gegenübers in flachen Nachrichten (Standard: `text`) |
| `danger` | Fehler |

## Sicherheit

Skin-Dateien werden nur gelesen und nie ausgeführt. Dateien über 64 KB und
Dateien mit Fehlern werden nicht geladen. Der Grund steht dann in den
Einstellungen.

## Für Entwickler

- `Skin` (Werte, JSON) und `SkinTokens` (für hell oder dunkel aufgelöst) stehen
  in `lib/src/skin/skin.dart`. Widgets holen die Werte mit `context.skin`.
- `lib/src/app/theme.dart` ist die einzige Stelle, an der Skin-Werte auf
  Material-Bausteine verteilt werden.
- Neue Gestaltungswerte kommen als Feld in `Skin` mit einem Standardwert dazu.
  Alte Skin-Dateien bleiben so lesbar.

## Aufbau

Ein Skin legt nicht nur Farben fest, sondern auch, welche Bausteine wo
erscheinen. Das steht im Abschnitt `layout`. Auch hier genügt es zu nennen,
was anders sein soll:

```json
{
  "format": 1,
  "id": "werkbank",
  "name": "Werkbank",
  "layout": {
    "message": "flat",
    "chatTile": "compact",
    "composer": "bar",
    "listSide": "right",
    "listWidth": 300
  }
}
```

| Feld | Werte | Bedeutung |
| --- | --- | --- |
| `shell` | `split`, `focus` | Rahmen: Chatliste und Chat nebeneinander, oder immer nur eine Seite. |
| `listSide` | `left`, `right` | Seite der Chatliste im breiten Fenster. |
| `listWidth` | 220 bis 520 | Breite der Chatliste. |
| `chatMaxWidth` | 360 bis 4000 | Breiter wird der Verlauf nicht, er steht dann in der Mitte. |
| `chatTile` | `standard`, `compact`, `card` | Eintrag in der Chatliste. |
| `message` | `bubble`, `flat` | Nachrichten als Sprechblasen oder als flache Zeilen mit Namen. |
| `composer` | `pill`, `bar` | Eingabefeld schwebend oder als feste Leiste. |
| `communityBar` | `column`, `tabs` | Leiste zum Wechseln zwischen Chats und Communities: senkrecht am Rand oder oben. Am Rand braucht sie zusätzlich Platz neben `listWidth`. |
| `channel` | `hash`, `detail` | Kanal einer Community als eine Zeile oder mit letzter Nachricht. |

Nennt ein Skin einen Baustein, den die installierte Version nicht kennt, gilt
dafür der Standard. In den Einstellungen unter „Aufbau“ lässt sich jede
Vorgabe des Skins überstimmen.

## Beispiele in der App

„Zeichenregen“ zeigt `backdrop`, eine Schrift mit fester Breite und die
Beschränkung auf dunkel. „Nostalgie 98“ zeigt `bevel`, eigene Kopfzeilen und
flache Nachrichten. Beide Skins verwenden ausschließlich eigene Formen und
Zeichen, keine Logos, Schriften oder Grafiken Dritter.

Der eingebaute Skin „Linie“ zeigt einen anderen Aufbau: flache Nachrichten,
kompakte Chatliste, Eingabefeld als Leiste.

Wer einen Baustein ganz neu bauen will, findet die Anleitung in
`docs/bausteine.md`.
