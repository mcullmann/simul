import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/shortcuts/global_hotkeys.dart';
import 'package:messenger/src/shortcuts/key_combo.dart';

/// Tasten, die in jedem Programm wirken, gegen einen echten X-Server.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Eine Taste wirkt, während ein anderes Fenster vorne ist', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final other = await Process.start('xterm', [
        ...['-T', 'spiel', '-e', 'sleep', '60'],
      ]);
      addTearDown(other.kill);
      await Future<void>.delayed(const Duration(seconds: 1));
      Future<String> tool(List<String> args) async {
        final result = await Process.run('xdotool', args);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return '${result.stdout}'.trim();
      }

      final window = await tool(['search', '--name', r'^spiel$']);
      await tool(['windowfocus', '--sync', window]);

      const hotkeys = NativeGlobalHotkeys();
      final pressed = <QuickAction>[];
      addTearDown(() => hotkeys.set(const {}, pressed.add));
      final taken = await hotkeys.set(const {
        QuickAction.appsLouder: KeyCombo('Up', control: true, alt: true),
        QuickAction.appsQuieter: KeyCombo('F9'),
      }, pressed.add);
      expect(taken, isEmpty);

      Future<void> press(String keys) async {
        await tool(['key', keys]);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }

      await press('ctrl+alt+Up');
      await press('F9');
      // Andere Zusatztasten sind eine andere Taste.
      await press('ctrl+Up');
      expect(pressed, [QuickAction.appsLouder, QuickAction.appsQuieter]);

      // Eine Sprechtaste lebt vom Loslassen, auch wenn Strg zuerst hochgeht.
      final log = <String>[];
      await hotkeys.set(
        const {
          QuickAction.talk: KeyCombo('F8'),
          QuickAction.mute: KeyCombo('Up', control: true, alt: true),
        },
        (action) => log.add('${action.name} an'),
        onReleased: (action) => log.add('${action.name} aus'),
      );
      await tool(['keydown', 'F8']);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(log.toSet(), {'talk an'});
      await tool(['keyup', 'F8']);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(log.last, 'talk aus');
      expect(log.where((e) => e == 'talk aus'), hasLength(1));
      log.clear();
      await tool(['keydown', 'ctrl', 'keydown', 'alt', 'keydown', 'Up']);
      await tool(['keyup', 'ctrl', 'keyup', 'alt', 'keyup', 'Up']);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect((log.first, log.last), ('mute an', 'mute aus'));

      // Entfernte Tasten gehören wieder dem anderen Programm.
      await hotkeys.set(const {
        QuickAction.appsLouder: KeyCombo('Up', control: true, alt: true),
      }, pressed.add);
      await press('F9');
      expect(pressed, hasLength(2));
    });
  });
}
