import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/secret_store.dart';

enum GifKind { gif, sticker }

/// Ein Fund der Suche.
class GifHit {
  const GifHit({
    required this.id,
    required this.title,
    required this.preview,
    required this.previewSize,
    required this.file,
    required this.fileSize,
  });

  final String id;
  final String title;

  /// Kleine Fassung für die Auswahl.
  final Uri preview;
  final (int, int) previewSize;

  /// Die Fassung zum Senden.
  final Uri file;
  final (int, int) fileSize;

  /// Dateiendung der Fassung zum Senden.
  String get extension => file.path.split('.').last.toLowerCase();
}

class GifPage {
  const GifPage(this.hits, {this.hasNext = false});

  final List<GifHit> hits;
  final bool hasNext;
}

/// Der Text ist für die Anzeige gedacht.
class GifException implements Exception {
  const GifException(this.message, {this.badKey = false});

  final String message;

  /// Der Schlüssel fehlt oder wird nicht angenommen.
  final bool badKey;

  @override
  String toString() => message;
}

/// Suche nach GIFs und Stickern. Tests ersetzen sie durch eine Attrappe.
abstract interface class GifService {
  /// Ohne [query] kommt, was gerade beliebt ist.
  Future<GifPage> search(GifKind kind, String query, {int page = 1});

  /// Lädt eine Datei aus einem Fund.
  Future<Uint8List> load(Uri file);
}

/// KLIPY (docs.klipy.com). Der Dienst sieht Suchworte und IP-Adresse, aber
/// weder das Matrix-Konto noch den Chat: Die mögliche Nutzerkennung bleibt weg.
class KlipyService implements GifService {
  KlipyService(this._key, {Uri? base})
    : _base = base ?? Uri.parse('https://api.klipy.com/api/v1');

  final Future<String?> Function() _key;
  final Uri _base;

  static const _timeout = Duration(seconds: 15);
  static const _maxBytes = 12 * 1024 * 1024;

  /// GIFs kann jeder Client anzeigen. Sind sie größer, geht WebP hinaus.
  static const _maxGifBytes = 4 * 1024 * 1024;

  late final HttpClient _client = HttpClient()
    ..connectionTimeout = _timeout
    ..userAgent = 'Simul';

  void close() => _client.close(force: true);

