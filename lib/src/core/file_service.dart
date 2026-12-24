import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Eine zum Senden gewählte Datei.
class PickedFile {
  const PickedFile({required this.path, this.width, this.height});

  final String path;

  /// Bildmaße, falls die Datei ein Bild ist.
  final int? width;
  final int? height;
}

/// Dateiauswahl des Betriebssystems. Tests ersetzen sie durch eine Attrappe.
abstract interface class FileService {
  /// Lässt den Nutzer Dateien zum Senden wählen. Leer heißt: abgebrochen.
  Future<List<PickedFile>> pickFiles();

  /// Ob es eine Galerie und eine Kamera-App gibt, also am Handy.
  bool get hasGallery;

  /// Fotos und Videos aus der Galerie. Die App sieht nur die gewählten.
  Future<List<PickedFile>> pickMedia();

  /// Ein neues Foto. `null` heißt: abgebrochen.
  Future<PickedFile?> takePhoto();

  /// Liefert den Pfad, unter dem ein Anhang gespeichert werden soll,
  /// oder `null`, wenn der Nutzer abbricht.
  Future<String?> pickSaveTarget(String suggestedName);
}

const _imageExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};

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

  Future<PickedFile> _measure(XFile file) async {
    final size = await _imageSize(file.path);
    return PickedFile(path: file.path, width: size?.$1, height: size?.$2);
  }

  Future<(int, int)?> _imageSize(String path) async {
    final extension = path.split('.').last.toLowerCase();
    if (!_imageExtensions.contains(extension)) return null;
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
