import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Die Bilder eines Eintrags zum Blättern, Antippen zeigt sie groß.
class Pictures extends StatefulWidget {
  const Pictures({super.key, required this.host, required this.images});

  final PluginHost host;
  final List<PluginImage> images;

  @override
  State<Pictures> createState() => _PicturesState();
}

class _PicturesState extends State<Pictures> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final images = widget.images;
    return ClipRRect(
      borderRadius: BorderRadius.circular(skin.cardRadius),
      child: AspectRatio(
        aspectRatio: 3 / 2,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _Pager(
              count: images.length,
              onChanged: (index) => setState(() => _index = index),
              builder: (i) => Semantics(
                button: true,
                label: 'Bild ${i + 1} von ${images.length} groß ansehen',
                child: GestureDetector(
                  key: Key('picture-$i'),
                  onTap: () => openPage<void>(
                    context,
                    _FullPictures(host: widget.host, images: images, first: i),
                  ),
                  child: widget.host.picture(images[i]),
                ),
              ),
            ),
            if (images.length > 1)
              Positioned(
                right: 10,
                bottom: 10,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: .6),
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        '${_index + 1} von ${images.length}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Seiten mit Knöpfen, weil sich mit der Maus nicht wischen lässt.
class _Pager extends StatefulWidget {
  const _Pager({
    required this.count,
    required this.builder,
    required this.onChanged,
    this.first = 0,
  });

  final int count;
  final int first;
  final Widget Function(int index) builder;
  final ValueChanged<int> onChanged;

  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  late final _pages = PageController(initialPage: widget.first);
  late int _index = widget.first;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(_index + step);
    } else {
      _pages.animateToPage(
        _index + step,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _button(int step, IconData icon, String tooltip) => Align(
    alignment: step < 0 ? Alignment.centerLeft : Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.black.withValues(alpha: .6),
          foregroundColor: Colors.white,
        ),
        onPressed: () => _go(step),
        icon: Icon(icon),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PageView.builder(
        controller: _pages,
        itemCount: widget.count,
        onPageChanged: (index) {
          setState(() => _index = index);
          widget.onChanged(index);
        },
        itemBuilder: (_, i) => widget.builder(i),
      ),
      if (_index > 0) _button(-1, Icons.chevron_left, 'Voriges Bild'),
      if (_index < widget.count - 1)
        _button(1, Icons.chevron_right, 'Nächstes Bild'),
    ],
  );
}

class _FullPictures extends StatefulWidget {
  const _FullPictures({
    required this.host,
    required this.images,
    required this.first,
  });

  final PluginHost host;
  final List<PluginImage> images;
  final int first;

  @override
  State<_FullPictures> createState() => _FullPicturesState();
}

class _FullPicturesState extends State<_FullPictures> {
  late int _index = widget.first;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text('${_index + 1} von ${widget.images.length}'),
    ),
    body: _Pager(
      count: widget.images.length,
      first: widget.first,
      onChanged: (index) => setState(() => _index = index),
      builder: (i) => InteractiveViewer(
        maxScale: 5,
        child: SizedBox.expand(
          child: widget.host.picture(widget.images[i], fit: BoxFit.contain),
        ),
      ),
    ),
  );
}

/// Ausgewählte Bilder beim Bearbeiten: hinzufügen, entfernen, nach vorn holen.
class PictureChoice extends StatelessWidget {
  const PictureChoice({
    super.key,
    required this.host,
    required this.images,
    required this.onChanged,
    this.max = 15,
    this.label = 'Bilder hinzufügen',
  });

  final PluginHost host;
  final List<CardImage> images;
  final ValueChanged<List<CardImage>> onChanged;
  final int max;
  final String label;

  Widget _picture(CardImage image) => switch (image) {
    PluginImage() => host.picture(image),
    NewImage(:final bytes) => Image.memory(
      bytes,
      fit: BoxFit.cover,
      cacheWidth: 300,
      errorBuilder: (_, _, _) => const NoPicture(icon: Icons.image_outlined),
    ),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (images.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, image) in images.indexed)
                SizedBox(
                  width: 120,
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          context.skin.controlRadius,
                        ),
                        child: SizedBox(
                          width: 120,
                          height: 80,
                          child: _picture(image),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (i > 0)
                            IconButton(
                              key: Key('picture-first-$i'),
                              tooltip: 'Als Titelbild',
                              onPressed: () => onChanged([
                                image,
                                ...[...images]..removeAt(i),
                              ]),
                              icon: const Icon(Icons.vertical_align_top),
                            ),
                          IconButton(
                            key: Key('picture-remove-$i'),
                            tooltip: 'Bild entfernen',
                            onPressed: () =>
                                onChanged([...images]..removeAt(i)),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (images.length < max)
        OutlinedButton.icon(
          key: const Key('picture-add'),
          onPressed: () => attempt(context, () async {
            final picked = await host.pickImages();
            if (picked.isNotEmpty && context.mounted) {
              onChanged([...images, ...picked].take(max).toList());
            }
          }),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: Text(label),
        ),
    ],
  );
}
