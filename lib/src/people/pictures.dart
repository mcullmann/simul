import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';

/// Ein Profil- oder Raumbild nach seiner Matrix-Adresse. Der Kern hebt es auf
/// dem Gerät auf, hier liegt es, solange Simul läuft.
final pictureProvider = FutureProvider.family<Uint8List, String>(
  (ref, url) => ref.watch(coreProvider).picture(url),
  retry: (_, _) => null,
);

/// Schneidet ein Bild zurecht und liefert die Adresse der neuen Datei. `null`:
/// Es ist kein lesbares Bild.
typedef CutPicture = Future<String?> Function(String path);

final cutPictureProvider = Provider<CutPicture>((ref) => cutPicture);

const pictureSide = 512;

/// Nimmt die Mitte als Quadrat und verkleinert sie. Aufnahmeort und andere
/// Angaben aus dem Foto gehen dabei nicht mit.
Future<String?> cutPicture(String path) async {
  final ui.Image image;
  try {
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
    );
    image = (await codec.getNextFrame()).image;
    codec.dispose();
  } on Exception {
    return null;
  }
  final side = image.width < image.height ? image.width : image.height;
  final target = side < pictureSide ? side : pictureSide;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromLTWH(
      (image.width - side) / 2,
      (image.height - side) / 2,
      side.toDouble(),
      side.toDouble(),
    ),
    ui.Rect.fromLTWH(0, 0, target.toDouble(), target.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  final cut = await drawing.toImage(target, target);
  final bytes = await cut.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  drawing.dispose();
  cut.dispose();
  if (bytes == null) return null;
  final dir = await Directory.systemTemp.createTemp('simul-bild-');
  final file = File('${dir.path}/bild.png');
  await file.writeAsBytes(bytes.buffer.asUint8List());
  return file.path;
}

/// Lässt ein Bild wählen, schneidet es zu und reicht es an [use]. Räumt danach
/// auf. Falsch, wenn nichts gewählt wurde.
Future<bool> pickPicture(
  WidgetRef ref,
  Future<void> Function(String path) use,
) async {
  final service = ref.read(fileServiceProvider);
  final cut = ref.read(cutPictureProvider);
  final files = service.hasGallery
      ? await service.pickMedia()
      : await service.pickFiles();
  if (files.isEmpty) return false;
  final path = await cut(files.first.path);
  if (path == null) {
    throw const CoreException('Das ist kein Bild, das Simul lesen kann');
  }
  try {
    await use(path);
  } finally {
    if (path != files.first.path) {
      await File(path).parent.delete(recursive: true);
    }
  }
  return true;
}
