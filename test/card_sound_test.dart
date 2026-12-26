import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/call/call_controller.dart';
import 'package:messenger/src/lock/app_lock.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/card_sound.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const audience = 'Das hört nur deine Tochter.';
final ogg = Uint8List.fromList([...ascii.encode('OggS'), 1, 2, 3]);

Finder key(String value) => find.byKey(Key(value));

class _Locked extends AppLock {
  @override
  AppLockState build() => const AppLockState(locked: false);

  void lock() => state = state.copyWith(locked: true);
}

void main() {
  late TestApp app;
  late PluginHost host;
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester, {
    Set<PluginNeed> needs = const {PluginNeed.voice, PluginNeed.boards},
  }) async {
    final plugin = ExamplePlugin(needs: needs);
    app = await pumpApp(
      tester,
      core: FakeCore()
        ..rooms = [
          room(bertRoom, 'Bert'),
          room('!brett', 'Aushang', area: areaRoom('brett')),
        ],
      secrets: MemorySecretStore(value: savedAnna),
      settings: MemorySettingsStore(
        '{"areas":[{"id":"brett","enabled":true}]}',
      ),
      plugins: [plugin],
      overrides: [
        appLockProvider.overrideWith(_Locked.new),
        recordedBytesProvider.overrideWithValue((_) async => ogg),
      ],
    );
    host = plugin.host!;
    container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
  }

  BuildContext page(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).last);

  /// Öffnet das Aufnehmen. Die Antwort steht danach in der Liste.
  Future<List<NewSound?>> ask(WidgetTester tester) async {
    final answers = <NewSound?>[];
    unawaited(
      host.recordSound(page(tester), audience: audience).then(answers.add),
    );
    await tester.pumpAndSettle();
    return answers;
  }

  /// Nimmt wirklich kurz auf: Die Dauer misst eine echte Uhr.
  Future<FakeVoiceRecorder> record(WidgetTester tester) async {
    await tester.tap(key('sound-start'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 550)),
    );
    final recorder = app.voice.recorders.last;
    recorder.levels
      ..add(0.2)
      ..add(0.9);
    await tester.pumpAndSettle();
    return recorder;
  }

  Future<void> show(WidgetTester tester, List<CardSound> sounds) async {
    unawaited(
      Navigator.of(page(tester)).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Column(children: [for (final s in sounds) host.sound(s)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  PluginSound sound(String source) =>
      PluginSound(source, duration: const Duration(seconds: 10));

  test('unsinnige Angaben der Gegenseite schaden nicht', () {
    expect(PluginSound.of('kaputt'), isNull);
    final read = PluginSound.of({
      'source': 'ton',
      'ms': 1e300,
      'wave': [-5, 'x', double.nan, 1e300, ...List.filled(9999, 7)],
    })!;
    expect(read.duration, CardSound.longest);
    expect(read.wave.take(3), [0, 100, 7]);
    expect(read.wave.length, lessThanOrEqualTo(CardSound.maxWave));
    final odd = PluginSound.of({'source': 'ton', 'ms': '?', 'wave': 3})!;
    expect(odd.duration, Duration.zero);
    expect(odd.wave, isEmpty);
  });

  group('Aufnehmen', () {
    testWidgets('ohne angemeldetes Mikrofon geht es nicht', (tester) async {
      await open(tester, needs: const {PluginNeed.boards});
      final context = page(tester);
      expect(
        () => host.recordSound(context, audience: audience),
        throwsA(isA<PluginException>()),
      );
      expect(app.voice.recorders, isEmpty);
    });

    testWidgets('das Mikrofon läuft erst nach dem Tippen', (tester) async {
      await open(tester);
      final answers = await ask(tester);
      expect(find.text(audience), findsOneWidget);
      expect(app.voice.recorders, isEmpty);

      final recorder = await record(tester);
      expect(find.text('Simul hört zu'), findsOneWidget);
      await tester.tap(key('sound-stop'));
      await tester.pumpAndSettle();
      expect(recorder.stopped, isTrue);
      expect(recorder.disposed, isTrue);
      expect(recorder.discarded, ['/tmp/aufnahme.ogg']);

      await tester.tap(key('sound-use'));
      await tester.pumpAndSettle();
      final sound = answers.single!;
      expect(sound.bytes, ogg);
      expect(sound.wave, [20, 90]);
      expect(sound.duration.inMilliseconds, greaterThan(500));

      // In private Chats kommt ein Bereich damit nicht.
      expect(
        () => host.uploadSound(bertRoom, sound),
        throwsA(isA<PluginException>()),
      );
      expect(app.core.uploadedSounds, isEmpty);
      final sent = await host.uploadSound('!brett', sound);
      expect(app.core.uploadedSounds.single.$1, '!brett');
      expect(sent.duration, sound.duration);
    });

    testWidgets('Abbrechen fragt nach und löscht', (tester) async {
      await open(tester);
      final answers = await ask(tester);
      final recorder = await record(tester);
      await tester.tap(key('sound-cancel'));
      await tester.pumpAndSettle();
      await tester.tap(key('sound-drop'));
      await tester.pumpAndSettle();
      expect(answers, [null]);
      expect(recorder.disposed, isTrue);
      expect(app.core.uploadedSounds, isEmpty);
    });

    testWidgets('ein Tipp daneben kostet nichts', (tester) async {
      await open(tester);
      final answers = await ask(tester);
      await record(tester);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(answers, isEmpty);
      expect(key('sound-stop'), findsOneWidget);
      await tester.tap(key('sound-stop'));
      await tester.pumpAndSettle();
    });

    testWidgets('die Sperre beendet die Aufnahme und behält sie', (
      tester,
    ) async {
      await open(tester);
      await ask(tester);
      final recorder = await record(tester);
      (container.read(appLockProvider.notifier) as _Locked).lock();
      await tester.pumpAndSettle();
      expect(recorder.stopped, isTrue);
      expect(recorder.discarded, hasLength(1));
    });

    testWidgets('im Hintergrund hört niemand zu', (tester) async {
      await open(tester);
      await ask(tester);
      final recorder = await record(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      expect(recorder.stopped, isTrue);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(key('sound-use'), findsOneWidget);
    });

    testWidgets('ein Anruf beendet sie und lässt keine neue zu', (
      tester,
    ) async {
      await open(tester);
      await ask(tester);
      final recorder = await record(tester);
      unawaited(container.read(callProvider.notifier).start(bertRoom));
      await tester.pumpAndSettle();
      expect(recorder.stopped, isTrue);
      await tester.tap(key('sound-again'));
      await tester.pumpAndSettle();
      expect(app.voice.recorders, hasLength(1));
      expect(find.text('Während eines Anrufs nicht möglich'), findsOneWidget);
    });

    testWidgets('ohne Erlaubnis kommt ein Hinweis', (tester) async {
      await open(tester);
      app.voice.error = 'Kein Mikrofon';
      await ask(tester);
      await tester.tap(key('sound-start'));
      await tester.pumpAndSettle();
      expect(find.text('Kein Mikrofon'), findsOneWidget);
      expect(app.voice.recorders.single.disposed, isTrue);
      expect(key('sound-start'), findsOneWidget);
    });
  });

  group('Anhören', () {
    testWidgets('geladen wird erst beim Tippen, eine nach der anderen', (
      tester,
    ) async {
      await open(tester);
      await show(tester, [sound('a'), sound('b')]);
      expect(app.core.loadedSounds, isEmpty);

      await tester.tap(key('sound-play').first);
      await tester.pumpAndSettle();
      expect(app.core.loadedSounds.single.$2, 'a');
      expect(app.voice.players.single.playing, isTrue);

      await tester.tap(key('sound-play').last);
      await tester.pumpAndSettle();
      expect(app.voice.players.first.playing, isFalse);
      expect(app.voice.players.last.playing, isTrue);
    });

    testWidgets('Verlassen und Sperre beenden die Wiedergabe', (tester) async {
      await open(tester);
      await show(tester, [sound('a')]);
      await tester.tap(key('sound-play'));
      await tester.pumpAndSettle();
      Navigator.of(page(tester)).pop();
      await tester.pumpAndSettle();
      expect(app.voice.players.single.disposed, isTrue);

      await show(tester, [sound('a')]);
      await tester.tap(key('sound-play'));
      await tester.pumpAndSettle();
      (container.read(appLockProvider.notifier) as _Locked).lock();
      await tester.pumpAndSettle();
      expect(app.voice.players.last.playing, isFalse);
    });

    testWidgets('was sich nicht abspielen lässt, sagt es', (tester) async {
      await open(tester);
      app.voice.error = 'intern';
      await show(tester, [sound('a')]);
      await tester.tap(key('sound-play'));
      await tester.pumpAndSettle();
      expect(
        find.text('Dieses Gerät kann die Aufnahme nicht abspielen'),
        findsOneWidget,
      );
      expect(app.voice.players.single.disposed, isTrue);
    });
  });
}