  @override
  Future<GifPage> search(GifKind kind, String query, {int page = 1}) async {
    final key = (await _key())?.trim() ?? '';
    if (key.isEmpty) {
      throw const GifException(
        'Für die Suche fehlt noch der KLIPY-Schlüssel.',
        badKey: true,
      );
    }
    final text = query.trim();
    final uri = _base.replace(
      pathSegments: [
        ..._base.pathSegments,
        key,
        kind == GifKind.gif ? 'gifs' : 'stickers',
        text.isEmpty ? 'trending' : 'search',
      ],
      queryParameters: {
        if (text.isNotEmpty) 'q': text,
        'page': '$page',
        'per_page': '24',
        'content_filter': 'medium',
        'format_filter': 'gif,webp',
        'locale': 'de',
      },
    );
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(await _get(uri, api: true)));
    } on FormatException {
      throw const GifException('KLIPY antwortet gerade nicht verständlich.');
    }
    if (json case {'data': {'data': final List<dynamic> items} && final data}) {
      return GifPage([
        for (final item in items) ?_read(item),
      ], hasNext: data['has_next'] == true);
    }
    throw const GifException('KLIPY antwortet gerade nicht verständlich.');
  }

  GifHit? _read(Object? item) {
    // Zwischen den Funden kann Werbung stehen, die bleibt weg.
    if (item case {'type': 'ad'}) return null;
    if (item case {
      'slug': final String slug,
      'file': final Map<String, dynamic> file,
    }) {
      final preview =
          _variant(file, const ['sm', 'xs', 'md'], 'webp') ??
          _variant(file, const ['sm', 'xs', 'md'], 'gif');
      final gif = _variant(file, const ['md', 'sm'], 'gif');
      final webp = _variant(file, const ['md', 'sm'], 'webp');
      final send = gif != null && (gif.bytes <= _maxGifBytes || webp == null)
          ? gif
          : webp;
      if (preview == null || send == null) return null;
      return GifHit(
        id: slug,
        title: switch (item) {
          {'title': final String title} when title.trim().isNotEmpty =>
            title.trim(),
          _ => 'GIF',
        },
        preview: preview.uri,
        previewSize: preview.size,
        file: send.uri,
        fileSize: send.size,
      );
    }
    return null;
  }

  ({Uri uri, (int, int) size, int bytes})? _variant(
    Map<String, dynamic> file,
    List<String> sizes,
    String format,
  ) {
    for (final size in sizes) {
      final formats = file[size];
      if (formats is! Map<String, dynamic>) continue;
      if (formats[format]
          case {
            'url': final String url,
            'width': final num width,
            'height': final num height,
          }
          when width > 0 && height > 0) {
        final uri = Uri.tryParse(url);
        if (uri == null || !_trusted(uri)) continue;
        final bytes = (formats[format] as Map<String, dynamic>)['size'];
        return (
          uri: uri,
          size: (width.round(), height.round()),
          bytes: bytes is num ? bytes.round() : 0,
        );
      }
    }
    return null;
  }

  /// Bilder kommen nur von KLIPY selbst, damit keine Antwort Simul dazu
  /// bringt, beliebige Adressen abzurufen.
  bool _trusted(Uri uri) =>
      uri.origin == _base.origin ||
      uri.scheme == 'https' &&
          (uri.host == 'klipy.com' || uri.host.endsWith('.klipy.com'));

  @override
  Future<Uint8List> load(Uri file) {
    if (!_trusted(file)) {
      throw const GifException('Diese Adresse gehört nicht zu KLIPY.');
    }
    return _get(file);
  }

  Future<Uint8List> _get(Uri uri, {bool api = false}) async {
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        unawaited(response.drain<void>().catchError((_) {}));
        throw switch (response.statusCode) {
          401 || 403 || 404 when api => const GifException(
            'KLIPY nimmt den Schlüssel nicht an.',
            badKey: true,
          ),
          429 => const GifException(
            'Zu viele Suchen in kurzer Zeit. Ein Testschlüssel erlaubt 100 '
            'in der Stunde.',
          ),
          _ => const GifException('KLIPY hat gerade eine Störung.'),
        };
      }
      final bytes = BytesBuilder(copy: false);
      await for (final part in response.timeout(_timeout)) {
        bytes.add(part);
        if (bytes.length > _maxBytes) {
          throw const GifException('Die Datei ist zu groß.');
        }
      }
      return bytes.takeBytes();
      // Fehlertexte von `dart:io` enthalten die Adresse und damit den
      // Schlüssel. Sie dürfen nicht nach außen.
    } on IOException {
      throw const GifException('KLIPY ist nicht erreichbar.');
    } on TimeoutException {
      throw const GifException('KLIPY ist nicht erreichbar.');
    }
  }
}

/// Der KLIPY-Schlüssel, getrennt von der Sitzung.
final gifKeyStoreProvider = FutureProvider<SecretStore>((ref) async {
  final dir = await ref.watch(appDirProvider.future);
  return KeyringSecretStore(
    name: 'klipy',
    fallbackFile: File('${dir.path}/klipy.key'),
  );
});

final gifServiceProvider = Provider<GifService>((ref) {
  final service = KlipyService(
    () async => (await ref.read(gifKeyStoreProvider.future)).read(),
  );
  ref.onDispose(service.close);
  return service;
});

/// Bilder der Auswahl, solange sie offen ist.
final gifPreviewProvider = FutureProvider.autoDispose.family<Uint8List, Uri>(
  (ref, uri) => ref.watch(gifServiceProvider).load(uri),
  retry: (_, _) => null,
);
