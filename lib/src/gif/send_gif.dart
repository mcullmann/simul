import 'dart:io';

import '../core/messenger_core.dart';
import '../core/picked_file.dart';
import 'gif_picker.dart';
import 'gif_service.dart';

/// Lädt die Wahl und sendet sie als eigene Datei. Die anderen holen sie damit
/// vom Matrix-Server, nicht bei KLIPY.
Future<void> sendGif(
  MessengerCore core,
  GifService service,
  String chat,
  GifChoice choice,
) async {
  switch (choice) {
    case OwnChoice(:final sticker):
      await core.sendSticker(
        chat,
        sticker.file.path,
        sticker.name,
        width: sticker.size.$1,
        height: sticker.size.$2,
      );
    case HitChoice(:final kind, :final hit):
      final bytes = await service.load(hit.file);
      final dir = Directory.systemTemp.createTempSync('simul-gif-');
      try {
        final file = File('${dir.path}/${_fileName(hit)}')
          ..writeAsBytesSync(bytes);
        final (width, height) = hit.fileSize;
        if (kind == GifKind.sticker) {
          await core.sendSticker(
            chat,
            file.path,
            hit.title,
            width: width,
            height: height,
          );
        } else {
          await core.sendFile(
            chat,
            PickedFile(path: file.path, width: width, height: height),
          );
        }
      } finally {
        dir.deleteSync(recursive: true);
      }
  }
}

String _fileName(GifHit hit) {
  final name = hit.title
      .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '')
      .trim();
  final short = name.length > 60 ? name.substring(0, 60) : name;
  return '${short.isEmpty ? 'GIF' : short}.${hit.extension}';
}
