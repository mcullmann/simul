# Plugins

Ein Plugin ist ein eigener Bereich in Simul mit eigenen Seiten, eigenem Postfach
und eigener Farbe. Es ist erst sichtbar, wenn jemand es einschaltet.

Einfache Bereiche brauchen kein Programm, nur eine Datei:
`docs/bereich-aus-datei.md`.

## Bereiche ruhen in der Testversion

Zurzeit sind alle Bereiche ausgeblendet (`showAreasProvider` in
`lib/src/plugin/registry.dart`). Dann gilt:

- Leiste, Startseite, Menü und Einstellungen nennen sie nicht. „Externe Dienste“
  fehlt ebenso, weil nur Bereiche sie benutzen.
- Einladungen und Gespräche aus Räumen von Bereichen erscheinen nirgends, auch
  nicht als gewöhnliche Chats. Sie melden sich nicht und klingeln nicht.
- Räume, Einstellungen, Erinnerungen, Freigaben und eigene Konten bleiben
  gespeichert. Eigene Konten laufen nicht. Wer sich abmeldet, meldet auch sie ab.

Mit `--dart-define=SIMUL_AREAS=true` bei `flutter run` oder `flutter build` sind
sie wieder da. Dauerhaft genügt `true` als Vorgabe an derselben Stelle.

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

## Eigenes Konto je Bereich

Ohne weiteres Zutun tritt man in einem Bereich mit dem privaten Konto auf. Andere
sehen dort also dieselbe Matrix-ID wie in den privaten Chats. In den Einstellungen
des Bereichs lässt sich stattdessen ein eigenes Konto anmelden. Dann gilt:

- Räume, Gespräche, Zeichen, Meldungen, Anrufe, Name, Bild und Blockierte des
  Bereichs gehören zu diesem Konto. Was es außerhalb des Bereichs hat, zeigt Simul
  nicht.
- Was das private Konto in diesem Bereich begonnen hat, ruht bis zum Abmelden.
- Solange das eigene Konto nicht läuft, scheitert jeder Aufruf aus dem Bereich.
  Simul weicht nie still auf das private aus.

Für ein Plugin ändert sich nichts: `host.me` ist das Konto, das gerade gilt. Wechselt
es, endet das Plugin und startet mit einem neuen Host.

Der Kern wählt das Konto selbst, über den Raum oder den Bereich
(`rust/src/slots.rs`). Neue Aufrufe für Bereiche nehmen dort `for_area` oder
`for_room`, nie das private Konto. Aus Gesprächen eines Bereichs lässt sich nichts
weiterleiten oder für später vormerken.

## Dateien

