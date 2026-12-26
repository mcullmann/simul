import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/api.dart';
import 'services.dart';

/// Ein Bild in Immich. Mehr als die Kennung und den Namen braucht die Auswahl
/// nicht, Aufnahmeort und Personen fragt sie gar nicht erst ab.
class ImmichImage {
  const ImmichImage(this.id, this.name);

  static ImmichImage? read(Object? json) => switch (json) {
    {
      'id': final String id,
      'type': 'IMAGE',
      'originalFileName': final String name,
    } =>
      ImmichImage(id, name),
    _ => null,
  };

  final String id;
  final String name;
}

/// Bilder und Alben eines Immich, nur lesend.
class ImmichLibrary {
  const ImmichLibrary(this._ask);

  final Future<ServiceAnswer> Function(ServiceRequest request) _ask;

  static const pageSize = 60;

  Future<ServiceAnswer> _checked(ServiceRequest request) async {
    final answer = await _ask(request);
    if (answer.ok) return answer;
    throw PluginException(
      answer.status == 403
          ? 'Dem Schlüssel fehlen Rechte. Nötig sind asset.read, asset.view '
                'und album.read.'
          : 'Immich konnte das nicht beantworten (${answer.status})',
    );
  }

  /// Alben als (Kennung, Name).
  Future<List<(String, String)>> albums() async {
    final answer = await _checked(const ServiceRequest('albums'));
    return [
      if (answer.json case final List<dynamic> all)
        for (final album in all)
          if (album case {
            'id': final String id,
            'albumName': final String name,
          })
            (id, name.isEmpty ? 'Ohne Namen' : name),
    ]..sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
  }

  /// Eine Seite Bilder, das Neueste zuerst, und die Nummer der nächsten. Mit
  /// [words] sucht Immich nach dem, was zu sehen ist. Archiviertes und
  /// Gesperrtes bleibt außen vor.
  Future<(List<ImmichImage>, int?)> images({
    String words = '',
    String? album,
    int page = 1,
  }) async {
    final answer = await _checked(
      ServiceRequest.json(
        'POST',
        words.isEmpty ? 'search/metadata' : 'search/smart',
        {
          'type': 'IMAGE',
          'visibility': 'timeline',
          'page': page,
          'size': pageSize,
          if (words.isNotEmpty) 'query': words,
          if (album != null) 'albumIds': [album],
        },
      ),
    );
    return switch (answer.json) {
      {'assets': {'items': final List<dynamic> items} && final assets} => (
        [for (final item in items) ?ImmichImage.read(item)],
        int.tryParse('${assets['nextPage']}'),
      ),
      _ => throw const PluginException('Immich antwortet nicht verständlich'),
    };
  }

  /// Das Bild in verkleinerter Fassung: `thumbnail` für die Übersicht,
  /// `preview` zum Verwenden. Beide berechnet Immich neu.
  Future<Uint8List> load(ImmichImage image, {bool preview = false}) async =>
      (await _checked(
        ServiceRequest(
          'assets/${Uri.encodeComponent(image.id)}/thumbnail',
          query: {'size': preview ? 'preview' : 'thumbnail'},
        ),
      )).bytes;
}

/// Woher ein Bild kommen soll, wenn ein Immich verbunden ist.
enum PictureSource { device, immich }

/// Fragt nach der Quelle. Bei Immich steht dessen Kennung dabei.
Future<(PictureSource, String?)?> askPictureSource(
  BuildContext context,
  List<ServiceConnection> services,
) => showDialog<(PictureSource, String?)>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const Text('Bilder wählen'),
    children: [
      SimpleDialogOption(
        key: const Key('pictures-device'),
        onPressed: () => Navigator.pop(context, (PictureSource.device, null)),
        child: const MenuLine(Icons.photo_outlined, 'Von diesem Gerät'),
      ),
      for (final service in services)
        SimpleDialogOption(
          key: Key('pictures-${service.id}'),
          onPressed: () =>
              Navigator.pop(context, (PictureSource.immich, service.id)),
          child: MenuLine(Icons.photo_library_outlined, 'Aus ${service.name}'),
        ),
    ],
  ),
);

/// Lässt Bilder aus Immich wählen. Der Bereich bekommt nur die gewählten, als
/// Kopie, und erfährt nicht, dass es Immich gibt.
Future<List<NewImage>> pickFromImmich(
  BuildContext context,
  ServiceConnection service,
) async =>
    await showDialog<List<NewImage>>(
      context: context,
      builder: (_) => _ImmichDialog(service: service),
    ) ??
    const [];

class _ImmichDialog extends ConsumerStatefulWidget {
  const _ImmichDialog({required this.service});

  final ServiceConnection service;

  @override
  ConsumerState<_ImmichDialog> createState() => _ImmichDialogState();
}

