import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Die Farbe eines Bereichs, wie sie zu Hell oder Dunkel passt. Plugins nennen
/// einen dunklen, ruhigen Ton; auf dunklem Grund wird er heller, damit Schrift
/// und Symbole darin lesbar bleiben.
Color areaColor(BuildContext context, Color color) =>
    readableAreaColor(color, Theme.of(context).brightness);

Color readableAreaColor(Color color, Brightness brightness) {
  if (brightness == Brightness.light) return color;
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(max(hsl.lightness, 0.64))
      .withSaturation(min(hsl.saturation, 0.42))
      .toColor();
}
