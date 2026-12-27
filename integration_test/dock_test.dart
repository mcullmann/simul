import 'dart:ffi';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/dock/dock_window.dart';

import '../test/support/fakes.dart';

/// Simul am Rand des echten Bildschirms. Unter Linux braucht es dafür den
/// Fensterverwalter openbox, unter Windows misst der Test mit dessen eigenen
/// Aufrufen nach.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const chat = '!chat:matrix.test';

  testWidgets('hängt am Rand, klappt auf und löst sich wieder', (tester) async {
    if (Platform.isLinux) {
      final manager = await Process.start('openbox', []);
      addTearDown(manager.kill);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final before = await screen();

    final app = await pumpApp(
      tester,
      core: FakeCore()
        ..rooms = [
          room(chat, 'Bert', unread: 2),
          room('!b:matrix.test', 'Clara'),
          room('!c:matrix.test', 'Sportgruppe'),
        ],
      secrets: MemorySecretStore(value: savedAnna),
      dock: const NativeDockWindow(),
    );
    expect(app.core.rooms, hasLength(3));

    /// Wartet, bis das Fenster [width] logische Pixel breit ist.
    Future<void> settle(bool Function(double width) fits) async {
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (fits(
          tester.view.physicalSize.width / tester.view.devicePixelRatio,
        )) {
          break;
        }
      }
      final width =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(fits(width), isTrue, reason: 'Fenster ist $width breit');
      await tester.pumpAndSettle();
      // Fensterverwalter rechnen den freien Platz etwas später neu.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
    }

    // Unter Windows gehört ein schmaler Rahmen zur Breite.
    bool narrow(double width) => width > 300 && width <= 321;
    bool open(double width) => width > 800 && width <= 881;
    final ratio = tester.view.devicePixelRatio;

    Future<void> tap(String key) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await settle((width) => width > 480);
    await tap('main-menu');
    await tap('dock-button');
    await settle(narrow);
    final right = await screen();
    if (before != null && right != null) {
      expect(right.window.right, before.free.right);
      expect(right.window.height, before.free.height);
      // Andere Fenster machen Platz.
      expect(right.free.right, before.free.right - 320 * ratio);
      expect(right.free.left, before.free.left);
    }

    await tap('room-$chat');
    await settle(open);
    expect(find.byKey(const Key('message-input')), findsOneWidget);
    expect(find.byKey(const Key('shell-list')), findsOneWidget);
    final opened = await screen();
    if (before != null && opened != null) {
      expect(opened.window.right, before.free.right);
      // Der Chat liegt über den anderen, frei bleibt nur die Liste.
      expect(opened.free, right!.free);
    }

    await tap('dock-collapse');
    await settle(narrow);
    await tap('dock-switch');
    await settle(narrow);
    final left = await screen();
    if (before != null && left != null) {
      expect(left.window.left, before.free.left);
      expect(left.free.left, before.free.left + 320 * ratio);
      expect(left.free.right, before.free.right);
    }

    await tap('dock-release');
    await settle((width) => width > 480);
    final after = await screen();
    if (before != null && after != null) expect(after.free, before.free);
  });
}

typedef Screen = ({Rect window, Rect free});

/// Wo das Fenster steht und was andere Fenster vom Bildschirm haben. Unter
/// macOS lässt die Sandbox das nicht messen.
Future<Screen?> screen() async {
  if (Platform.isWindows) return _windowsScreen();
  if (!Platform.isLinux) return null;
  Future<String> run(String tool, List<String> args) async =>
      '${(await Process.run(tool, args)).stdout}';
  final free = RegExp(r'= (\d+), (\d+), (\d+), (\d+)')
      .firstMatch(await run('xprop', ['-root', '_NET_WORKAREA']))!
      .groups([1, 2, 3, 4])
      .map((n) => double.parse(n!))
      .toList();
  final id = (await run('xdotool', [
    ...['search', '--onlyvisible', '--name', r'^Simul$'],
  ])).trim().split('\n').last;
  final place = await run('xdotool', ['getwindowgeometry', '--shell', id]);
  double value(String name) =>
      double.parse(RegExp('$name=(-?\\d+)').firstMatch(place)?.group(1) ?? '0');
  return (
    window: Rect.fromLTWH(
      value('X'),
      value('Y'),
      value('WIDTH'),
      value('HEIGHT'),
    ),
    free: Rect.fromLTWH(free[0], free[1], free[2], free[3]),
  );
}

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;

  Rect get rect => Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    right.toDouble(),
    bottom.toDouble(),
  );
}

Screen _windowsScreen() {
  final user = DynamicLibrary.open('user32.dll');
  final heap = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Void> Function(Uint32, IntPtr),
        Pointer<Void> Function(int, int)
      >('GlobalAlloc');
  // 0x40: mit Nullen gefüllt. Für die paar Aufrufe räumt niemand auf.
  final free = heap(0x40, 16).cast<_Rect>();
  final window = heap(0x40, 16).cast<_Rect>();
  final name = heap(0x40, 64).cast<Uint16>();
  for (final (index, unit) in 'FLUTTER_RUNNER_WIN32_WINDOW'.codeUnits.indexed) {
    name[index] = unit;
  }
  final find = user
      .lookupFunction<
        IntPtr Function(Pointer<Uint16>, Pointer<Void>),
        int Function(Pointer<Uint16>, Pointer<Void>)
      >('FindWindowW');
  // SPI_GETWORKAREA
  user.lookupFunction<
    Int32 Function(Uint32, Uint32, Pointer<_Rect>, Uint32),
    int Function(int, int, Pointer<_Rect>, int)
  >('SystemParametersInfoW')(0x30, 0, free, 0);
  // Der sichtbare Rahmen: DWMWA_EXTENDED_FRAME_BOUNDS
  DynamicLibrary.open('dwmapi.dll').lookupFunction<
    Int32 Function(IntPtr, Uint32, Pointer<_Rect>, Uint32),
    int Function(int, int, Pointer<_Rect>, int)
  >('DwmGetWindowAttribute')(find(name, nullptr), 9, window, 16);
  return (window: window.ref.rect, free: free.ref.rect);
}