```
lib/src/plugin/api.dart        Schnittstelle, das Einzige, was ein Plugin sieht
lib/src/plugin/kit/            gemeinsame Bausteine, sehen selbst nur api.dart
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
| Offene Tafel (`BoardAccess.open`) | Anzeigen, die Fremde finden sollen | jeder |
| Verschlüsselte Tafel (`sealed`) | Einträge nur für Mitglieder, beitreten darf jeder | Mitglieder ab ihrem Beitritt |
| Tafel auf Anfrage (`onRequest`) | jeder findet sie und fragt an (`askToJoin`), die Aufsicht entscheidet (`requests`, `answerRequest`) | Mitglieder ab ihrem Beitritt; Name und Text einer Anfrage auch der Server |
| Geschlossene Tafel (`closed`) | feste Gruppen auf Einladung | Mitglieder ab ihrer Einladung |
| Karte auf einer Tafel | ein Eintrag mit eigenen Daten und Bildern | wie die Tafel |
| Gespräch (`startChat`) | Schreiben zu zweit im Postfach des Plugins | beide; `about` auch der Server |
| Gruppe (`createGroup`) | Gespräch für mehrere mit Umfrage, Helferliste, Besprechung und Gruppenkasse (`openTool`, `toolList`) | wer eingeladen ist; `about` auch der Server |
| Mitglieder (`members`) | wer dabei oder eingeladen ist und wer die Aufsicht hat | Mitglieder, Server |
| Anfragen filtern (`filterRequests`) | Anfragen verbergen, die im Bereich niemand erwarten soll, auch in Zahlen und Meldungen | nur dieses Gerät |
| Eigenes Konto (`hasOwnAccount`) | ob andere hier die private Matrix-ID sehen | nur dieses Gerät |
| Kontakte (`contactsOn`) | wie viele private Kontakte auf einer Tafel sind, ohne Namen; nur anzeigen, nie senden | nur dieses Gerät |
| Karte im Gespräch | Preisvorschlag, Terminvorschlag, freigegebene Bilder | beide |
| Aufnahme (`recordSound`, `uploadSound`, `sound`, `PluginNeed.voice`) | Gesprochenes auf einer Karte, höchstens zehn Minuten und 10 MB | wie die Karte; nur in verschlüsselten Räumen |
| Menü einer Nachricht (`messageActions`) | eigener Eintrag wie „Verbessern“, mit dem Text dieser einen Nachricht; nicht bei verschwindenden Nachrichten | nur dieses Gerät |
| Zeichen (`sendSignal`) | Interesse zeigen, bevor es ein Gespräch gibt | Empfänger |
| Anruf (`PluginNeed.calls`) | Simul zeigt den Knopf im Gespräch | beide |
| Ortsliste (`places`) | Umkreissuche ohne Netz: Postleitzahlen in DE, AT, CH | nur dieses Gerät |
| Externer Dienst (`request`) | eigene Aufgaben, Kalender, Fotos, siehe [externe-dienste.md](externe-dienste.md) | der Dienst |
| Erinnerung (`remind`) | Meldung zu fester Uhrzeit; auf Android, iOS und macOS auch bei geschlossener App, unter Linux und Windows, solange Simul läuft, sonst beim nächsten Start | nur dieses Gerät; bei diskreten Bereichen und mit App-Sperre erhält das System nur das Wort „Erinnerung“ |
| Datei (`pickFile`, `saveFile`) | einlesen und weitergeben, etwa `.ics` | nur dieses Gerät |
| Karte und Telefon (`openMap`, `dial`) | auf Tippen eine andere App öffnen | deren Anbieter |
| Ablage (`read`, `write`) | Suchprofil, Gemerktes, Übersprungenes | nur dieses Gerät |

Den Namen einer Gruppe liest der Server. Gibt er etwas preis, etwa ein Thema, erhält
die Gruppe einen allgemeinen Namen. `chatTitle` liefert den eigentlichen Titel aus
verschlüsselten Karten; Simul zeigt ihn in der Liste und im Kopf des Gesprächs.
Systemmeldungen nennen weiterhin den Namen der Gruppe.

In geschlossene Tafeln und in Tafeln auf Anfrage lädt nur die Aufsicht ein;
durchgesetzt wird es vom Server.

Aufnahmen beginnt und beendet Simul selbst, das Plugin erhält nur das Ergebnis.
`audience` nennt vor der Aufnahme, wer sie hören wird. Das Mikrofon läuft nur nach
einem Tippen und endet bei Sperre, Anruf und im Hintergrund; die Datei auf dem Gerät
wird sofort entfernt. `uploadSound` scheitert in unverschlüsselten Räumen, und
unverschlüsselte Quellen spielt `sound` nicht ab. `PluginSound.of` begrenzt die
Angaben der Gegenseite zu Dauer und Verlauf.

Bilder (`pickImages`) kommen vom Gerät oder aus einem verbundenen Immich. Sie sind
JPEG, PNG oder WebP bis 20 MB. Aufnahmeort und andere Angaben entfernt
Simul vor dem Senden, in Gesprächen eines Bereichs auch aus Videos (MP4 und
QuickTime). Eine eigene Ortsspur, wie manche Actionkameras sie neben Bild und Ton
aufzeichnen, bleibt dabei erhalten.

## Leben eines Plugins

`start` läuft, sobald jemand angemeldet und der Bereich eingeschaltet ist, auch
wenn er nicht offen ist; `stop` beim Ausschalten und Abmelden. Dazwischen ist der
`PluginHost` immer dasselbe Objekt, eigene Abonnements gehören also dorthin. Mit
`notify` meldet sich ein Plugin selbst.

## Wo ein Plugin erscheint

- Leiste: Start, Chats und die eingeschalteten Bereiche. Die ersten vier bekommen
  von selbst einen Knopf, für jeden Bereich lässt sich das ändern.
- Startseite: eine Kachel (`buildTile`) oder, ab dem fünften Bereich, ein Symbol.
  Diskrete Bereiche zeigen dort nur ihren Namen und `tagline`.
- Übersicht „Bereiche“: geordnet nach `group`.

## Darstellung

Die Darstellung kommt aus `context.skin`. Dessen Akzentfarbe ist im Bereich die
Farbe des Plugins. Feste Farben nur, wo sie etwas bedeuten.

Seiten müssen ab 340 Pixeln Breite funktionieren und auf breiten Fenstern den Platz
nutzen. Titel, Wechsel zwischen den Seiten, Postfach, Gesprächsansicht und
Meldungen stellt Simul; ein Plugin baut nur den Inhalt darunter.

Daten aus Karten und Zeichen stammen von Fremden: jede Angabe prüfen, unbekannte
übergehen, nie einen Absturz daraus machen. Neue Felder später nur ergänzen, nie
umdeuten.

## Grenzen

- Andere sehen die Matrix-ID des Kontos, mit dem man im Bereich ist. Auch zwei
  Konten auf demselben Server kann dessen Betreiber über die IP-Adresse
  zusammenbringen.
- Was auf einer Tafel stand, kann jemand kopiert haben. Löschen entfernt es vom
  Server, nicht aus fremden Kopien.
- Bei verschlüsselten Tafeln sehen Server und Mitglieder, wer Mitglied ist.
- Der Server sieht den Raumtyp, also dass ein Konto einen Bereich nutzt und mit
  wem es darin schreibt. Inhalte von Gesprächen sieht er nicht.
- Zeichen erreichen nur Geräte, die beim Senden angemeldet waren.
