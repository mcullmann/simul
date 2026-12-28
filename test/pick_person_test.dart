import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/people/pick_person.dart';

import 'support/fakes.dart';

const bertId = '@bert:matrix.test';
const claraId = '@clara:matrix.test';

void main() {
  Future<Future<(String, String)?>> open(WidgetTester tester) async {
    await pumpApp(
      tester,
      core: FakeCore()
        ..rooms = [
          room('!b:matrix.test', 'Bert', peer: bertId),
          room('!c:matrix.test', 'Clara', peer: claraId),
          room('!verein:matrix.test', 'Verein', direct: false),
        ],
      secrets: MemorySecretStore(value: savedAnna),
    );
    final result = pickPerson(
      tester.element(find.byType(Scaffold).first),
      title: 'Einladen',
      note: 'Sieht alles.',
      without: {claraId},
    );
    await tester.pumpAndSettle();
    return result;
  }

  Finder inDialog(String text) => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.textContaining(text),
  );

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('wählt aus Direktchats und fragt nach', (tester) async {
    final result = await open(tester);
    expect(inDialog('Bert'), findsOneWidget);
    expect(inDialog('Clara'), findsNothing, reason: 'ist schon dabei');
    expect(inDialog('Verein'), findsNothing);
    await tap(tester, 'person-$bertId');
    expect(inDialog(bertId), findsOneWidget);
    expect(inDialog('Sieht alles.'), findsOneWidget);
    await tap(tester, 'person-ok');
    expect(await result, (bertId, 'Bert'));
  });

  testWidgets('eine vollständige Matrix-ID geht auch', (tester) async {
    final result = await open(tester);
    final field = find.byKey(const Key('person-text'));
    await tester.enterText(field, '@dora');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('person-typed')), findsNothing);
    await tester.enterText(field, claraId);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('person-typed')), findsNothing);
    await tester.enterText(field, '@dora:x.test');
    await tester.pumpAndSettle();
    await tap(tester, 'person-typed');
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    expect(await result, isNull, reason: 'ohne Bestätigung nichts');
  });
}
