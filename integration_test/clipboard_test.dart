import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/devices/system_clipboard.dart';

/// Die Zwischenablage gegen einen echten X-Server. `xclip` spielt die andere
/// App und den Passwort-Manager.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const clipboard = NativeSystemClipboard();

  Future<void> copy(String text, {String? target}) async {
    final process = await Process.start('xclip', [
      ...['-selection', 'clipboard', '-quiet', '-loops', '0'],
      if (target != null) ...['-target', target],
    ]);
    addTearDown(process.kill);
    process.stdin.add(utf8.encode(text));
    await process.stdin.close();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  testWidgets('Kopieren in einer anderen App fällt auf und ist lesbar', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final before = await clipboard.change();
      expect(before, isNotNull);
      await copy('Grüße aus xclip');
      final after = await clipboard.change();
      expect(after, isNot(before));
      final content = await clipboard.read();
      expect(content?.text, 'Grüße aus xclip');
      expect(content?.secret, isFalse);
      // Lesen allein ist keine Änderung.
      expect(await clipboard.change(), after);

      expect(await clipboard.write('von Simul'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(await clipboard.change(), isNot(after));
      expect((await clipboard.read())?.text, 'von Simul');
    });
  });

  testWidgets('Privates trägt die Kennzeichnung und ist einfügbar', (
    tester,
  ) async {
    await tester.runAsync(() async {
      expect(await clipboard.writeSecret('Tagebuch: müde'), isTrue);
      expect((await clipboard.read())?.secret, isTrue);
      Future<String> paste(String target) async {
        final result = await Process.run('xclip', [
          ...['-selection', 'clipboard', '-o', '-target', target],
        ], stdoutEncoding: utf8);
        return '${result.stdout}';
      }

      expect(await paste('UTF8_STRING'), 'Tagebuch: müde');
      expect(await paste('x-kde-passwordManagerHint'), 'secret');

      // Danach Kopiertes ist wieder gewöhnlich.
      expect(await clipboard.write('offen'), isTrue);
      expect((await clipboard.read())?.secret, isFalse);
    });
  });

  testWidgets('Ein gekennzeichnetes Passwort wird erkannt', (tester) async {
    await tester.runAsync(() async {
      await copy('secret', target: 'x-kde-passwordManagerHint');
      final content = await clipboard.read();
      expect(content?.secret, isTrue);
      expect(content?.text, isNull);
    });
  });
}
