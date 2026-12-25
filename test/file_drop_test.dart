import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

Future<TestApp> openChat(WidgetTester tester) async {
  final app = await pumpApp(
    tester,
    core: FakeCore()..rooms = [room(bertRoom, 'Bert')],
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tester.tap(find.byKey(const Key('room-$bertRoom')));
  await tester.pumpAndSettle();
  return app;
}

/// Meldet, was `desktop_drop` unter Linux meldet.
Future<void> drag(WidgetTester tester, String method, Object? arguments) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'desktop_drop',
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );
  await tester.pumpAndSettle();
}

Future<void> drop(WidgetTester tester, List<String> uris) =>
    drag(tester, 'performOperation_linux', [
      uris.join('\n'),
      <double>[500, 300],
    ]);

Future<void> paste(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('message-input')));
  await tester.pump();
  final mac = defaultTargetPlatform == TargetPlatform.macOS;
  final modifier = mac
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('hineingezogene Dateien gehen nach Rückfrage hinaus', (
    tester,
  ) async {
    final app = await openChat(tester);
    await drag(tester, 'updated', <double>[500, 300]);
    expect(find.byKey(const Key('drop-hint')), findsOneWidget);
    await drag(tester, 'exited', null);
    expect(find.byKey(const Key('drop-hint')), findsNothing);

    await drop(tester, ['file:///tmp/Plan%20A.pdf', 'file:///tmp/film.mp4']);
    expect(find.text('2 Dateien senden?'), findsOneWidget);
    expect(find.text('Plan A.pdf'), findsOneWidget);
    expect(app.core.sentFiles, isEmpty, reason: 'nicht ungefragt');

    await tester.enterText(
      find.byKey(const Key('send-files-caption')),
      ' Für morgen ',
    );
    await tester.tap(find.byKey(const Key('send-files')));
    await tester.pumpAndSettle();
    expect(
      [for (final (file, caption) in app.core.sentMedia) (file.path, caption)],
      [('/tmp/Plan A.pdf', 'Für morgen'), ('/tmp/film.mp4', null)],
    );
  }, variant: desktop);

  testWidgets('abgebrochen wird nichts gesendet, Ordner gehen nicht', (
    tester,
  ) async {
    final app = await openChat(tester);
    await drop(tester, ['file:///tmp/a.txt']);
    // Unter dem offenen Dialog landet nichts.
    await drop(tester, ['file:///tmp/b.txt']);
    expect(find.text('b.txt'), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(app.core.sentFiles, isEmpty);

    await drop(tester, ['file:///tmp/ordner/']);
    expect(find.textContaining('nur einzelne Dateien'), findsOneWidget);
  }, variant: desktop);

  testWidgets('am Handy gibt es keine Ablagefläche', (tester) async {
    await openChat(tester);
    await drag(tester, 'updated', <double>[500, 300]);
    expect(find.byKey(const Key('drop-hint')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('ein eingefügtes Bild wird gesendet und dann aufgeräumt', (
    tester,
  ) async {
    final app = await openChat(tester);
    const image = PickedFile(
      path: '/tmp/x/Bild.png',
      width: 4,
      height: 3,
      temporary: true,
    );
    app.files.clipboard = [image];
    await paste(tester);
    expect(find.text('Datei senden?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('send-files')));
    await tester.pumpAndSettle();
    expect(app.core.sentFiles, [(bertRoom, '/tmp/x/Bild.png', 4, 3)]);
    expect(app.core.sentMedia.single.$2, isNull);
    expect(app.files.discarded, [image]);
  }, variant: desktop);

  testWidgets('Text landet beim Einfügen wie immer im Feld', (tester) async {
    final app = await openChat(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'schöne '} : null,
    );
    final field = find.byKey(const Key('message-input'));
    await tester.enterText(field, 'Hallo Welt');
    final controller = tester.widget<TextField>(field).controller!;
    controller.selection = const TextSelection.collapsed(offset: 6);
    await tester.pump();
    await paste(tester);
    expect(controller.text, contains('schöne '));
    expect(controller.text.length, 'Hallo schöne Welt'.length);
    expect(app.core.sentFiles, isEmpty);
  }, variant: desktop);
}
