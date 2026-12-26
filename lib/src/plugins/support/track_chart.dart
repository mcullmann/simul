import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Ein Verlauf mit einem Wert je Tag. Lücken bleiben Lücken, es gibt weder
/// Ziellinie noch Bewertung. Antippen oder Überfahren nennt den Wert.
class TrackChart extends StatefulWidget {
  const TrackChart({
    super.key,
    required this.title,
    required this.points,
    required this.from,
    required this.to,
    required this.min,
    required this.max,
    required this.show,
    this.minLabel,
    this.maxLabel,
  });

  final String title;

  /// Der älteste zuerst.
  final List<(DateTime, double)> points;
  final DateTime from;
  final DateTime to;
  final double min;
  final double max;

  /// Ein Wert in Worten.
  final String Function(double value) show;
  final String? minLabel;
  final String? maxLabel;

  @override
  State<TrackChart> createState() => _TrackChartState();
}

class _TrackChartState extends State<TrackChart> {
  DateTime? _day;

  double _x(DateTime day, double width) {
    final span = daysBetween(widget.from, widget.to);
    return _inset +
        (span == 0 ? .5 : daysBetween(widget.from, day) / span) *
            (width - 2 * _inset);
  }

  void _pick(Offset at, double width) {
    if (widget.points.isEmpty) return;
    double away((DateTime, double) p) => (_x(p.$1, width) - at.dx).abs();
    final near = widget.points.reduce((a, b) => away(a) <= away(b) ? a : b);
    if (near.$1 != _day) setState(() => _day = near.$1);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final points = widget.points;
    final chosen =
        points.where((p) => p.$1 == _day).firstOrNull ?? points.lastOrNull;
    final small = TextStyle(color: skin.textMuted, fontSize: 13);
    final read = chosen == null
        ? 'Keine Angaben'
        : '${showDay(chosen.$1, now: widget.to)}: ${widget.show(chosen.$2)}';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(read, style: TextStyle(color: skin.text)),
          const SizedBox(height: 12),
          Semantics(
            label: '${widget.title}, ${points.length} Tage mit Angabe',
            child: LayoutBuilder(
              builder: (context, box) => MouseRegion(
                onHover: (e) => _pick(e.localPosition, box.maxWidth),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => _pick(e.localPosition, box.maxWidth),
                  onHorizontalDragUpdate: (e) =>
                      _pick(e.localPosition, box.maxWidth),
                  child: CustomPaint(
                    size: Size(box.maxWidth, 96),
                    painter: _TrackPainter(
                      points: points,
                      chosen: chosen?.$1,
                      min: widget.min,
                      max: widget.max,
                      x: (day) => _x(day, box.maxWidth),
                      line: skin.accent,
                      grid: skin.divider,
                      ground: skin.surface,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                '${showDay(widget.from, now: widget.to)} bis '
                '${showDay(widget.to, now: widget.to)}',
                style: small,
              ),
              Text(
                'unten ${widget.minLabel ?? widget.show(widget.min)}, '
                'oben ${widget.maxLabel ?? widget.show(widget.max)}',
                style: small,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const _inset = 7.0;

class _TrackPainter extends CustomPainter {
  const _TrackPainter({
    required this.points,
    required this.chosen,
    required this.min,
    required this.max,
    required this.x,
    required this.line,
    required this.grid,
    required this.ground,
  });

  final List<(DateTime, double)> points;
  final DateTime? chosen;
  final double min;
  final double max;
  final double Function(DateTime day) x;
  final Color line;
  final Color grid;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    double y(double value) {
      final part = max <= min ? .5 : (value - min) / (max - min);
      return size.height -
          _inset -
          part.clamp(0, 1) * (size.height - 2 * _inset);
    }

    final rule = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final value in [min, max]) {
      canvas.drawLine(Offset(0, y(value)), Offset(size.width, y(value)), rule);
    }
    final stroke = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = line;
    final ring = Paint()..color = ground;
    for (final (i, (day, value)) in points.indexed) {
      final here = Offset(x(day), y(value));
      if (i > 0) {
        final (before, old) = points[i - 1];
        // Über Lücken führt keine Linie: Dort weiß niemand, wie es war.
        if (daysBetween(before, day) <= 2) {
          canvas.drawLine(Offset(x(before), y(old)), here, stroke);
        }
      }
    }
    final dense = points.length > 45;
    for (final (day, value) in points) {
      final here = Offset(x(day), y(value));
      if (day == chosen) {
        canvas
          ..drawLine(Offset(here.dx, 0), Offset(here.dx, size.height), rule)
          ..drawCircle(here, 7, ring)
          ..drawCircle(here, 5, fill);
      } else {
        canvas.drawCircle(here, dense ? 1.5 : 3, fill);
      }
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.points != points || old.chosen != chosen || old.line != line;
}
