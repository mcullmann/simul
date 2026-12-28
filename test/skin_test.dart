import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/theme.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/plugin/area_color.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/skin/backdrop.dart';
import 'package:messenger/src/skin/skin.dart';
import 'package:messenger/src/skin/skin_dialogs.dart';

import 'support/fakes.dart';

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-appearance')));
  await tester.pumpAndSettle();
}

SkinTokens tokens(WidgetTester tester) =>
    tester.element(find.text('Chats').first).skin;

void main() {
  group('Skin-Datei', () {
    test('jeder eingebaute Skin übersteht Schreiben und Lesen', () {
      for (final skin in Skin.builtIn) {
        final json =
            jsonDecode(jsonEncode(skin.toJson())) as Map<String, dynamic>;
        final back = Skin.fromJson(json);
        expect(back.toJson(), skin.toJson(), reason: skin.id);
      }
    });

    test('eine eigene Datei muss nur nennen, was anders sein soll', () {
      final skin = Skin.fromJson({
        'format': 1,
        'id': 'meins',
        'name': 'Meins',
        'bubbleRadius': 4,
        'dark': {'background': '#101010'},
      });

      expect(skin.bubbleRadius, 4);
      expect(skin.dark.background, const Color(0xFF101010));
      expect(skin.dark.text, Skin.klar.dark.text);
      expect(skin.light.background, Skin.klar.light.background);
    });

    test('fehlerhafte Angaben werden mit Grund abgelehnt', () {
      Map<String, dynamic> base() => {
        'format': 1,
        'id': 'meins',
        'name': 'Meins',
      };
      expect(
        () => Skin.fromJson({'id': 'meins', 'name': 'Meins'}),
        throwsFormatException,
      );
      expect(
        () => Skin.fromJson(base()..['format'] = 2),
        throwsFormatException,
      );
      expect(
        () => Skin.fromJson(base()..['id'] = '../oben'),
        throwsFormatException,
      );
      expect(
        () => Skin.fromJson(base()..['accent'] = 'blau'),
        throwsFormatException,
      );
      expect(
        () => Skin.fromJson(base()..['bubbleRadius'] = 400),
        throwsFormatException,
      );
      expect(
        () => Skin.fromJson(base()..['light'] = {'text': 12}),
        throwsFormatException,
      );
    });

    test('eine Datei kann auf jedem eingebauten Skin aufbauen', () {
      Map<String, dynamic> on(String base) => {
        'format': 1,
        'id': 'meins',
        'name': 'Meins',
        'base': base,
      };
      final skin = Skin.fromJson(on('zeichenregen'));
      expect(skin.backdrop, Backdrop.rain);
      expect(skin.brightness, Brightness.dark);
      expect(
        Skin.fromJson(on('zeichenregen')..['backdrop'] = 'none').backdrop,
        Backdrop.none,
      );
      expect(() => Skin.fromJson(on('gibtsnicht')), throwsFormatException);
      expect(
        () => Skin.fromJson(on('klar')..['backdrop'] = 'schnee'),
        throwsFormatException,
      );
    });

    test('das Beispiel der Anleitung lässt sich einlesen', () {
      expect(parseSkin(skinExample).name, 'Nordlicht');
    });

    test('bei kaputtem JSON steht die Zeile dabei', () {
      expect(
        () => parseSkin('{\n"format": 1,\n"id" "x"\n}'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Zeile 3'),
          ),
        ),
      );
    });

    test('Schrift ist auf allen eingebauten Skins lesbar', () {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance() + 0.05;
        final y = b.computeLuminance() + 0.05;
        return x > y ? x / y : y / x;
      }

      for (final skin in Skin.builtIn) {
        for (final mode in Brightness.values) {
          final t = SkinTokens.resolve(skin, AppSettings.defaultAccent, mode);
          final reason = '${skin.id} ${mode.name}';
          expect(
            contrast(t.text, t.background),
            greaterThan(7),
            reason: reason,
          );
          expect(contrast(t.text, t.surface), greaterThan(7), reason: reason);
          expect(
            contrast(t.textMuted, t.surface),
            greaterThan(4.5),
            reason: reason,
          );
          if (t.header case final header?) {
            expect(
              contrast(t.onHeader!, header),
              greaterThan(4.5),
              reason: reason,
            );
          }
        }
      }
    });

    test('ein Skin mit fester Akzentfarbe schlägt die Wahl des Nutzers', () {
      final skin = Skin.fromJson({
        'format': 1,
        'id': 'fest',
        'name': 'Fest',
        'accent': '#FF0000',
      });
      final t = SkinTokens.resolve(
        skin,
        const Color(0xFF00FF00),
        Brightness.light,
      );
      expect(t.accent, const Color(0xFFFF0000));
      expect(t.bubbleOwn, const Color(0xFFFF0000));
      expect(t.onBubbleOwn, readableOn(t.bubbleOwn));
    });

    test('Schrift auf farbigen Flächen hebt sich immer ab', () {
      for (var hue = 0.0; hue < 360; hue += 15) {
        for (var light = 0.0; light <= 1; light += 0.02) {
          final color = HSLColor.fromAHSL(1, hue, 0.42, light).toColor();
          expect(contrast(readableOn(color), color), greaterThan(4.3));
        }
      }
    });

    test('Knöpfe der Bereiche sind hell und dunkel lesbar', () {
      for (final mode in Brightness.values) {
        for (final plugin in builtInPlugins) {
          final color = areaColorFor(mode, plugin.color);
          expect(
            contrast(readableOn(color), color),
            greaterThan(4.5),
            reason: '${plugin.id} ${mode.name}',
          );
        }
      }
    });

    test('das Theme übernimmt die Werte des Skins', () {
      final theme = buildTheme(
        Skin.kante,
        AppSettings.defaultAccent,
        Brightness.dark,
      );
      expect(theme.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(theme.colorScheme.primary, AppSettings.defaultAccent);
      expect(theme.extension<SkinTokens>()!.bubbleRadius, 6);
    });
  });

  group('Einstellungen', () {
    testWidgets('die Akzentfarbe ist einstellbar und bleibt gespeichert', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
      );
      expect(tokens(tester).accent, AppSettings.defaultAccent);

      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('accent-#12A150')));
      await tester.tap(find.byKey(const Key('accent-#12A150')));
      await tester.pumpAndSettle();

      expect(tokens(tester).accent, const Color(0xFF12A150));
      expect(
        Theme.of(tester.element(find.text('Chats').first)).colorScheme.primary,
        const Color(0xFF12A150),
      );
      expect(jsonDecode(app.settings.value!)['accent'], '#12A150');
    });

    testWidgets('ein anderer Skin ändert das Aussehen sofort', (tester) async {
      final app = await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
      );
      expect(tokens(tester).bubbleRadius, Skin.klar.bubbleRadius);

      await openSettings(tester);
      await tester.tap(find.byKey(const Key('skin-kante')));
      await tester.pumpAndSettle();

      expect(tokens(tester).bubbleRadius, Skin.kante.bubbleRadius);
      expect(jsonDecode(app.settings.value!)['skin'], 'kante');
    });

    testWidgets('gespeicherte Einstellungen gelten beim Start', (tester) async {
      await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore(
          '{"skin":"papier","accent":"#E0457B","themeMode":"dark"}',
        ),
      );

      final t = tokens(tester);
      expect(t.accent, const Color(0xFFE0457B));
      expect(t.background, Skin.papier.dark.background);
    });

    testWidgets('eigene Skins sind wählbar, kaputte werden erklärt', (
      tester,
    ) async {
      final own = Skin.fromJson({
        'format': 1,
        'id': 'meins',
        'name': 'Mein Skin',
        'light': {'background': '#FFF0F0'},
        'dark': {'background': '#200000'},
      });
      await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
        userSkins: [
          UserSkinFile('meins.json', skin: own),
          const UserSkinFile('kaputt.json', error: 'Farbe ist ungültig.'),
        ],
      );

      await openSettings(tester);
      expect(find.text('kaputt.json: Farbe ist ungültig.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('skin-meins')));
      await tester.pumpAndSettle();

      expect(
        tokens(tester).background,
        anyOf(const Color(0xFFFFF0F0), const Color(0xFF200000)),
      );
    });

    testWidgets('fehlt der gewählte Skin, gilt der Standard', (tester) async {
      await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"skin":"geloescht"}'),
      );

      expect(tokens(tester).bubbleRadius, Skin.klar.bubbleRadius);
    });

    testWidgets('Zeichenregen ist immer dunkel und lässt Zeichen fallen', (
      tester,
    ) async {
      await pumpApp(
        tester,
        core: FakeCore()
          ..rooms = [room('!a:x', 'Bert')]
          ..messages['!a:x'] = [message('1', 'Hallo zusammen')],
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore(
          '{"skin":"zeichenregen","themeMode":"light"}',
        ),
      );
      await tester.tap(find.text('Bert'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(tokens(tester).background, const Color(0xFF000000));
      expect(find.byType(GlyphRain), findsOneWidget);
      expect(find.text('Hallo zusammen'), findsOneWidget);

      await openSettings(tester);
      expect(find.text('Diesen Skin gibt es nur dunkel.'), findsOneWidget);
    });
  });

  group('Eigene Skins', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('simul-skin-'));
    tearDown(() => dir.deleteSync(recursive: true));

    PickedFile file(String content) {
      final f = File('${dir.path}/nordlicht.json')..writeAsStringSync(content);
      return PickedFile(path: f.path);
    }

    Future<void> press(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('importieren, ersetzen und entfernen', (tester) async {
      final app = await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
      );
      final files = app.files..toPick = [file(skinExample)];
      await openSettings(tester);
      await press(tester, 'skin-import');

      expect(find.text('„Nordlicht“ ist übernommen.'), findsOneWidget);
      expect(find.byKey(const Key('skin-nordlicht')), findsOneWidget);
      expect(tokens(tester).accent, const Color(0xFF3DDC97));
      expect(jsonDecode(app.settings.value!)['skin'], 'nordlicht');

      // Dieselbe id noch einmal: erst fragen, dann ersetzen.
      files.toPick = [file(skinExample.replaceAll('#3DDC97', '#FF8800'))];
      await press(tester, 'skin-import');
      expect(find.text('Skin ersetzen?'), findsOneWidget);
      await press(tester, 'skin-confirm');
      expect(tokens(tester).accent, const Color(0xFFFF8800));

      await press(tester, 'skin-remove');
      await press(tester, 'skin-confirm');
      expect(find.byKey(const Key('skin-nordlicht')), findsNothing);
      expect(jsonDecode(app.settings.value!)['skin'], 'klar');
    });

    testWidgets('fehlerhafte und eingebaute Skins werden abgelehnt', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
      );
      final files = app.files..toPick = [file('kein json')];
      await openSettings(tester);
      await press(tester, 'skin-import');
      expect(find.textContaining('Kein gültiges JSON'), findsOneWidget);

      files.toPick = [file('{"format":1,"id":"papier","name":"Mein Papier"}')];
      await press(tester, 'skin-import');
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(find.textContaining('eingebauten Skin'), findsOneWidget);
    });

    testWidgets('eine gespeicherte Vorlage lässt sich wieder einlesen', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"skin":"nostalgie"}'),
      );
      app.files.saveTarget = '${dir.path}/vorlage.json';
      await openSettings(tester);
      await press(tester, 'skin-export');

      final skin = parseSkin(
        File('${dir.path}/vorlage.json').readAsStringSync(),
      );
      expect(skin.id, 'nostalgie-eigen');
      expect(skin.bevel, isTrue);
    });

    testWidgets('die Anleitung steht in der App', (tester) async {
      await pumpApp(tester, secrets: MemorySecretStore(value: savedAnna));
      await openSettings(tester);
      await press(tester, 'skin-help');
      expect(find.text('Eigenen Skin erstellen'), findsOneWidget);
    });
  });
}
