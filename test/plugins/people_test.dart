import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/ask/ask_plugin.dart';
import 'package:messenger/src/plugins/generations/generations_plugin.dart';
import 'package:messenger/src/plugins/living/living_plugin.dart';
import 'package:messenger/src/plugins/neighbors/neighbors_plugin.dart';
import 'package:messenger/src/plugins/support/support_plugin.dart';
import 'package:messenger/src/plugins/tandem/tandem_plugin.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _all = <SimulPlugin>[
  AskPlugin(),
  NeighborsPlugin(),
  LivingPlugin(),
  TandemPlugin(),
  GenerationsPlugin(),
  SupportPlugin(),
];

void main() {
  test('Jeder Bereich hat eigene Kennung und Farbe', () {
    expect({for (final p in _all) p.id}, hasLength(_all.length));
    expect({for (final p in _all) p.color}, hasLength(_all.length));
    for (final plugin in _all) {
      expect(plugin.tagline, endsWith('.'));
      expect(plugin.privacyNote, contains('Server'));
    }
  });

  for (final plugin in _all) {
    testWidgets('${plugin.name}: leer, mit Unfug und dunkel', (tester) async {
      final empty = FakePluginHost(me: anna);
      await showPlugin(tester, plugin, empty);
      expect(tester.takeException(), isNull);
      // Was Fremde schicken, darf nichts zum Absturz bringen.
      final host = FakePluginHost(me: anna)
        ..clock = DateTime.now
        ..joined.add(testBoard());
      for (final kind in [
        'question', 'hand', 'note', 'echo', 'fact', 'shelf', 'home', //
        'partner', 'offer', 'story', 'wish', 'post', 'reply', 'slot',
      ]) {
        host
          ..addCard(testCard(kind, const {}, key: 'leer'))
          ..addCard(
            testCard(kind, const {
              'title': 7,
              'text': ['x'],
              'until': 'morgen',
              'speaks': 'de',
              'roles': {'a': 1},
              'things': 5,
              'post': -1,
              'place': 'hier',
            }, key: 'unfug'),
          );
      }
      for (final section in plugin.sections) {
        await showPlugin(
          tester,
          plugin,
          host,
          section: section.id,
          brightness: Brightness.dark,
        );
        expect(tester.takeException(), isNull, reason: section.id);
      }
      await tester.pumpWidget(const SizedBox());
      plugin
        ..stop(empty)
        ..stop(host);
    });
  }

  for (final plugin in _all.where((p) => p.id != 'support')) {
    testWidgets('${plugin.name}: Eigenes mitnehmen oder entfernen', (
      tester,
    ) async {
      final host = FakePluginHost(me: anna);
      await showPlugin(
        tester,
        plugin,
        host,
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) => plugin.buildSettings(context, host)!,
          ),
        ),
      );
      expect(find.byType(OwnData), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      plugin.stop(host);
    });

    testWidgets('${plugin.name}: Termin vorschlagen und zusagen', (
      tester,
    ) async {
      const chat = PluginChat(
        id: '!g:matrix.test',
        name: 'Bert',
        peer: '@bert:matrix.test',
      );
      final host = FakePluginHost(me: anna)..clock = DateTime.now;
      expect(plugin.chatActions(host, chat).map((a) => a.id), contains('slot'));
      final start = DateTime.now().add(const Duration(days: 1));
      final card = testCard(Proposals.kind, {
        'start': start.millisecondsSinceEpoch,
        'place': 'Café am Markt',
      }, room: chat.id);
      host.addCard(card);
      await showPlugin(
        tester,
        plugin,
        host,
        body: Builder(
          builder: (context) => Column(
            children: [
              ?plugin.buildChatHeader(context, host, chat),
              ?plugin.buildCard(context, host, card),
            ],
          ),
        ),
      );
      expect(find.byType(NextDate), findsOneWidget);
      expect(find.text('Café am Markt'), findsOneWidget);
      await tapKey(tester, 'slot-yes-k1');
      // Jetzt steht der Termin auch über dem Gespräch.
      expect(find.textContaining('Café am Markt'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      plugin.stop(host);
    });
  }
}
