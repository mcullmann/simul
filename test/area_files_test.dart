import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/plugin/area_files.dart';
import 'package:messenger/src/plugins/blueprint/example.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

Finder key(String value) => find.byKey(Key(value));

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

String note(WidgetTester tester) =>
    tester.widget<Text>(key('area-file-note')).data!;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('area-files-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<TestApp> open(WidgetTester tester, {ExamplePlugin? plugin}) async {
    tester.view
      ..physicalSize = const Size(1000, 1100)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = await pumpApp(
      tester,
      secrets: MemorySecretStore(value: savedAnna),
      settings: MemorySettingsStore(
        '{"areas":[{"id":"brett","enabled":true}]}',
      ),
      plugins: [plugin ?? ExamplePlugin()],
    );
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    return app;
  }

  Future<void> import(WidgetTester tester, TestApp app, String text) async {
    final file = File('${dir.path}/bereich.json')..writeAsStringSync(text);
    app.files.toPick = [PickedFile(path: file.path)];
    await tap(tester, 'area-import');
  }

  String changed(String name) =>
      jsonEncode({...exampleBlueprint, 'name': name});

  testWidgets('Aufnehmen, einschalten, ersetzen und entfernen', (tester) async {
    final plugin = ExamplePlugin();
    final app = await open(tester, plugin: plugin);
    await import(tester, app, jsonEncode(exampleBlueprint));
    expect(note(tester), contains('„Leihkiste“ ist da'));
    await tap(tester, 'area-switch-x-leihkiste');
    expect(
      find.textContaining('stammt aus einer Datei von Simul'),
      findsOneWidget,
    );
    await tap(tester, 'area-enable');
    expect(key('place-x-leihkiste'), findsOneWidget);

    await import(tester, app, jsonEncode(exampleBlueprint));
    expect(note(tester), contains('schon da'));
    await import(tester, app, changed('Ausleihe'));
    await tester.tap(find.text('Ersetzen'));
    await tester.pumpAndSettle();
    expect(find.text('Leihkiste'), findsNothing);
    expect(find.text('Ausleihe'), findsWidgets);

    await tap(tester, 'area-file-x-leihkiste.json');
    await tap(tester, 'area-file-remove');
    await tester.tap(find.text('Entfernen').last);
    await tester.pumpAndSettle();
    expect(key('place-x-leihkiste'), findsNothing);
    expect(key('area-row-x-leihkiste'), findsNothing);
    // Andere Bereiche liefen die ganze Zeit weiter.
    expect(plugin.log, ['start']);
  });

  testWidgets('Fehler stehen mit Grund da, und nichts wird übernommen', (
    tester,
  ) async {
    final app = await open(tester);
    await import(tester, app, '{\n"format": 1,\n');
    expect(note(tester), contains('Zeile 3'));
    await import(tester, app, jsonEncode({...exampleBlueprint, 'farbe': 1}));
    expect(note(tester), contains('„farbe“'));
    expect(key('area-row-x-leihkiste'), findsNothing);
  });

  testWidgets('Die Vorlage lässt sich speichern und wieder aufnehmen', (
    tester,
  ) async {
    final app = await open(tester);
    app.files.saveTarget = '${dir.path}/vorlage.json';
    await tap(tester, 'area-template');
    final text = File('${dir.path}/vorlage.json').readAsStringSync();
    expect(parseBlueprint(text).id, 'x-leihkiste');
    expect(app.files.suggested, ['x-leihkiste.json']);
    await import(tester, app, text);
    await tap(tester, 'area-file-x-leihkiste.json');
    await tap(tester, 'area-file-share');
    expect(File('${dir.path}/vorlage.json').readAsStringSync(), text);
  });
}
