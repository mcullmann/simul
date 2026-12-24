import 'package:material_ui/material_ui.dart';

/// Kanten wie in Programmen der Neunziger: hell oben links, dunkel unten
/// rechts wirkt erhaben, umgekehrt vertieft.
void paintBevel(Canvas canvas, Rect rect, Color base, {required bool raised}) {
  final light = Color.lerp(base, const Color(0xFFFFFFFF), 0.75)!;
  final shade = Color.lerp(base, const Color(0xFF000000), 0.4)!;
  final dark = Color.lerp(base, const Color(0xFF000000), 0.8)!;
  void edge(Rect r, Color topLeft, Color bottomRight) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas
      ..drawPath(
        Path()
          ..moveTo(r.left, r.bottom)
          ..lineTo(r.left, r.top)
          ..lineTo(r.right, r.top),
        paint..color = topLeft,
      )
      ..drawPath(
        Path()
          ..moveTo(r.right, r.top)
          ..lineTo(r.right, r.bottom)
          ..lineTo(r.left, r.bottom),
        paint..color = bottomRight,
      );
  }

  final outer = rect.deflate(0.5);
  final inner = rect.deflate(1.5);
  if (raised) {
    edge(outer, light, dark);
    edge(inner, base, shade);
  } else {
    edge(outer, shade, light);
    edge(inner, dark, base);
  }
}

/// Form für Knöpfe, Dialoge und Menüs.
class BevelBorder extends OutlinedBorder {
  const BevelBorder(this.base, {this.raised = true});

  final Color base;
  final bool raised;

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(2);

  @override
  BevelBorder copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(2));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      paintBevel(canvas, rect, base, raised: raised);

  @override
  bool operator ==(Object other) =>
      other is BevelBorder && other.base == base && other.raised == raised;

  @override
  int get hashCode => Object.hash(base, raised);
}

/// Vertiefter Rand für Eingabefelder.
class BevelInputBorder extends OutlineInputBorder {
  const BevelInputBorder(this.base)
    : super(borderRadius: BorderRadius.zero, borderSide: BorderSide.none);

  final Color base;

  @override
  BevelInputBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => this;

  @override
  BevelInputBorder scale(double t) => this;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) => paintBevel(canvas, rect, base, raised: false);

  @override
  bool operator ==(Object other) =>
      other is BevelInputBorder && other.base == base;

  @override
  int get hashCode => base.hashCode;
}
