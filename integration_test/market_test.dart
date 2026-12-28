// Ende-zu-Ende-Test für den Marktplatz: Oberfläche, Rust-Kern und Synapse als
// Wegwerf-Testserver. Läuft nur gegen localhost, nie gegen echte Konten.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

/// Synapse, weil Conduit sein Verzeichnis nicht nach Raumtypen filtert.
final homeserver =
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';

Finder key(String value) => find.byKey(Key(value));

/// Ein Bild mit einem Punkt.
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

class _OnePicture extends SystemFileService {
  const _OnePicture(this.path);

  final String path;

  @override
  Future<List<PickedFile>> pickFiles() async => [
    PickedFile(path: path, width: 1, height: 1),
  ];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Markt eröffnen, Anzeige erneuern, finden und anschreiben', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = 'anna$stamp', bert = 'bert$stamp';
    await registerTestUser(homeserver, anna, 'pw-$stamp');
    await registerTestUser(homeserver, bert, 'pw-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/settings.json')
        .writeAsStringSync('{"areas":[{"id":"market","enabled":true}]}');
    final picture = File('${dir.path}/bild.png')..writeAsBytesSync(_dot);

    Future<void> tapOn(Finder finder, {String? reason}) async {
      await pumpUntil(tester, finder, reason: reason);
      await tester.ensureVisible(finder.first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> tap(String value) => tapOn(key(value), reason: value);

    Future<void> enter(String field, String value) async {
      await tap(field);
      await tester.enterText(key(field), value);
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> login(String name) async {
      await enter('homeserver', homeserver);
      await enter('username', name);
      await enter('password', 'pw-$stamp');
      await tap('login-button');
      await tap('place-market');
    }

    final ad = find.bySemanticsLabel(RegExp('^Regal aus Kiefer'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDirProvider.overrideWith((ref) async => dir),
          secretStoreProvider.overrideWith(
            (ref) async => FileSecretStore(File('${dir.path}/session.json')),
          ),
          systemNotifierProvider.overrideWithValue(SilentNotifier()),
          showAreasProvider.overrideWithValue(true),
          fileServiceProvider.overrideWithValue(_OnePicture(picture.path)),
        ],
        child: const MessengerApp(),
      ),
    );
    await login(anna);
    // Das kürzt die Liste, wenn es auf dem Testserver schon viele Märkte gibt.
    await enter('board-search', 'Markt $stamp');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tap('board-create');
    await enter('board-name', 'Markt $stamp');
    await tap('board-ok');

    await tap('market-new');
    await tap('market-add-picture');
    await enter('market-title', 'Regal aus Kiefer');
    await tap('market-category');
    await tester.tap(find.text('Haus und Garten').last);
    await tester.pump(const Duration(milliseconds: 400));
    await enter('market-price', '25');
    await enter('market-place', '31785');
    await tapOn(find.text('31785 Hameln'));
    await tap('market-publish');

    // Neu einstellen übernimmt das Bild, danach steht die Anzeige einmal da.
    await tapOn(ad, reason: 'Anzeige');
    await tap('market-renew');
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byTooltip('Zurück'));
    await pumpUntil(tester, ad);
    expect(ad, findsOneWidget);

    await tap('place-chats');
    // Der Markt ist kein privater Chat.
    await pumpUntil(tester, key('new-chat'));
    expect(find.text('Markt $stamp'), findsNothing);
    await logoutByMenu(tester);

    await login(bert);
    await enter('board-search', 'Markt $stamp');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tapOn(find.text('Beitreten'));
    // Vor dem ersten öffentlichen Markt steht, was andere sehen.
    await tap('kit-confirm');
    await tapOn(ad, reason: 'Anzeige bei Bert');
    await pumpUntil(
      tester,
      find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
      reason: 'Bild der erneuerten Anzeige',
    );
    await tap('market-offer');
    await enter('market-offer-amount', '20');
    await tap('market-offer-send');
    await pumpUntil(tester, find.text('Vorschlag'), reason: 'Preisvorschlag');
    expect(find.text('20 €'), findsWidgets);
    // Der Bezug steht nur in der verschlüsselten Karte.
    await pumpUntil(tester, find.text('Regal aus Kiefer'), reason: 'Bezug');

    // Auch das Gespräch bleibt im Bereich.
    await tap('place-chats');
    await pumpUntil(tester, key('new-chat'));
    expect(find.text(anna), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
