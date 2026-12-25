import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' hide PickedFile;
import 'package:pasteboard/pasteboard.dart';
import 'package:path_provider/path_provider.dart';

import '../video/video_files.dart';
import 'picked_file.dart';

export 'picked_file.dart' show PickedFile;

/// Dateiauswahl und Zwischenablage des Betriebssystems. Tests ersetzen sie durch eine Attrappe.
abstract interface class FileService {
  /// Lässt den Nutzer Dateien zum Senden wählen. Leer heißt: abgebrochen.
  Future<List<PickedFile>> pickFiles();

  /// Ob es eine Galerie und eine Kamera-App gibt, also am Handy.
  bool get hasGallery;

  /// Fotos und Videos aus der Galerie. Die App sieht nur die gewählten.
  Future<List<PickedFile>> pickMedia();

  /// Ein neues Foto. `null` heißt: abgebrochen.
  Future<PickedFile?> takePhoto();

  /// Bereitet Dateien vor, die jemand ins Fenster gezogen hat. Ordner fallen
  /// weg.
  Future<List<PickedFile>> fromPaths(List<String> paths);

  /// Dateien aus der Zwischenablage. Ein Bild, das kein Text begleitet, wird
  /// zu einer neuen Datei. Leer heißt: Dort liegt Text oder nichts.
  Future<List<PickedFile>> fromClipboard();

  /// Entfernt eine Datei, die [fromClipboard] angelegt hat.
  Future<void> discard(PickedFile file);

  /// Liefert den Pfad, unter dem ein Anhang gespeichert werden soll,
  /// oder `null`, wenn der Nutzer abbricht.
  Future<String?> pickSaveTarget(String suggestedName);
}

/// So heißt der Ordner für ein eingefügtes Bild.
const _pasteFolder = 'simul-bild-';

/// Größte Bilddatei, deren Maße vor dem Senden ermittelt werden.
const _maxProbeBytes = 30 * 1024 * 1024;

class SystemFileService implements FileService {
  const SystemFileService();

  @override
  Future<List<PickedFile>> pickFiles() async {
    final files = await openFiles();
    return [for (final file in files) await _measure(file)];
  }

  @override
  bool get hasGallery => Platform.isAndroid || Platform.isIOS;

  @override
  Future<List<PickedFile>> pickMedia() async {
    final files = await ImagePicker().pickMultipleMedia();
    return [for (final file in files) await _measure(file)];
  }

  @override
  Future<PickedFile?> takePhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.camera);
    return file == null ? null : _measure(file);
  }

  @override
  Future<List<PickedFile>> fromPaths(List<String> paths) async => [
    for (final path in paths)
      if (await FileSystemEntity.isFile(path)) await _measure(XFile(path)),
  ];

  @override
  Future<List<PickedFile>> fromClipboard() async {
    if (hasGallery) return const [];
    final paths = await Pasteboard.files();
    if (paths.isNotEmpty) return fromPaths(paths);
    // Tabellen und Webseiten legen neben den Text oft ein Bild davon.
    if (await Clipboard.hasStrings()) return const [];
    final image = await Pasteboard.image;
    if (image == null || image.isEmpty) return const [];
    final dir = await Directory.systemTemp.createTemp(_pasteFolder);
    final path = '${dir.path}/Bild.png';
    await File(path).writeAsBytes(image);
    final size = await _imageSize(path);
    return [
      PickedFile(
        path: path,
        width: size?.$1,
        height: size?.$2,
        temporary: true,
      ),
    ];
  }

  @override
  Future<void> discard(PickedFile file) async {
    if (!file.temporary) return;
    try {
      await File(file.path).delete();
      await File(file.path).parent.delete();
    } on FileSystemException {
      // Den Rest räumt das Betriebssystem aus seinem Zwischenordner.
    }
  }

  Future<PickedFile> _measure(XFile file) async {
    final picked = PickedFile(path: file.path);
    if (picked.isVideo) return measureVideo(file.path);
    if (!picked.isImage) return picked;
    final size = await _imageSize(file.path);
    return PickedFile(path: file.path, width: size?.$1, height: size?.$2);
  }

  Future<(int, int)?> _imageSize(String path) async {
    try {
      final file = File(path);
      if (await file.length() > _maxProbeBytes) return null;
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final size = (descriptor.width, descriptor.height);
      descriptor.dispose();
      buffer.dispose();
      return size;
    } catch (_) {
      // Kein lesbares Bild: als gewöhnliche Datei senden.
      return null;
    }
  }

  @override
  Future<String?> pickSaveTarget(String suggestedName) async {
    final safeName = _safeName(suggestedName);
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      final location = await getSaveLocation(suggestedName: safeName);
      return location?.path;
    }
    // Auf Mobilgeräten ohne Dialog in den Ordner der App.
    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    await dir.create(recursive: true);
    return _freePath(dir, safeName);
  }
}

/// Entfernt Pfadanteile aus einem Dateinamen, den die Gegenseite vorgibt.
String _safeName(String name) {
  final base = name.split(RegExp(r'[/\\]')).last.trim();
  final cleaned = base.replaceAll(RegExp(r'[\x00-\x1f:*?"<>|]'), '_');
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'Datei';
  return cleaned;
}

/// Ein noch nicht vergebener Pfad, damit nichts überschrieben wird.
Future<String> _freePath(Directory dir, String name) async {
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final extension = dot > 0 ? name.substring(dot) : '';
  var candidate = '${dir.path}/$name';
  for (var i = 1; await File(candidate).exists(); i++) {
    candidate = '${dir.path}/$stem ($i)$extension';
  }
  return candidate;
}

final fileServiceProvider = Provider<FileService>(
  (ref) => const SystemFileService(),
);
