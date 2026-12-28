import 'package:material_ui/material_ui.dart';

import '../api.dart';

/// Ein Foto groß, mit Wischen zum nächsten.
class PhotoView extends StatefulWidget {
  const PhotoView({
    super.key,
    required this.host,
    required this.title,
    required this.images,
    required this.start,
  });

  final PluginHost host;
  final String title;
  final List<PluginImage> images;
  final int start;

  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> {
  late final _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) => _pages.animateToPage(
    _index + step,
    duration: MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 1)
        : const Duration(milliseconds: 200),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        [
          if (widget.title.isNotEmpty) widget.title,
          '${_index + 1} von ${widget.images.length}',
        ].join(' · '),
      ),
      actions: [
        IconButton(
          tooltip: 'Zurück',
          onPressed: _index > 0 ? () => _go(-1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          key: const Key('photo-next'),
          tooltip: 'Weiter',
          onPressed: _index < widget.images.length - 1 ? () => _go(1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
    body: PageView(
      controller: _pages,
      onPageChanged: (index) => setState(() => _index = index),
      children: [
        for (final image in widget.images)
          InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: widget.host.picture(image, fit: BoxFit.contain),
            ),
          ),
      ],
    ),
  );
}
