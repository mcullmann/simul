import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/blueprint/blueprint.dart';
import 'package:messenger/src/plugins/blueprint/blueprint_plugin.dart';
import 'package:messenger/src/plugins/blueprint/example.dart';
import 'package:messenger/src/plugins/blueprint/store.dart';
import 'package:messenger/src/plugins/blueprint/values.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

/// Die Vorlage als veränderbare Kopie, so wie sie aus einer Datei käme.
Map<String, dynamic> example() =>
    jsonDecode(jsonEncode(exampleBlueprint)) as Map<String, dynamic>;

Map<String, dynamic> _field(Map<String, dynamic> json, String id) =>
    ((json['entry'] as Map)['fields'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((f) => f['id'] == id);

final _blueprint = Blueprint.fromJson(example());

const _hameln = {
  'postcode': '31785',
  'name': 'Hameln',
  'country': 'DE',
  'lat': 52.1,
  'lon': 9.36,
};
const _munich = {
  'postcode': '80331',
  'name': 'München',
  'country': 'DE',
  'lat': 48.14,
  'lon': 11.57,
};

PluginCard _thing(
  String name, {
  Map<String, dynamic> values = const {},
  int status = 0,
  PluginUser sender = bert,
}) => testCard(
  entryKind,
  {
    'values': {'was': name, 'art': 'Werkzeug', 'ort': _hameln, ...values},
    'status': status,
  },
  key: name.toLowerCase(),
  sender: sender,
);

FakePluginHost _host() => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..joined.add(testBoard())
  ..addCard(_thing('Bohrmaschine', values: {'pfand': 20}))
  ..addCard(
    _thing(
      'Häcksler',
      values: {'art': 'Garten', 'kosten': true, 'ort': _munich},
      status: 1,
      sender: cem,
    ),
  );

void main() {
  setUpAll(loadShotFonts);

  group('Die Datei', () {
    test('Die Vorlage ist gültig und nutzt jede Art von Feld', () {
      expect(_blueprint.name, 'Leihkiste');
      expect(
        {for (final f in _blueprint.fields) f.type},
        {...FieldType.values},
      );
    });

    test('Beispiel und Symbole der Anleitung stimmen', () {
      final guide = File('docs/bereich-aus-datei.md').readAsStringSync();
      final json = RegExp(
        r'```json\n(\{.*?\n\})\n```',
        dotAll: true,
      ).firstMatch(guide)![1]!;
      final small = Blueprint.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      expect(small.name, 'Bücherregal');
      expect(small.access, isNotEmpty);
      for (final icon in blueprintIcons.keys) {
        expect(guide, contains('`$icon`'));
      }
    });

    void refuses(
      String what,
      void Function(Map<String, dynamic> json) change,
      String reason,
    ) => test('Abgelehnt: $what', () {
      final json = example();
      change(json);
      expect(
        () => Blueprint.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(reason),
          ),
        ),
      );
    });

    refuses('anderes Format', (j) => j['format'] = 2, 'Format 2');
    refuses('id ohne Vorsatz', (j) => j['id'] = 'market', '„x-“');
    refuses('Tippfehler', (j) => j['nmae'] = 'x', '„nmae“');
    refuses(
      'Tippfehler in einem Feld',
      (j) => _field(j, 'was')['requird'] = true,
      '„entry.fields[1].requird“',
    );
    refuses('unbekanntes Symbol', (j) => j['icon'] = 'ufo', 'Das Symbol „ufo“');
    refuses('falsche Farbe', (j) => j['color'] = 'rot', '„color“');
    refuses(
      'unbekannte Art',
      (j) => _field(j, 'was')['type'] = 'video',
      'eins davon: text',
    );
    refuses(
      'Titel ohne Pflicht',
      (j) => _field(j, 'was').remove('required'),
      '„entry.title“',
    );
    refuses(
      'Auswahl ohne Möglichkeiten',
      (j) => _field(j, 'art').remove('options'),
      '„options“',
    );
    refuses(
      'Bedingung auf ein späteres Feld',
      (j) => _field(j, 'art')['showIf'] = {
        'field': 'kosten',
        'is': [true],
      },
      'davor',
    );
    refuses('doppeltes Feld', (j) => _field(j, 'ab')['id'] = 'was', 'zweimal');
    refuses(
      'unbekannte Kurzangabe',
      (j) => (j['entry'] as Map)['facts'] = ['preis'],
      '„preis“',
    );
  });

  group('Angaben', () {
    final fields = _blueprint.fields;
    test('Fremde Karten: Unpassendes fehlt', () {
      expect(
        readValues(fields, {
          'was': 5,
          'art': 'Rakete',
          'kosten': 'ja',
          'pfand': 9999,
          'zubehoer': ['Koffer', 'Bombe', 3],
          'ab': -1,
          'ort': {'name': 'Nirgends'},
          'text': 'x' * 5000,
        }),
        {
          'zubehoer': ['Koffer'],
          'text': 'x' * 1000,
        },
      );
    });
    test('Eine Bedingung blendet aus, beim Lesen und Schreiben', () {
      final free = {'was': 'Leiter', 'kosten': true, 'pfand': 10};
      expect(readValues(fields, free), {'was': 'Leiter', 'kosten': true});
      expect(writeValues(fields, free.cast()), isNot(contains('pfand')));
      expect(readValues(fields, {'pfand': 10}), {'pfand': 10});
    });
    test('Zahlen in deutscher und englischer Schreibweise', () {
      expect(parseNumber('1.250,50'), 1250.5);
      expect(parseNumber('12.5'), 12.5);
      expect(parseNumber('1.250'), 1250);
      expect(parseNumber('zwölf'), isNull);
      expect(showNumber(1250.5), '1250,5');
      expect(showNumber(3), '3');
    });
  });

  testWidgets('Liste mit Suche und Filtern', (tester) async {
    final host = _host();
    await showPlugin(tester, BlueprintPlugin(_blueprint), host);
    expect(find.text('Bohrmaschine'), findsOneWidget);
    expect(find.text('Verliehen'), findsOneWidget);
    await takeShot(tester, 'blueprint-list');

    await typeInto(tester, 'entry-search', 'garten');
    expect(find.text('Bohrmaschine'), findsNothing);
    expect(find.text('Häcksler'), findsOneWidget);
    await typeInto(tester, 'entry-search', '');

    await tapKey(tester, 'entry-filter');
    await tapKey(tester, 'filter-art-Werkzeug');
    await tapKey(tester, 'filter-done');
    expect(find.text('Häcksler'), findsNothing);

    await tapKey(tester, 'entry-filter');
    await tapKey(tester, 'filter-art-Werkzeug');
    await typeInto(tester, 'filter-ort', '803');
    await tester.tap(find.text('80331 München').last);
    await tester.pumpAndSettle();
    await takeShot(tester, 'blueprint-filter');
    await tapKey(tester, 'filter-done');
    expect(find.text('Bohrmaschine'), findsNothing);
    expect(find.text('Häcksler'), findsOneWidget);
    expect(host.stored['home'], contains('80331'));
  });

  testWidgets('Einen Eintrag anlegen, ändern und seinen Stand setzen', (
    tester,
  ) async {
    final host = _host()..cardsIn.clear();
    await showPlugin(
      tester,
      BlueprintPlugin(_blueprint),
      host,
      size: const Size(390, 1500),
    );
    await tapKey(tester, 'entry-new');
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId] ?? const [], isEmpty);
    await typeInto(tester, 'field-was', 'Leiter');
    await tapKey(tester, 'option-art-Werkzeug');
    expect(find.byKey(const Key('field-pfand')), findsOneWidget);
    await typeInto(tester, 'field-pfand', '900');
    await typeInto(tester, 'field-ort', '317');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('geht von 0 bis 500'), findsOneWidget);
    await takeShot(tester, 'blueprint-edit');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field-pfand')), findsNothing);
    await tapKey(tester, 'form-save');
    var card = host.cardsIn[boardId]!.single;
    expect((card.data['values'] as Map)['was'], 'Leiter');
    expect(card.data['values'], isNot(contains('pfand')));
    expect(card.text, contains('Was verleihst du?: Leiter'));

    await tester.tap(find.text('Leiter'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'status-1');
    card = host.cardsIn[boardId]!.single;
    expect(card.data['status'], 1);
    await tapKey(tester, 'entry-edit');
    await typeInto(tester, 'field-was', 'Lange Leiter');
    await tapKey(tester, 'form-save');
    card = host.cardsIn[boardId]!.single;
    expect((card.data['values'] as Map)['was'], 'Lange Leiter');
    expect(card.data['status'], 1);
    await tapKey(tester, 'entry-extend');
    expect(host.cardsIn[boardId], hasLength(1));
  });

  testWidgets('Anfragen beginnt ein Gespräch zum Eintrag', (tester) async {
    final host = _host();
    await showPlugin(tester, BlueprintPlugin(_blueprint), host);
    await tester.tap(find.text('Bohrmaschine'));
    await tester.pumpAndSettle();
    await takeShot(tester, 'blueprint-entry');
    await tapKey(tester, 'entry-contact');
    await typeInto(tester, 'kit-text', 'Geht Samstag?');
    await tapKey(tester, 'kit-text-ok');
    final chat = host.openedChats.single;
    expect(
      host.cardsIn[chat]!.single.data,
      containsPair('title', 'Bohrmaschine'),
    );
    // Was der Server liest, nennt den Gegenstand nicht.
    expect(jsonEncode(host.chatList.single.about), isNot(contains('Bohr')));
  });

  testWidgets('Ein Vorschlag wird einmal beantwortet', (tester) async {
    final host = _host();
    final plugin = BlueprintPlugin(_blueprint);
    PluginCard proposal(PluginUser sender) => testCard(
      proposalKind,
      {
        'proposal': 'ausleihe',
        'values': {
          'von': DateTime(2026, 12, 28).millisecondsSinceEpoch,
          'bis': DateTime(2026, 12, 30).millisecondsSinceEpoch,
        },
      },
      room: '!chat',
      sender: sender,
    );
    final card = proposal(bert);
    host.addCard(card);
    await showPlugin(
      tester,
      plugin,
      host,
      body: Builder(builder: (c) => plugin.buildCard(c, host, card)!),
    );
    expect(find.text('Ausleihe vorschlagen'), findsOneWidget);
    await takeShot(tester, 'blueprint-proposal');
    await tapKey(tester, 'proposal-yes');
    expect(find.text('Passt'), findsOneWidget);
    expect(find.byKey(const Key('proposal-no')), findsNothing);

    // Wer vorschlägt, kann sich nicht selbst zusagen.
    final own = proposal(anna);
    expect(
      BlueprintStore.answerTo(own, [
        testCard(answerKind, {'to': 'k1', 'yes': true}, sender: anna),
      ]),
      isNull,
    );
  });

  test('Der Hinweis vor dem Einschalten kommt von Simul', () {
    final json = example()..['author'] = 'Niemand sieht etwas';
    final note = BlueprintPlugin(Blueprint.fromJson(json)).privacyNote;
    expect(note, contains('Deine Einträge lesen alle Mitglieder'));
    expect(note, contains('kein Programm'));
  });
}
