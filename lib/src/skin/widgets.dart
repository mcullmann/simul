import 'package:material_ui/material_ui.dart';

import 'skin.dart';

/// Profilbild aus dem Anfangsbuchstaben. Die Farbe folgt aus dem Namen,
/// damit derselbe Chat immer gleich aussieht.
class NameAvatar extends StatelessWidget {
  const NameAvatar({
    super.key,
    required this.name,
    this.size = 44,
    this.fallbackIcon = Icons.person,
  });

  final String name;
  final double size;
  final IconData fallbackIcon;

  static const _hues = [212.0, 262.0, 334.0, 18.0, 148.0, 186.0, 42.0, 290.0];

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = name.replaceFirst(RegExp(r'^[@#!]'), '');
    final hue = _hues[label.runes.fold<int>(0, (a, b) => a + b) % _hues.length];
    final background = HSLColor.fromAHSL(
      1,
      hue,
      dark ? 0.35 : 0.55,
      dark ? 0.28 : 0.90,
    ).toColor();
    final foreground = HSLColor.fromAHSL(
      1,
      hue,
      dark ? 0.60 : 0.55,
      dark ? 0.82 : 0.34,
    ).toColor();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(
          skin.roundAvatars ? size / 2 : size * 0.28,
        ),
      ),
      child: label.isEmpty
          ? Icon(fallbackIcon, color: foreground, size: size * 0.5)
          : Text(
              label.characters.first.toUpperCase(),
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w600,
                fontSize: size * 0.4,
              ),
            ),
    );
  }
}
