import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/theme.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/skin/skin.dart';

import 'support/fakes.dart';

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-button')));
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
      expect(t.onBubbleOwn, const Color(0xFFFFFFFF));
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
  });
}
