import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../api.dart';
import 'data.dart';

/// Legt Bilder in einer eigenen Immich ab. Gelesen, geändert oder gelöscht wird
/// dort nichts. Bilder auswählen geht über [PluginHost.pickImages].
class Immich {
  const Immich(this.host, this.serviceId);

  final PluginHost host;
  final String serviceId;

  Future<Map<dynamic, dynamic>> _send(ServiceRequest request) async {
    final answer = await host.request(serviceId, request);
    if (!answer.ok) {
      throw PluginException(switch (answer.status) {
        401 || 403 =>
          'Immich erlaubt das nicht. Der Schlüssel braucht asset.upload, '
              'album.create und albumAsset.create.',
        413 => 'Das Bild ist deiner Immich zu groß.',
        final status => 'Immich antwortet mit Fehler $status.',
      });
    }
    return switch (answer.json) {
      final Map<dynamic, dynamic> map => map,
      _ => const <dynamic, dynamic>{},
    };
  }

  static String _id(Map<dynamic, dynamic> json) {
    final id = json.text('id', 60);
    if (!RegExp(r'^[0-9a-fA-F-]{8,60}$').hasMatch(id)) {
      throw const PluginException('Die Antwort von Immich ist nicht lesbar.');
    }
    return id;
  }

  /// Lädt ein Bild hoch und gibt seine Kennung dort zurück. Gibt es dasselbe
  /// Bild schon, ist es dessen Kennung.
  Future<String> upload(Uint8List bytes, {required DateTime taken}) async {
    final (type, ending) = _typeOf(bytes);
    final time = taken.toUtc().toIso8601String();
    // Frei von allem, was das Gerät oder den Kreis erkennen lässt.
    final random = Random.secure();
    final name = [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final edge = 'simul-$name';
    final body = BytesBuilder(copy: false);
    void text(String value) => body.add(utf8.encode(value));
    for (final MapEntry(:key, :value) in {
      // Die ersten zwei verlangt Immich nur bis Version 2.
      'deviceAssetId': name,
      'deviceId': 'simul',
      'fileCreatedAt': time,
      'fileModifiedAt': time,
      'filename': '$name.$ending',
    }.entries) {
      text(
        '--$edge\r\nContent-Disposition: form-data; name="$key"\r\n\r\n'
        '$value\r\n',
      );
    }
    text(
      '--$edge\r\nContent-Disposition: form-data; name="assetData"; '
      'filename="$name.$ending"\r\nContent-Type: $type\r\n\r\n',
    );
    body.add(bytes);
    text('\r\n--$edge--\r\n');
    return _id(
      await _send(
        ServiceRequest(
          'assets',
          method: 'POST',
          headers: {'content-type': 'multipart/form-data; boundary=$edge'},
          body: body.takeBytes(),
        ),
      ),
    );
  }

  Future<String> createAlbum(String name, List<String> assets) async => _id(
    await _send(
      ServiceRequest.json('POST', 'albums', {
        'albumName': name,
        'assetIds': assets,
      }),
    ),
  );

  static (String, String) _typeOf(Uint8List bytes) => switch (bytes) {
    [0x89, 0x50, 0x4E, 0x47, ...] => ('image/png', 'png'),
    [0x47, 0x49, 0x46, ...] => ('image/gif', 'gif'),
    [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => (
      'image/webp',
      'webp',
    ),
    _ => ('image/jpeg', 'jpg'),
  };
}
