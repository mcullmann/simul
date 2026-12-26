import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/support/diary.dart';
import 'package:messenger/src/plugins/support/own_store.dart';
import 'package:messenger/src/plugins/support/plan.dart';
import 'package:messenger/src/plugins/support/support_plugin.dart';

import '../../support/fake_plugin_host.dart';
import '../../support/people.dart';
import '../../support/shots.dart';

const _plugin = SupportPlugin();

FakePluginHost _host() => FakePluginHost(me: anna)..clock = DateTime.now;

/// Vier Wochen Einträge, mit Lücken.
Future<void> _fill(FakePluginHost host) async {
  final store = OwnStore.of(host);
  await store.setMarks([suggestedMarks[0], suggestedMarks[1]]);
  final now = DateTime.now();
  for (var i = 0; i < 28; i++) {
    if (i % 9 == 4) continue;
    await store.save(
      DiaryEntry(
        id: 'e$i',
        at: DateTime(now.year, now.month, now.day - i, 0, 30),
        mood: Mood.values[(i * 7 + 2) % 5],
        text: i == 0 ? 'Lange geschlafen, dann mit dem Hund am Fluss.' : '',
        values: {'sleep': 5 + (i * 3 % 7) / 2, 'pain': (i * 5 % 8).toDouble()},
      ),
    );
  }
  await store.setPlan(
    const Plan({
      PlanPart.signs: [PlanLine('Ich schlafe kaum und sage alles ab')],
      PlanPart.people: [PlanLine('Mira', '0151 0000000')],
    }),
  );
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('Ein Eintrag gelingt mit zwei Antippen und ohne Text', (
    tester,
  ) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    expect(find.textContaining('nur auf diesem Gerät'), findsOneWidget);
    await takeShot(tester, 'own-empty');
    await tapKey(tester, 'mood-good');
    await tapKey(tester, 'form-save');
    final entry = OwnStore.of(host).entries.single;
    expect(entry.mood, Mood.good);
    expect(host.cardsIn, isEmpty);
    expect(host.stored.keys, isNot(contains('diary.months')));
  });

  testWidgets('Zurück ohne Speichern verliert nichts', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'mood-bad');
    await typeInto(tester, 'diary-text', 'Mitten im Satz');
    await tester.pageBack();
    await tester.pumpAndSettle();
    OwnStore.close(host);
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'own-draft-open');
    expect(find.text('Mitten im Satz'), findsOneWidget);
    await tapKey(tester, 'form-save');
    final store = OwnStore.of(host);
    expect(store.entries.single.text, 'Mitten im Satz');
    expect(store.entries.single.mood, Mood.bad);
    expect(store.unsaved, isNull);
    expect(host.personal.keys, isNot(contains('drafts')));
  });

  testWidgets('Der Regler sagt, wenn nichts angegeben ist', (tester) async {
    final host = _host();
    await OwnStore.of(host).setMarks([suggestedMarks[1]]);
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'mood-mixed');
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.semanticFormatterCallback!(0), 'Schmerz nicht angegeben');
    expect(slider.semanticFormatterCallback!(4), 'Schmerz 4');
  });

  testWidgets('Mitnehmen geht als Datei, mit Hinweis und ohne Texte', (
    tester,
  ) async {
    final host = _host();
    await tester.runAsync(() => _fill(host));
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'own-report');
    await takeShot(tester, 'own-report');
    await tapKey(tester, 'report-save');
    expect(find.textContaining('nicht verschlüsselt'), findsOneWidget);
    await tapKey(tester, 'kit-confirm');
    final (name, bytes) = host.savedFiles.single;
    expect(name, 'aufzeichnungen.txt');
    expect(utf8.decode(bytes), contains('Schmerz:'));
    expect(utf8.decode(bytes), isNot(contains('Hund')));
    await tapKey(tester, 'report-table-true');
    await tapKey(tester, 'report-copy');
    await tapKey(tester, 'kit-confirm');
    expect(host.copied.single, startsWith('Datum;Uhrzeit'));
  });

  testWidgets('Geht vertrauliches Kopieren nicht, wird nichts kopiert', (
    tester,
  ) async {
    final host = _host()..canCopy = false;
    await tester.runAsync(() => _fill(host));
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'own-plan');
    await tapKey(tester, 'plan-more');
    await tapKey(tester, 'plan-copy');
    await tapKey(tester, 'kit-confirm');
    expect(host.copied, isEmpty);
    expect(find.textContaining('Kopieren ging nicht'), findsOneWidget);
  });

  testWidgets('Nummern im Plan und in der Hilfe rufen an', (tester) async {
    final host = _host();
    await tester.runAsync(() => _fill(host));
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'own-plan');
    await tester.ensureVisible(find.text('0151 0000000'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0151 0000000'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await showPlugin(tester, _plugin, host, section: 'help');
    await tapKey(tester, 'country-de');
    await tapKey(tester, 'phone-0800 1110111');
    expect(host.dialled, ['0151 0000000', '0800 1110111']);
    await tapKey(tester, 'help-quit');
    expect(host.leftArea, 1);
  });

  testWidgets('Sicherung speichern und zurückholen', (tester) async {
    final host = _host();
    await tester.runAsync(() => _fill(host));
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'own-backup');
    await tapKey(tester, 'kit-confirm');
    final fresh = _host()
      ..file = PluginFile(
        'fuer-dich.json',
        Uint8List.fromList(host.savedFiles.single.$2),
      );
    await showPlugin(tester, _plugin, fresh);
    await tapKey(tester, 'own-restore');
    expect(
      OwnStore.of(fresh).entries,
      hasLength(OwnStore.of(host).entries.length),
    );
    fresh.file = PluginFile('x.json', utf8.encode('kein json'));
    await tapKey(tester, 'own-restore');
    expect(find.text('Die Datei ließ sich nicht lesen.'), findsOneWidget);
  });

  for (final (width, brightness, scale) in [
    (340.0, Brightness.light, 1.0),
    (340.0, Brightness.dark, 1.0),
    (340.0, Brightness.light, 2.0),
    (1200.0, Brightness.light, 1.0),
    (1200.0, Brightness.dark, 1.0),
  ]) {
    final name = '${width.toInt()}-${brightness.name}-${scale.toInt()}';
    testWidgets('Für dich passt: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final host = _host();
      await tester.runAsync(() => _fill(host));
      Future<void> open([String section = 'own']) => showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: Size(width, 844),
        brightness: brightness,
      );
      for (final (key, shot) in [
        ('own-plan', 'plan'),
        ('own-history', 'history'),
        ('own-report', 'report'),
        ('mood-good', 'entry'),
      ]) {
        // Von vorn, sonst bleibt die Liste, wohin sie gerollt war.
        await tester.pumpWidget(const SizedBox());
        await open();
        if (shot == 'plan') await takeShot(tester, 'o-own-$name');
        await tapKey(tester, key);
        await takeShot(tester, 'o-$shot-$name');
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox());
      await open('help');
      await takeShot(tester, 'o-help-$name');
      await tester.scrollUntilVisible(
        find.byKey(const Key('help-breathe')),
        400,
        maxScrolls: 100,
        scrollable: find.byType(Scrollable).first,
      );
      await tapKey(tester, 'help-breathe');
      await takeShot(tester, 'o-breathe-$name');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'help-senses');
      await takeShot(tester, 'o-senses-$name');
    });
  }
}
