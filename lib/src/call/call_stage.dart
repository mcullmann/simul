import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../voicechannel/voice_people.dart' show voiceGreen;
import 'call_media.dart';

/// Die Bilder eines Anrufs. Bekommt nur Daten und Rückrufe, wie jeder
/// Baustein der Oberfläche (docs/bausteine.md).
class CallStage extends StatefulWidget {
  const CallStage({
    super.key,
    required this.videos,
    required this.nameOf,
    required this.people,
    required this.hands,
    required this.expanded,
    required this.onToggleExpanded,
    this.grid = false,
    this.onPerson,
  });

  final List<CallVideo> videos;
  final String Function(CallVideo video) nameOf;

  /// Was bei wem zu hören ist, nach Matrix-ID.
  final Map<String, CallPerson> people;

  /// Wer die Hand gehoben hat.
  final List<String> hands;

  /// Die Bilder füllen das ganze Fenster.
  final bool expanded;
  final VoidCallback onToggleExpanded;

  /// Auch zu zweit alle gleich groß, wie in einem Sprachkanal.
  final bool grid;

  /// Rechtsklick oder langer Druck auf einen anderen Teilnehmer.
  final void Function(CallVideo video)? onPerson;

  @override
  State<CallStage> createState() => _CallStageState();
}

class _CallStageState extends State<CallStage> {
  /// Das Bild, das der Nutzer groß haben will.
  String? _pinned;

  List<CallVideo> get videos => widget.videos;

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
              tooltip: widget.expanded ? 'Verkleinern' : 'Groß anzeigen',
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
                focusColor: skin.accent,
              ),
              onPressed: widget.onToggleExpanded,
              icon: Icon(
                widget.expanded ? Icons.fullscreen_exit : Icons.fullscreen,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(CallVideo video, {bool main = false}) => _VideoTile(
    key: Key('call-video-${video.id}'),
    video: video,
    name: widget.nameOf(video),
    // Am geteilten Bildschirm hat das nichts zu suchen.
    person: video.screen ? null : widget.people[video.userId],
    hand: !video.screen && widget.hands.contains(video.userId),
    // Bei nur einem Bild gibt es nichts auszuwählen.
    onTap: videos.length < 2
        ? null
        : () => setState(() => _pinned = _pinned == video.id ? null : video.id),
    onMenu: video.own || widget.onPerson == null
        ? null
        : () => widget.onPerson!(video),
    pinned: _pinned == video.id,
    main: main,
  );

  Widget _arrange() {
    // Ein geteilter Bildschirm eines anderen braucht den Platz am meisten.
    // Was der Nutzer angetippt hat, geht aber vor.
    final screen =
        videos.where((v) => v.id == _pinned).firstOrNull ??
        videos.where((v) => v.screen && !v.own).firstOrNull;
    if (screen != null) {
      final rest = videos.where((v) => v != screen).toList();
      return _mainAndRest(screen, rest);
    }
    final others = videos.where((v) => !v.own).toList();
    final own = videos.where((v) => v.own).toList();
    if (!widget.grid && others.length == 1 && own.length == 1) {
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
    if (rest.isEmpty) return _tile(main, main: true);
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
            Expanded(child: _tile(main, main: true)),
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
  const _VideoTile({
    super.key,
    required this.video,
    required this.name,
    required this.person,
    required this.hand,
    required this.onTap,
    required this.onMenu,
    required this.pinned,
    required this.main,
  });

  final CallVideo video;
  final String name;
  final CallPerson? person;
  final bool hand;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;
  final bool pinned;

  /// Das große Bild. Ein Bildschirm lässt sich darin vergrößern.
  final bool main;

  Widget _picture() {
    // Der eigene Bildschirm im eigenen Fenster wäre ein endloser Spiegel.
    if (video.own && video.screen) {
      return const Center(
        child: Icon(
          Icons.screen_share_outlined,
          color: Colors.white70,
          size: 40,
        ),
      );
    }
    if (!main || !video.screen) return video.view();
    return InteractiveViewer(
      key: Key('call-zoom-${video.id}'),
      maxScale: 5,
      child: video.view(),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(3),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF1B1D22)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onLongPress: onMenu,
            onSecondaryTap: onMenu,
            child: _picture(),
          ),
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (person?.muted ?? false)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.mic_off,
                            color: Colors.white,
                            size: 13,
                          ),
                        ),
                      Flexible(
                        child: EmojiText(
                          video.screen ? '$name (Bildschirm)' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hand)
            Positioned(
              left: 8,
              top: 8,
              child: EmojiText(
                '🖐️',
                key: Key('call-video-hand-${video.userId}'),
                style: const TextStyle(fontSize: 26),
              ),
            ),
          if (person?.speaking ?? false)
            IgnorePointer(
              child: DecoratedBox(
                key: Key('call-speaking-${video.userId}'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: voiceGreen, width: 3),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
