# Bausteine der Oberfläche

Die Oberfläche lässt sich auf drei Ebenen anpassen (SPEC 6.1):

1. **Werte:** Farben, Rundungen, Schrift. Reine Daten im Skin (`docs/skins.md`).
2. **Aufbau:** Welche Variante eines Bausteins wo erscheint. Ebenfalls reine
   Daten, im Abschnitt `layout` des Skins oder in den Einstellungen.
3. **Bausteine:** Programmcode. Jeder sichtbare Teil hat eine feste
   Schnittstelle und wird über ein Verzeichnis nachgeschlagen.

Dieses Dokument beschreibt die dritte Ebene.

## Wo was liegt

| Datei | Inhalt |
| --- | --- |
| `lib/src/ui/parts.dart` | Schnittstellen: welche Daten und Rückrufe ein Baustein bekommt, welche Schlüssel er setzen muss. |
| `lib/src/ui/modules.dart` | Das Verzeichnis `UiModules` und `uiModulesProvider`. |
| `lib/src/ui/shells.dart` | Rahmen: `split`, `focus`. |
| `lib/src/ui/chat_tiles.dart` | Eintrag der Chatliste: `standard`, `compact`, `card`. |
| `lib/src/ui/message_frames.dart` | Form einer Nachricht: `bubble`, `flat`. |
| `lib/src/ui/composers.dart` | Eingabefeld samt laufender Sprachaufnahme: `pill`, `bar`. |
| `lib/src/ui/community_bars.dart` | Leiste für Chats und Communities: `column`, `tabs`. |
| `lib/src/ui/channel_tiles.dart` | Kanal einer Community: `hash`, `detail`. |
| `lib/src/skin/layout.dart` | `SkinLayout`: der Aufbau als Daten. |

## Regeln

- Ein Baustein bekommt nur Daten und Rückrufe. Er greift nie auf den Kern,
  die Sitzung oder das Netz zu.
- Farben, Rundungen und Abstände kommen aus `context.skin`, nie als feste
  Werte.
- Die in `parts.dart` genannten Schlüssel gehören zur Schnittstelle. Tests
  und Bedienhilfen finden die Teile darüber.
- Seiten (`chat_page.dart`, `chat_list_page.dart`, `community_page.dart`,
  `home_shell.dart`) setzen Bausteine zusammen und enthalten kein eigenes
  Aussehen für diese Teile.

## Eine neue Variante

1. Eine Funktion mit der Signatur des Platzes schreiben, zum Beispiel für die
   Chatliste:

   ```dart
   Widget buildMyChatTile(BuildContext context, ChatTileData data) => ...;
   ```

2. Sie in `UiModules.standard` eintragen:

   ```dart
   chatTiles: {
     ...
     'mine': UiModule(label: 'Meine', build: buildMyChatTile),
   },
   ```

3. Fertig. Die Variante ist im Skin über `"layout": {"chatTile": "mine"}` und
   in den Einstellungen wählbar. `test/modules_test.dart` prüft automatisch
   jede eingetragene Variante gegen die Schnittstelle ihres Platzes.

Wer die App einbettet, kann stattdessen `uiModulesProvider` überschreiben und
mit `UiModules.standard.copyWith(...)` eigene Varianten ergänzen, ohne den
Code der App zu ändern.

## Noch nicht als Baustein

Anmeldung, Einstellungen, Anrufleiste und Kopfzeile des Chats sind noch feste
Teile. Sie folgen demselben Muster, sobald es dafür eine zweite Variante gibt.
