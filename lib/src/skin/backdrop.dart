import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'skin.dart';

/// Hintergrund hinter dem Verlauf, wie ihn der Skin vorgibt. Ohne Vorgabe
/// bleibt [child], wie es ist.
class SkinBackdrop extends StatelessWidget {
  const SkinBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (skin.backdrop != Backdrop.rain) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: GlyphRain(
                key: const Key('glyph-rain'),
                color: skin.accent,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Spalten aus erfundenen Zeichen, die langsam nach unten laufen. Steht still,
/// wenn das System weniger Bewegung wünscht oder die App nicht vorne ist.
class GlyphRain extends StatefulWidget {
  const GlyphRain({super.key, required this.color});

  final Color color;

  @override
  State<GlyphRain> createState() => _GlyphRainState();
}

class _GlyphRainState extends State<GlyphRain> with WidgetsBindingObserver {
  /// Zehn Bilder je Sekunde genügen: Die Zeichen springen ohnehin.
  static const _step = Duration(milliseconds: 100);

  final _frame = ValueNotifier<int>(400);
  Timer? _timer;
  bool _awake = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _awake = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _awake = state == AppLifecycleState.resumed;
    _schedule();
  }

  void _schedule() {
    final run =
        _awake &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (!run) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(_step, (_) => _frame.value++);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _RainPainter(_frame, widget.color)),
  );
}

class _RainPainter extends CustomPainter {
  _RainPainter(this.frame, this.color) : super(repaint: frame);

  final ValueNotifier<int> frame;
  final Color color;

  static const _cell = Size(18, 22);
  static const _trail = 16;

  /// Eigene Zeichen aus wenigen Strichen, damit keine Schrift nötig ist.
  static final List<Path> _glyphs = List.generate(28, (n) {
    final random = Random(n * 7 + 3);
    Offset point() =>
        Offset(2.0 + random.nextInt(3) * 5, 3.0 + random.nextInt(4) * 5);
    final path = Path();
    for (var i = 0; i < 3; i++) {
      final from = point();
      var to = point();
      if (to == from) to = from.translate(0, from.dy > 10 ? -5 : 5);
      path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
    }
    return path;
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final rows = (size.height / _cell.height).ceil() + 1;
    final columns = (size.width / _cell.width).ceil();
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4;
    for (var x = 0; x < columns; x++) {
      final random = Random(x * 7919);
      // Nicht jede Spalte ist besetzt, jede hat ihre eigene Geschwindigkeit.
      if (random.nextInt(5) == 0) continue;
      final pace = 1 + random.nextInt(3);
      final cycle = rows + _trail + random.nextInt(rows + 1);
      final head = (frame.value ~/ pace + random.nextInt(cycle)) % cycle;
      for (var i = 0; i < _trail; i++) {
        final y = head - i;
        if (y < 0 || y >= rows) continue;
        final strength = i == 0 ? 0.5 : 0.28 * (1 - i / _trail);
        paint.color = (i == 0 ? Color.lerp(color, Colors.white, 0.6)! : color)
            .withValues(alpha: strength);
        // Ab und zu wechselt ein Zeichen, während es verblasst.
        final glyph = (x * 31 + y * 17 + frame.value ~/ (23 + y % 7)) % 28;
        canvas
          ..save()
          ..translate(x * _cell.width, y * _cell.height)
          ..drawPath(_glyphs[glyph], paint)
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.color != color;
}
