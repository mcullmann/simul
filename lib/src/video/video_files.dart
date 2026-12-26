import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../core/picked_file.dart';
import 'linux_video.dart';

/// Ob [message] ein Video zeigt, allein oder in einem Forenbeitrag.
bool isVideo(MessageInfo message) =>
    message.attachment != null &&
    (message.kind == MessageKind.video ||
        (message.kind == MessageKind.post &&
            (message.attachment!.mime?.startsWith('video/') ?? false)));

/// Die Datei ist kein Video, das Simul öffnet.
class NotAVideo implements Exception {
  const NotAVideo();
}

/// Legt Videos zum Abspielen auf die Platte: Die Spieler der Systeme lesen nur
/// Dateien. Dort liegt das Video entschlüsselt, deshalb bleibt es im Ordner der
/// App und nur, solange es offen ist.
abstract interface class VideoFiles {
  /// [name] nennt der Absender, davon zählt nur die Endung.
  Future<File> open(String roomId, String eventId, String name);

  Future<void> close(File file);

  /// Entfernt, was nach einem Absturz liegen geblieben ist.
  Future<void> clear();
}

class AppVideoFiles implements VideoFiles {
  AppVideoFiles(this._core, this._appDir);

  final MessengerCore _core;
  final Future<Directory> Function() _appDir;

  Future<Directory> _dir() async =>
      Directory('${(await _appDir()).path}/videos');

  @override
  Future<File> open(String roomId, String eventId, String name) async {
    final dir = await _dir();
    await dir.create(recursive: true);
    final given = name.split('.').last.toLowerCase();
    // Der Name kommt von der Gegenseite, übernommen wird nur die Endung.
    final extension = videoExtensions.contains(given) ? given : 'mp4';
    final random = Random.secure();
    final stem = [
      for (var i = 0; i < 8; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final file = File('${dir.path}/$stem.$extension');
    try {
      await _core.saveAttachment(roomId, eventId, file.path);
      if (!await isVideoFile(file)) throw const NotAVideo();
      return file;
    } catch (_) {
      await close(file);
      rethrow;
    }
  }

  @override
  Future<void> close(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Schon weg. Sonst räumt der nächste Start auf.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final dir = await _dir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // Nicht wichtig genug, um den Start aufzuhalten.
    }
  }
}

/// Prüft den Anfang der Datei mit [looksLikeVideo].
Future<bool> isVideoFile(File file) async {
  final reader = await file.open();
  try {
    return looksLikeVideo(await reader.read(200));
  } finally {
    await reader.close();
  }
}

/// Prüft den Anfang der Datei. Ein als Video verschicktes Abspielverzeichnis
/// würde den Spieler sonst fremde Adressen aufrufen lassen und so verraten, wer
/// es wann öffnet.
bool looksLikeVideo(Uint8List head) {
  bool at(int offset, List<int> bytes) =>
      head.length >= offset + bytes.length &&
      Iterable<int>.generate(bytes.length)
          .every((i) => head[offset + i] == bytes[i]);
  bool text(int offset, String value) => at(offset, value.codeUnits);
  return const [
        'ftyp',
        'moov',
        'mdat',
        'wide',
        'free',
        'skip',
      ].any((box) => text(4, box)) ||
      // Matroska und WebM.
      at(0, const [0x1a, 0x45, 0xdf, 0xa3]) ||
      (text(0, 'RIFF') && text(8, 'AVI ')) ||
      text(0, 'OggS') ||
      text(0, 'FLV') ||
      // MPEG als Programm- und als Transportstrom.
      at(0, const [0, 0, 1, 0xba]) ||
      (at(0, const [0x47]) && at(188, const [0x47])) ||
      // Windows Media.
      at(0, const [0x30, 0x26, 0xb2, 0x75]);
}

final videoFilesProvider = Provider<VideoFiles>(
  (ref) => AppVideoFiles(
    ref.watch(coreProvider),
    () => ref.read(appDirProvider.future),
  ),
);

/// Längste Seite des Vorschaubilds.
const _previewSide = 800;

/// Ermittelt Maße, Dauer und wo es geht ein Vorschaubild. Lässt sich das Video
/// hier nicht lesen, geht es ohne diese Angaben auf die Reise.
Future<PickedFile> measureVideo(String path) async {
  final plain = PickedFile(path: path);
  VideoPlayerController? controller;
  try {
    if (!await isVideoFile(File(path))) return plain;
    if (VideoPlayerPlatform.instance case final LinuxVideoPlayer linux) {
      return await linux.inspect(path, maxSide: _previewSide);
    }
    controller = VideoPlayerController.file(File(path));
    await controller.initialize().timeout(const Duration(seconds: 10));
    final value = controller.value;
    // Handys melden Hochkantvideos liegend und die Drehung dazu.
    final turned = value.rotationCorrection % 180 != 0;
    final size = turned ? value.size.flipped : value.size;
    return PickedFile(
      path: path,
      width: size.width.round(),
      height: size.height.round(),
      duration: value.duration,
    );
  } on Exception {
    return plain;
  } finally {
    await controller?.dispose();
  }
}

/// Was der Nutzer liest, wenn ein Video nicht läuft.
String videoError(Object error) => switch (error) {
  CoreException(:final message) => message,
  PlatformException(code: 'codec') =>
    'Diesem Rechner fehlt der Decoder für dieses Video. '
        'Unter Debian und Ubuntu bringt ihn das Paket gstreamer1.0-libav.',
  _ => 'Das Video lässt sich hier nicht abspielen',
};
