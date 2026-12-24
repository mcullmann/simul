# Plugins

Ein Plugin ist ein eigener Bereich in Simul mit eigenen Seiten, eigenem Postfach
und eigener Farbe. Es ist erst sichtbar, wenn jemand es einschaltet.

## Grundsatz: Bereiche vermischen sich nicht

- Ein Plugin kennt nur `lib/src/plugin/api.dart`. Private Chats, Kontakte und
  andere Plugins kommen dort nicht vor. `test/plugin_boundary_test.dart` lässt
  keinen anderen Import zu.
- Gespräche eines Plugins tragen den Raumtyp `app.simul.area.<id>.chat` und stehen
  nur in dessen Postfach: nicht in der Chatliste, nicht in der Suche, nicht beim
  Weiterleiten.
- Was ein Plugin darf, nennt es in `needs`. Simul zeigt es vor dem Einschalten und
  lehnt alles andere ab.
- Mit `discreet` nennen Meldungen und Startseite weder Namen noch Inhalte.

## Dateien

```
lib/src/plugin/api.dart        Schnittstelle, das Einzige, was ein Plugin sieht
lib/src/plugin/registry.dart   Verzeichnis der Plugins
lib/src/plugins/<id>/          ein Plugin
test/plugins/<id>_test.dart    seine Tests
```

## Ein Plugin in drei Schritten

1. `lib/src/plugins/<id>/<id>_plugin.dart` mit einer Klasse, die `SimulPlugin`
   erweitert:

   ```dart
   import 'package:material_ui/material_ui.dart';
   import '../../plugin/api.dart';

   class HelloPlugin extends SimulPlugin {
     const HelloPlugin();

     @override
     String get id => 'hello';
     @override
     String get name => 'Hallo';
     @override
     String get tagline => 'Zeigt, wie ein Plugin aussieht.';
     @override
     String get privacyNote => 'Sendet nichts.';
     @override
     IconData get icon => Icons.waving_hand_outlined;
     @override
     Color get color => const Color(0xFF12A150);
     @override
     Set<PluginNeed> get needs => const {};
     @override
     List<PluginSection> get sections => [
       PluginSection(
         id: 'home',
         label: 'Start',
         icon: Icons.home_outlined,
         build: (context, host) => Center(child: Text('Hallo ${host.me.name}')),
       ),
     ];
   }
   ```

2. Eintragen in `lib/src/plugin/registry.dart`.
3. Testen mit `FakePluginHost` aus `test/support/fake_plugin_host.dart`, ohne
   Server und ohne den Rest der App.

## Bausteine

| Baustein | Wofür | Wer es lesen kann |
| --- | --- | --- |
| Tafel (`boards`) | Anzeigen und Profile, die Fremde finden sollen | jeder |
| Karte auf einer Tafel | ein Eintrag mit eigenen Daten und Bildern | jeder |
| Gespräch (`startChat`) | Schreiben zu zweit im Postfach des Plugins | beide; `about` auch der Server |
| Karte im Gespräch | Preisvorschlag, Terminvorschlag, freigegebene Bilder | beide |
| Zeichen (`sendSignal`) | Interesse zeigen, bevor es ein Gespräch gibt | Empfänger |
| Ablage (`read`, `write`) | Suchprofil, Gemerktes, Übersprungenes | nur dieses Gerät |

Die Darstellung kommt aus `context.skin`. Dessen Akzentfarbe ist im Bereich die
Farbe des Plugins. Feste Farben nur, wo sie etwas bedeuten.

Seiten müssen ab 340 Pixeln Breite funktionieren und auf breiten Fenstern den Platz
nutzen. Titel, Wechsel zwischen den Seiten, Postfach, Gesprächsansicht und
Meldungen stellt Simul; ein Plugin baut nur den Inhalt darunter.

Daten aus Karten und Zeichen stammen von Fremden: jede Angabe prüfen, unbekannte
übergehen, nie einen Absturz daraus machen. Neue Felder später nur ergänzen, nie
umdeuten.

## Grenzen

- Andere sehen die Matrix-ID des Kontos, mit dem man im Bereich ist.
- Was auf einer Tafel stand, kann jemand kopiert haben. Löschen entfernt es vom
  Server, nicht aus fremden Kopien.
- Der Server sieht den Raumtyp, also dass ein Konto einen Bereich nutzt und mit
  wem es darin schreibt. Inhalte von Gesprächen sieht er nicht.
- Zeichen erreichen nur Geräte, die beim Senden angemeldet waren.
