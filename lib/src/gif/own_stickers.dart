import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';

/// Ein eigener Sticker, liegt nur auf diesem Gerät.
class OwnSticker {
  const OwnSticker(this.file, this.name, this.size);

  final File file;
  final String name;
  final (int, int) size;

  /// Die Maße stehen im Dateinamen, damit die Liste ohne Entpacken auskommt.
  static final _pattern = RegExp(
    r'^(.+)-(\d{1,5})x(\d{1,5})\.(png|gif|webp|jpe?g)$',
  );

  static OwnSticker? read(File file) {
    final match = _pattern.firstMatch(file.uri.pathSegments.last);
    if (match == null) return null;
    return OwnSticker(file, match[1]!, (
      int.parse(match[2]!),
      int.parse(match[3]!),
    ));
  }
}

/// Größer sind nur Fotos, und die gehören als Bild in den Chat.
const maxStickerBytes = 2 * 1024 * 1024;

class OwnStickers extends AsyncNotifier<List<OwnSticker>> {
  Future<Directory> get _dir async =>
      Directory('${(await ref.read(appDirProvider.future)).path}/stickers');

  @override
  Future<List<OwnSticker>> build() async {
    final dir = await _dir;
    if (!dir.existsSync()) return const [];
    return [
      for (final file in dir.listSync().whereType<File>())
        ?OwnSticker.read(file),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Übernimmt Bilder und liefert, wie viele nicht gingen.
  Future<int> add(List<PickedFile> files) async {
    final dir = await _dir;
    var refused = 0;
    for (final picked in files) {
      final source = File(picked.path);
      final base = source.uri.pathSegments.last;
      final dot = base.lastIndexOf('.');
      final stem = dot > 0 ? base.substring(0, dot) : base;
      final extension = dot > 0 ? base.substring(dot + 1).toLowerCase() : '';
      final size = '${picked.width}x${picked.height}';
      try {
        if (picked.width == null ||
            picked.height == null ||
            source.lengthSync() > maxStickerBytes ||
            !OwnSticker._pattern.hasMatch('$stem-$size.$extension')) {
          refused++;
          continue;
        }
        dir.createSync(recursive: true);
        var target = File('${dir.path}/$stem-$size.$extension');
        for (var i = 2; target.existsSync(); i++) {
          target = File('${dir.path}/$stem $i-$size.$extension');
        }
        source.copySync(target.path);
      } on FileSystemException {
        refused++;
      }
    }
    ref.invalidateSelf();
    return refused;
  }

  Future<void> remove(OwnSticker sticker) async {
    try {
      sticker.file.deleteSync();
    } on FileSystemException {
      // Schon weg.
    }
    ref.invalidateSelf();
  }
}

final ownStickersProvider =
    AsyncNotifierProvider<OwnStickers, List<OwnSticker>>(OwnStickers.new);