class _ImmichDialogState extends ConsumerState<_ImmichDialog> {
  static const _most = 20;

  late final _library = ImmichLibrary(
    (request) =>
        ref.read(servicesProvider.notifier).ask(widget.service.id, request),
  );
  final _words = TextEditingController();
  final _images = <ImmichImage>[];
  final _thumbs = <String, Future<Uint8List>>{};
  final _chosen = <ImmichImage>[];
  List<(String, String)> _albums = const [];
  String? _album;
  int? _next = 1;

  /// Zählt die Suchen, damit eine späte Antwort keine neuere überschreibt.
  int _turn = 0;
  bool _loading = false;
  bool _taking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
    unawaited(_loadAlbums());
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _loadAlbums() async {
    try {
      final albums = await _library.albums();
      if (mounted) setState(() => _albums = albums);
    } on PluginException {
      // Ohne Alben geht es über die Suche.
    }
  }

  Future<void> _search() {
    _turn++;
    setState(() {
      _images.clear();
      _next = 1;
      _loading = false;
    });
    return _more();
  }

  Future<void> _more() async {
    final page = _next;
    if (page == null || _loading) return;
    final turn = _turn;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (found, next) = await _library.images(
        words: _words.text.trim(),
        album: _album,
        page: page,
      );
      if (!mounted || turn != _turn) return;
      _images.addAll(found);
      _next = next;
    } on PluginException catch (error) {
      if (!mounted || turn != _turn) return;
      _error = error.message;
      _next = null;
    }
    setState(() => _loading = false);
  }

  Future<void> _take() async {
    setState(() {
      _taking = true;
      _error = null;
    });
    try {
      final images = <NewImage>[];
      for (final image in _chosen) {
        final bytes = await _library.load(image, preview: true);
        final size = await _sizeOf(bytes);
        if (size == null) {
          throw PluginException('${image.name} lässt sich nicht verwenden');
        }
        images.add(NewImage(bytes, width: size.$1, height: size.$2));
      }
      if (mounted) Navigator.pop(context, images);
    } on PluginException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  void _toggle(ImmichImage image) => setState(() {
    if (_chosen.any((c) => c.id == image.id)) {
      _chosen.removeWhere((c) => c.id == image.id);
    } else if (_chosen.length < _most) {
      _chosen.add(image);
    }
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AlertDialog(
      title: Text(widget.service.name),
      content: SizedBox(
        width: 640,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('immich-search'),
              controller: _words,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: const InputDecoration(
                hintText: 'Was ist zu sehen?',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            if (_albums.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButton<String?>(
                key: const Key('immich-album'),
                isExpanded: true,
                value: _album,
                items: [
                  const DropdownMenuItem(child: Text('Alle Bilder')),
                  for (final (id, name) in _albums)
                    DropdownMenuItem(
                      value: id,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) {
                  _album = id;
                  _search();
                },
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 130,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: _images.length + (_next == null ? 0 : 1),
                itemBuilder: (context, index) {
                  if (index == _images.length) {
                    return Center(
                      child: _loading
                          ? const CircularProgressIndicator()
                          : TextButton(
                              key: const Key('immich-more'),
                              onPressed: _more,
                              child: const Text('Mehr'),
                            ),
                    );
                  }
                  final image = _images[index];
                  return _Thumb(
                    key: Key('immich-${image.id}'),
                    image: image,
                    bytes: _thumbs[image.id] ??= _library.load(image),
                    chosen: _chosen.any((c) => c.id == image.id),
                    onTap: _taking ? null : () => _toggle(image),
                  );
                },
              ),
            ),
            if (_error ??
                    (_images.isEmpty && !_loading ? 'Nichts gefunden' : null)
                case final note?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  note,
                  key: const Key('immich-note'),
                  style: TextStyle(
                    color: _error == null ? skin.textMuted : skin.danger,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('immich-take'),
          onPressed: _chosen.isEmpty || _taking ? null : _take,
          child: Text(
            _taking
                ? 'Lädt …'
                : _chosen.isEmpty
                ? 'Verwenden'
                : '${_chosen.length} verwenden',
          ),
        ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.image,
    required this.bytes,
    required this.chosen,
    required this.onTap,
  });

  final ImmichImage image;
  final Future<Uint8List> bytes;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Semantics(
      button: true,
      selected: chosen,
      label: image.name,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder(
              future: bytes,
              builder: (context, loaded) => switch (loaded.data) {
                final data? => Image.memory(
                  data,
                  fit: BoxFit.cover,
                  cacheWidth: 260,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
                null => ColoredBox(color: skin.surfaceRaised),
              },
            ),
            if (chosen)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: skin.accent, width: 4),
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Icon(Icons.check_circle, color: skin.accent),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<(int, int)?> _sizeOf(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (descriptor.width, descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return size;
  } catch (_) {
    return null;
  }
}
