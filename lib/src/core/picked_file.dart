import '../rust/api/account.dart' show PreviewPicture;

/// Eine zum Senden gewählte Datei.
class PickedFile {
  const PickedFile({
    required this.path,
    this.width,
    this.height,
    this.duration,
    this.preview,
    this.temporary = false,
  });

  final String path;

  /// Maße in Pixeln, falls die Datei ein Bild oder Video ist.
  final int? width;
  final int? height;

  /// Länge eines Videos.
  final Duration? duration;

  /// Bild aus einem Video, das die anderen vor dem Abspielen sehen.
  final PreviewPicture? preview;

  /// Simul hat die Datei nur zum Senden angelegt, etwa für ein eingefügtes
  /// Bild. Danach räumt `FileService.discard` sie weg.
  final bool temporary;

  String get name => path.split(RegExp(r'[/\\]')).last;

  String get _extension => name.split('.').last.toLowerCase();

  bool get isImage => imageExtensions.contains(_extension);

  bool get isVideo => videoExtensions.contains(_extension);
}

const imageExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};

/// Endungen, unter denen Videos gesendet und abgespielt werden.
const videoExtensions = {
  'mp4',
  'm4v',
  'mov',
  'webm',
  'mkv',
  'avi',
  'mpg',
  'mpeg',
  '3gp',
  'ogv',
  'wmv',
  'flv',
};
