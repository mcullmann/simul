import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/ask/ask_plugin.dart';
import 'package:messenger/src/plugins/ask/store.dart';
import 'package:messenger/src/plugins/neighbors/neighbors_plugin.dart';
import 'package:messenger/src/plugins/neighbors/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = NeighborsPlugin();

/// Die Verwaltung der Tafeln, geöffnet aus einer vorhandenen.
Future<void> _manage(WidgetTester tester, FakePluginHost host) async {
  await showPlugin(tester, _plugin, host, size: const Size(400, 1200));
  await tester.tap(find.byIcon(Icons.chevron_right).first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('Anfragen, warten und zurückziehen', (tester) async {
    final host = FakePluginHost()
      ..listed = [
        testBoard(name: 'Dorf', access: BoardAccess.onRequest, joined: false),
      ];
    addTearDown(() => NeighborStore.slot.close(host));
    await showPlugin(tester, _plugin, host);
    expect(find.textContaining('Auf Anfrage'), findsOneWidget);
    await tapKey(tester, 'board-join-$boardId');
    // Wer anfragt, muss wissen, wer das liest.
    expect(find.textContaining('und der Server'), findsOneWidget);
    await takeShot(tester, 'boards-ask');
    await tester.enterText(find.byType(TextField).last, ' Haus 4 ');
    await tester.tap(find.widgetWithText(FilledButton, 'Anfragen').last);
    await tester.pumpAndSettle();
    expect(host.asked, [(boardId, 'Haus 4')]);
    expect(host.joined, isEmpty);
    expect(find.textContaining('Deine Anfrage läuft'), findsOneWidget);
    await tapKey(tester, 'board-withdraw-$boardId');
    expect(find.byKey(const Key('board-join-$boardId')), findsOneWidget);
  });

  testWidgets('Die Aufsicht entscheidet über Anfragen', (tester) async {
    final host = FakePluginHost()
      ..joined = [
        testBoard(
          access: BoardAccess.onRequest,
          canModerate: true,
          requests: const [BoardRequest(bert, reason: 'Dritter Stock')],
        ),
      ];
    addTearDown(() => NeighborStore.slot.close(host));
    await _manage(tester, host);
    expect(find.text(bert.id), findsOneWidget);
    expect(find.text('Dritter Stock'), findsOneWidget);
    await takeShot(tester, 'boards-requests');
    await tapKey(tester, 'request-accept-${bert.id}');
    await tapKey(tester, 'request-decline-${bert.id}');
    await tapKey(tester, 'request-ban-${bert.id}');
    expect(host.answered, [
      (boardId, bert.id, true),
      (boardId, bert.id, false),
    ]);
    expect(host.excluded, [(boardId, bert.id)]);
  });

  testWidgets('Ohne Aufsicht lädt man auf Anfrage-Tafeln niemanden ein', (
    tester,
  ) async {
    final host = FakePluginHost()
      ..joined = [testBoard(access: BoardAccess.onRequest)];
    addTearDown(() => NeighborStore.slot.close(host));
    await _manage(tester, host);
    await tapKey(tester, 'board-menu-$boardId');
    expect(find.text('Verlassen'), findsOneWidget);
    expect(find.text('Jemanden einladen'), findsNothing);
  });

  testWidgets('Eine offene Tafel lässt sich auf Anfrage umstellen', (
    tester,
  ) async {
    final host = FakePluginHost()
      ..joined = [testBoard(access: BoardAccess.sealed, canModerate: true)];
    addTearDown(() => NeighborStore.slot.close(host));
    await _manage(tester, host);
    await tapKey(tester, 'board-menu-$boardId');
    await tapKey(tester, 'board-require');
    expect(host.onRequest, isEmpty);
    await tapKey(tester, 'kit-confirm');
    expect(host.onRequest, [boardId]);
  });

  testWidgets('Vor „offen für alle“ steht immer „auf Anfrage“', (tester) async {
    final host = FakePluginHost();
    addTearDown(() => AskStore.slot.close(host));
    await showPlugin(tester, const AskPlugin(), host);
    await tapKey(tester, 'board-create');
    await takeShot(tester, 'boards-create');
    double top(BoardAccess access) =>
        tester.getTopLeft(find.byKey(Key('board-access-${access.name}'))).dy;
    expect(top(BoardAccess.onRequest), lessThan(top(BoardAccess.sealed)));
  });
}
