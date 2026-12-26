import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/emoji/emoji_text.dart';
import 'package:messenger/src/emoji/emojis.dart';

import 'support/fakes.dart';

/// Die Teile des Textes, die in der Emoji-Schrift stehen.
List<String> emojisIn(String text) => [
  for (final span in emojiSpan(text).children ?? const <InlineSpan>[])
    if (span.style?.fontFamily == emojiFont) (span as TextSpan).text!,
];

void main() {
  const roomId = '!bert:matrix.test';
  Finder key(String value) => find.byKey(Key(value));

  group('Emojis erkennen', () {
    test('auch solche, die Textschriften schwarz-weiß zeigen', () {
      expect(emojisIn('a ❤️ b ❤ c 😂😮 ☺️'), ['❤️', '❤', '😂', '😮', '☺️']);
    });

    test('zusammengesetzte bleiben ganz', () {
      const all = [
        '👨‍👩‍👧',
        '🇩🇪',
        '👍🏽',
        '1️⃣',
        '🏴󠁧󠁢󠁥󠁮󠁧󠁿',
        '❤️‍🔥',
      ];
      expect(emojisIn(all.join()), all);
    });

    test('Ziffern, Zeichen und ausdrücklicher Text bleiben Text', () {
      expect(emojisIn('12 # © ™ ✔︎ äöü €'), isEmpty);
    });

    test('jedes Emoji der Auswahl, mit jedem Hautton', () {
      for (final e in emojiGroups.expand((g) => g.emojis)) {
        for (var tone = 0; tone <= 5; tone++) {
          expect(emojisIn(e.withTone(tone)), [e.withTone(tone)]);
        }
      }
    });

    test('nichts geht verloren', () {
      const text = 'Hallo ❤️ du 👩🏽‍💻, 3 Uhr?';
      expect(emojiSpan(text).toPlainText(), text);
    });

    test('nur Emojis', () {
      expect(emojiOnlyCount('😂 ❤️'), 2);
      expect(emojiOnlyCount('😂 ja'), 0);
      expect(emojiOnlyCount('12'), 0);
    });
  });

  test('Suche auf Deutsch, Treffer am Wortanfang zuerst', () {
    expect(searchEmojis('pizza').first.text, '🍕');
    expect(searchEmojis('rotes herz').first.text, '❤️');
    expect(searchEmojis('gibtsnicht'), isEmpty);
    expect(emojiGroups.expand((g) => g.emojis).length, greaterThan(1800));
  });

  Future<FakeCore> open(
    WidgetTester tester, {
    MemorySettingsStore? settings,
  }) async {
    final core = FakeCore()
      ..rooms = [room(roomId, 'Bert')]
      ..messages[roomId] = [message('1', 'Hallo')];
    await pumpApp(
      tester,
      core: core,
      secrets: MemorySecretStore(value: savedAnna),
      settings: settings,
    );
    await tester.tap(key('room-$roomId'));
    await tester.pumpAndSettle();
    return core;
  }

  testWidgets('mehrere Emojis an der Schreibmarke einfügen', (tester) async {
    await open(tester);
    await tester.enterText(key('message-input'), 'ab');
    final field = tester.widget<TextField>(key('message-input'));
    field.controller!.selection = const TextSelection.collapsed(offset: 1);
    await tester.tap(key('emoji-button'));
    await tester.pumpAndSettle();
    await tester.enterText(key('emoji-search'), 'pizza');
    await tester.pumpAndSettle();
    await tester.tap(key('emoji-🍕'));
    await tester.tap(key('emoji-🍕'));
    await tester.pumpAndSettle();
    expect(field.controller!.text, 'a🍕🍕b');
  });

  testWidgets('mit jedem Emoji reagieren, Hautton und Zuletzt benutzt', (
    tester,
  ) async {
    final store = MemorySettingsStore('{"emojiTone":3}');
    final core = await open(tester, settings: store);
    Future<void> menu() async {
      await tester.longPress(find.text('Hallo'));
      await tester.pumpAndSettle();
      await tester.tap(key('more-reactions'));
      await tester.pumpAndSettle();
    }

    await menu();
    await tester.enterText(key('emoji-search'), 'winkende hand');
    await tester.pumpAndSettle();
    await tester.tap(key('emoji-👋🏽'));
    await tester.pumpAndSettle();
    expect(key('emoji-picker'), findsNothing);
    expect(core.messages[roomId]!.single.reactions.single.key, '👋🏽');

    await menu();
    expect(find.text('Zuletzt benutzt'), findsOneWidget);
    expect(key('emoji-👋🏽'), findsWidgets);
    await tester.tap(key('emoji-group-Flaggen'));
    await tester.pumpAndSettle();
    expect(
      key('emoji-🇩🇪').evaluate().isNotEmpty ||
          key('emoji-🏁').evaluate().isNotEmpty,
      isTrue,
    );
  });

  test('Apple nimmt die eigene Schrift', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(emojiFont, 'Apple Color Emoji');
    debugDefaultTargetPlatformOverride = null;
  });
}
