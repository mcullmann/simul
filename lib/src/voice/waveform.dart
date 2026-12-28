import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Lautstärkeverlauf als Balken. Der Teil bis [progress] ist gefüllt.
class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    required this.levels,
    required this.color,
    this.progress = 1,
    this.alignEnd = false,
  });

  /// Werte von 0 bis 1.
  final List<double> levels;
  final Color color;
  final double progress;

  /// Zeigt nur die neuesten Werte und beginnt rechts, für laufende Aufnahmen.
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _WaveformPainter(levels, color, progress, alignEnd),
    size: Size.infinite,
  );
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter(this.levels, this.color, this.progress, this.alignEnd);

  static const _bar = 3.0;
  static const _step = 5.0;

  final List<double> levels;
  final Color color;
  final double progress;
  final bool alignEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final count = (size.width / _step).floor();
    if (count <= 0) return;
    final played = Paint()..color = color;
    final open = Paint()..color = color.withValues(alpha: 0.35);
    for (var i = 0; i < count; i++) {
      final double level;
      if (alignEnd) {
        final index = levels.length - count + i;
        if (index < 0) continue;
        level = levels[index];
      } else {
        level = levels.isEmpty ? 0 : levels[i * levels.length ~/ count];
      }
      final height = math.max(_bar, level.clamp(0.0, 1.0) * size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * _step, (size.height - height) / 2, _bar, height),
          const Radius.circular(_bar / 2),
        ),
        (i + 0.5) / count <= progress ? played : open,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.levels != levels ||
      old.color != color ||
      old.progress != progress ||
      old.alignEnd != alignEnd;
}
