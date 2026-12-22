import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'call_media.dart';

/// Die Bilder eines Anrufs. Bekommt nur Daten und Rückrufe, wie jeder
/// Baustein der Oberfläche (docs/bausteine.md).
class CallStage extends StatelessWidget {
  const CallStage({
    super.key,
    required this.videos,
    required this.nameOf,
    required this.expanded,
    required this.onToggleExpanded,
  });

  final List<CallVideo> videos;
  final String Function(CallVideo video) nameOf;

  /// Die Bilder füllen das ganze Fenster.
  final bool expanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      key: const Key('call-stage'),
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(padding: const EdgeInsets.all(6), child: _arrange()),
          Positioned(
            top: 10,
            right: 10,
            child: IconButton.filled(
              key: const Key('call-stage-expand'),
              tooltip: expanded ? 'Verkleinern' : 'Groß anzeigen',
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
                focusColor: skin.accent,
              ),
              onPressed: onToggleExpanded,
              icon: Icon(expanded ? Icons.fullscreen_exit : Icons.fullscreen),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(CallVideo video) => _VideoTile(
    key: Key('call-video-${video.id}'),
    video: video,
    name: nameOf(video),
  );

  Widget _arrange() {
    // Ein geteilter Bildschirm eines anderen braucht den Platz am meisten.
    final screen = videos.where((v) => v.screen && !v.own).firstOrNull;
    if (screen != null) {
      final rest = videos.where((v) => v != screen).toList();
      return _mainAndRest(screen, rest);
    }
    final others = videos.where((v) => !v.own).toList();
    final own = videos.where((v) => v.own).toList();
    if (others.length == 1 && own.length == 1) {
      // Zu zweit: der andere groß, man selbst klein in der Ecke.
      return LayoutBuilder(
        builder: (context, box) {
          final width = (box.maxWidth * 0.24).clamp(72.0, 220.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              _tile(others.single),
              Positioned(
                right: 8,
                bottom: 8,
                width: width,
                height: width * 9 / 16,
                child: _tile(own.single),
              ),
            ],
          );
        },
      );
    }
    return _grid(videos);
  }

  Widget _mainAndRest(CallVideo main, List<CallVideo> rest) {
    if (rest.isEmpty) return _tile(main);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight;
        final side = wide
            ? (box.maxWidth * 0.2).clamp(80.0, 240.0)
            : (box.maxHeight * 0.2).clamp(60.0, 160.0);
        return Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _tile(main)),
            SizedBox(
              width: wide ? side : null,
              height: wide ? null : side,
              child: ListView(
                scrollDirection: wide ? Axis.vertical : Axis.horizontal,
                children: [
                  for (final video in rest)
                    AspectRatio(aspectRatio: 16 / 9, child: _tile(video)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _grid(List<CallVideo> videos) => LayoutBuilder(
    builder: (context, box) {
      final columns = _bestColumns(videos.length, box.maxWidth, box.maxHeight);
      final rows = (videos.length / columns).ceil();
      return Column(
        children: [
          for (var row = 0; row < rows; row++)
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final video in videos.skip(row * columns).take(columns))
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: _tile(video),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );

  /// Die Spaltenzahl, bei der 16:9-Bilder am größten werden.
  static int _bestColumns(int count, double width, double height) {
    var best = 1;
    var bestWidth = 0.0;
    for (var columns = 1; columns <= count; columns++) {
      final rows = (count / columns).ceil();
      final byHeight = height / rows * 16 / 9;
      final tile = width / columns < byHeight ? width / columns : byHeight;
      if (tile > bestWidth) {
        bestWidth = tile;
        best = columns;
      }
    }
    return best;
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({super.key, required this.video, required this.name});

  final CallVideo video;
  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(3),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF1B1D22)),
          video.view(),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    video.screen ? '$name (Bildschirm)' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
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
