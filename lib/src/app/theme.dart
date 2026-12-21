import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';

/// Baut aus einem Skin das Material-3-Theme. Das ist die einzige Stelle,
/// an der Skin-Werte auf Material-Bausteine verteilt werden.
ThemeData buildTheme(Skin skin, Color userAccent, Brightness brightness) {
  final t = SkinTokens.resolve(skin, userAccent, brightness);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: t.accent,
        brightness: brightness,
      ).copyWith(
        primary: t.accent,
        onPrimary: t.onAccent,
        surface: t.background,
        onSurface: t.text,
        onSurfaceVariant: t.textMuted,
        surfaceContainerLowest: t.background,
        surfaceContainerLow: t.surface,
        surfaceContainer: t.surface,
        surfaceContainerHigh: t.surfaceRaised,
        surfaceContainerHighest: t.surfaceRaised,
        outline: t.textMuted,
        outlineVariant: t.divider,
        error: t.danger,
      );
  final control = BorderRadius.circular(t.controlRadius);
  final card = BorderRadius.circular(t.cardRadius);
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: skin.fontFamily,
    visualDensity: skin.compact
        ? VisualDensity.compact
        : VisualDensity.standard,
  );
  return base.copyWith(
    extensions: [t],
    scaffoldBackgroundColor: t.background,
    dividerColor: t.divider,
    dividerTheme: DividerThemeData(color: t.divider, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: t.background,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(
        color: t.text,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surfaceRaised,
      hintStyle: TextStyle(color: t.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: control,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: BorderSide(color: t.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: BorderSide(color: t.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: control,
        borderSide: BorderSide(color: t.danger, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: control),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: control),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.background,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: card),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.background,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: card,
        side: BorderSide(color: t.divider),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: control),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent),
  );
}
