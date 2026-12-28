import 'dart:convert';
import 'dart:io';

/// Dateien, die jemand selbst mitbringt: Skins und Bereiche. Sie sind klein,
/// größere sind etwas anderes.
const _maxBytes = 64 * 1024;

String readUserFile(File file) {
  if (file.lengthSync() > _maxBytes) {
    throw const FormatException('Datei ist größer als 64 KB.');
  }
  return utf8.decode(file.readAsBytesSync());
}

/// Liest ein JSON-Objekt. Gründe stehen auf Deutsch in der [FormatException].
Map<String, dynamic> parseUserJson(String text) {
  final Object? json;
  try {
    // Manche Editoren unter Windows stellen dem Text ein Zeichen voran.
    json = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on FormatException catch (e) {
    final offset = (e.offset ?? 0).clamp(0, text.length);
    final line = '\n'.allMatches(text.substring(0, offset)).length + 1;
    throw FormatException(
      'Kein gültiges JSON, der Fehler liegt bei Zeile $line.',
    );
  }
  if (json is! Map<String, dynamic>) {
    throw const FormatException('Datei enthält kein JSON-Objekt.');
  }
  return json;
}

/// Alle JSON-Dateien in [dir], nach Namen.
List<File> userJsonFiles(Directory dir) => !dir.existsSync()
    ? const []
    : (dir
          .listSync()
          .whereType<File>()
          .where((e) => e.path.toLowerCase().endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path)));

/// Ein Name, den es in [dir] noch nicht gibt: Eine fremde Datei, die zufällig so
/// heißt, bleibt unberührt.
String freeFileName(Directory dir, String id) {
  var name = '$id.json';
  for (var i = 2; File('${dir.path}/$name').existsSync(); i++) {
    name = '$id-$i.json';
  }
  return name;
}
