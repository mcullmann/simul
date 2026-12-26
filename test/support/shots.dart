import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';

import 'fake_plugin_host.dart';

/// Bildschirmfotos zum Ansehen:
/// `PLUGIN_SHOTS=Ordner FLUTTER_ROOT=... flutter test test/plugins`
final shotFolder = Platform.environment['PLUGIN_SHOTS'];

/// Echte Schriften, sonst sind auf den Fotos nur Kästchen.
Future<void> loadShotFonts() async {
  if (shotFolder == null) return;
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File('$fonts/$file').readAsBytes().then(ByteData.sublistView),
      );
    }
    return loader.load();
  }

  await load('Roboto', [
    for (final w in ['Light', 'Regular', 'Medium', 'Bold']) 'Roboto-$w.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

/// Zeigt eine Seite des Plugins oder [body] in seinen Farben.
Future<void> showPlugin(
  WidgetTester tester,
  SimulPlugin plugin,
  FakePluginHost host, {
  String? section,
  Widget? body,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('shot'),
      child: body == null
          ? pluginApp(
              plugin,
              host,
              section: section,
              brightness: brightness,
              textScale: textScale,
            )
          : pluginApp(
              _Body(plugin, body),
              host,
              brightness: brightness,
              textScale: textScale,
            ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Body extends SimulPlugin {
  const _Body(this.plugin, this.body);

  final SimulPlugin plugin;
  final Widget body;

  @override
  String get id => plugin.id;
  @override
  String get name => plugin.name;
  @override
  String get tagline => plugin.tagline;
  @override
  IconData get icon => plugin.icon;
  @override
  Color get color => plugin.color;
  @override
  Set<PluginNeed> get needs => plugin.needs;
  @override
  String get privacyNote => plugin.privacyNote;
  @override
  List<PluginSection> get sections => [
    PluginSection(id: 'x', label: 'x', icon: Icons.abc, build: (_, _) => body),
  ];
}

Future<void> takeShot(WidgetTester tester, String name) async {
  final folder = shotFolder;
  if (folder == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('shot')),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(Uint8List.sublistView(bytes!));
  });
}

/// Nimmt alles auf, was zu sehen ist, samt offener Blätter.
Future<void> takeScreen(WidgetTester tester, String name) async {
  final folder = shotFolder;
  if (folder == null) return;
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    // ignore: invalid_use_of_protected_member
    final layer = view.layer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(Uint8List.sublistView(bytes!));
  });
}

/// Rollt [target] in den Blick. Lange Listen bauen nur auf, was man sieht.
Future<void> _reveal(WidgetTester tester, Finder target) async {
  for (final step in const [-300.0, 300.0]) {
    for (var i = 0; i < 20 && target.evaluate().isEmpty; i++) {
      final lists = find.byType(Scrollable).hitTestable();
      if (lists.evaluate().isEmpty) break;
      final list = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.drag(list.last, Offset(0, step), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
  }
  await tester.ensureVisible(target);
}

/// Tippt auf [key], notfalls nach dem Rollen.
Future<void> tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await _reveal(tester, target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Schreibt in das Textfeld in oder unter [key].
Future<void> typeInto(WidgetTester tester, String key, String text) async {
  final outer = find.byKey(Key(key));
  await _reveal(tester, outer);
  final inner = find.descendant(of: outer, matching: find.byType(TextField));
  await tester.enterText(inner.evaluate().isEmpty ? outer : inner, text);
  await tester.pumpAndSettle();
}
