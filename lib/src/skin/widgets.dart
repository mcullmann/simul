import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../people/pictures.dart';
import 'skin.dart';

/// Profilbild aus dem Anfangsbuchstaben. Die Farbe folgt aus dem Namen,
/// damit derselbe Chat immer gleich aussieht.
class NameAvatar extends StatelessWidget {
  const NameAvatar({
    super.key,
    required this.name,
    this.picture,
    this.size = 44,
    this.fallbackIcon = Icons.person,
  });

  final String name;

  /// Matrix-Adresse des Bildes. Fehlt es oder lädt es noch, steht der
  /// Anfangsbuchstabe da.
  final String? picture;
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
    final letter = Container(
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
    final picture = this.picture;
    if (picture == null) return letter;
    return Consumer(
      builder: (context, ref, _) {
        final bytes = ref.watch(pictureProvider(picture)).value;
        if (bytes == null) return letter;
        return ClipRRect(
          borderRadius: BorderRadius.circular(
            skin.roundAvatars ? size / 2 : size * 0.28,
          ),
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => letter,
          ),
        );
      },
    );
  }
}

/// Zahl der ungelesenen Nachrichten.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, this.quiet = false});

  final int count;

  /// Zurückhaltend, für stummgeschaltete Chats.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: quiet ? skin.textMuted : skin.accent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: quiet ? skin.surface : skin.onAccent,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Hinweis in einer leeren Liste, auf Wunsch mit einem Knopf.
class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.icon,
    required this.text,
    this.detail,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? detail;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: skin.textMuted),
          const SizedBox(height: 12),
          Text(text, style: TextStyle(color: skin.textMuted)),
          if (detail case final detail?)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
              child: Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ),
          if (action case final action?) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: onAction, child: Text(action)),
          ],
        ],
      ),
    );
  }
}

/// Öffnet ein Menü bei Rechtsklick oder langem Druck auf [child].
class MenuArea extends StatelessWidget {
  const MenuArea({super.key, required this.onMenu, required this.child});

  /// Bekommt die Stelle auf dem Bildschirm. Ohne sie gibt es kein Menü.
  final void Function(Offset position)? onMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onMenu = this.onMenu;
    if (onMenu == null) return child;
    return GestureDetector(
      onSecondaryTapUp: (d) => onMenu(d.globalPosition),
      onLongPressStart: (d) => onMenu(d.globalPosition),
      child: child,
    );
  }
}

/// Die Lage für `showMenu`, damit das Menü an [position] aufgeht.
RelativeRect menuPosition(BuildContext context, Offset position) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return RelativeRect.fromRect(
    position & const Size(1, 1),
    Offset.zero & overlay.size,
  );
}

/// Zeichen und Text eines Menüpunkts.
class MenuLine extends StatelessWidget {
  const MenuLine(this.icon, this.label, {super.key});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      Flexible(child: Text(label)),
    ],
  );
}
