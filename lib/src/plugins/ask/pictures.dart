import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Lässt Bilder wählen und hängt sie an [images], höchstens [max].
Future<List<CardImage>> addPictures(
  BuildContext context,
  PluginHost host,
  List<CardImage> images, {
  required int max,
}) async {
  var all = images;
  await attempt(context, () async {
    all = [...images, ...await host.pickImages()];
  });
  if (all.length > max && context.mounted) {
    showNote(context, 'Es passen höchstens $max Bilder dazu.');
  }
  return all.take(max).toList();
}

/// Gewählte Bilder vor dem Senden, jedes lässt sich wieder entfernen.
class PickedPictures extends StatelessWidget {
  const PickedPictures({
    super.key,
    required this.host,
    required this.images,
    required this.onChanged,
    this.showsPapers = false,
  });

  final PluginHost host;
  final List<CardImage> images;
  final ValueChanged<List<CardImage>> onChanged;

  /// Auf den Bildern steht leicht etwas Vertrauliches.
  final bool showsPapers;

  @override
  Widget build(BuildContext context) => images.isEmpty
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, image) in images.indexed)
                  _Picked(
                    key: Key('picked-$i'),
                    host: host,
                    image: image,
                    onRemove: () => onChanged([...images]..removeAt(i)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              showsPapers
                  ? 'Verdecke vorher Namen, Adressen, Konto- und Aktenzeichen. '
                        'Den Aufnahmeort entfernt Simul.'
                  : 'Sieh nach, ob Gesichter, Namen oder Adressen zu sehen '
                        'sind. Den Aufnahmeort entfernt Simul.',
              key: const Key('picture-advice'),
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        );
}

class _Picked extends StatelessWidget {
  const _Picked({
    super.key,
    required this.host,
    required this.image,
    required this.onRemove,
  });

  final PluginHost host;
  final CardImage image;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(context.skin.controlRadius),
    child: SizedBox.square(
      dimension: 88,
      child: Stack(
        fit: StackFit.expand,
        children: [
          switch (image) {
            NewImage(:final bytes) => Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheHeight: 264,
              errorBuilder: (_, _, _) =>
                  const NoPicture(icon: Icons.broken_image_outlined),
            ),
            final PluginImage sent => host.picture(sent),
          },
          Align(
            alignment: Alignment.topRight,
            child: IconButton.filledTonal(
              tooltip: 'Bild entfernen',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Bilder einer Karte in einer Reihe. Antippen zeigt sie groß.
class PictureRow extends StatelessWidget {
  const PictureRow({
    super.key,
    required this.host,
    required this.images,
    this.height = 160,
  });

  final PluginHost host;
  final List<PluginImage> images;
  final double height;

  @override
  Widget build(BuildContext context) => images.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            height: height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => Semantics(
                button: true,
                label: 'Bild ${i + 1} von ${images.length} groß zeigen',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    context.skin.controlRadius,
                  ),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        host.picture(images[i]),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: Key('picture-$i'),
                            onTap: () => openPage<void>(
                              context,
                              _Viewer(host: host, images: images, first: i),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
}

class _Viewer extends StatefulWidget {
  const _Viewer({
    required this.host,
    required this.images,
    required this.first,
  });

  final PluginHost host;
  final List<PluginImage> images;
  final int first;

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late int _index = widget.first;

  @override
  Widget build(BuildContext context) {
    final count = widget.images.length;
    return Scaffold(
      appBar: AppBar(
        title: Text('Bild ${_index + 1} von $count'),
        actions: [
          if (count > 1) ...[
            IconButton(
              tooltip: 'Zurück',
              onPressed: _index > 0 ? () => setState(() => _index--) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Weiter',
              onPressed: _index < count - 1
                  ? () => setState(() => _index++)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ],
      ),
      body: InteractiveViewer(
        key: ValueKey(_index),
        maxScale: 6,
        child: Center(
          child: widget.host.picture(
            widget.images[_index],
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}
