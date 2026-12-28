import 'package:material_ui/material_ui.dart';

import '../skin/bevel.dart';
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
  OutlinedBorder shape(BorderRadius radius, [BorderSide? side]) => t.bevel
      ? BevelBorder(t.surfaceRaised)
      : RoundedRectangleBorder(
          borderRadius: radius,
          side: side ?? BorderSide.none,
        );
  InputBorder input(BorderSide side) => t.bevel
      ? BevelInputBorder(t.surfaceRaised)
      : OutlineInputBorder(borderRadius: control, borderSide: side);
  // Fenster mit Kanten sind durchgehend grau, nicht weiss wie der Verlauf.
  final panel = t.bevel ? t.surfaceRaised : t.background;
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: skin.fontFamily,
    fontFamilyFallback: _similar[skin.fontFamily],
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
      backgroundColor: t.header ?? t.background,
      foregroundColor: t.onHeader ?? t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(
        color: t.onHeader ?? t.text,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.bevel ? t.background : t.surfaceRaised,
      hintStyle: TextStyle(color: t.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: input(BorderSide.none),
      enabledBorder: input(BorderSide.none),
      focusedBorder: input(BorderSide(color: t.accent, width: 1.5)),
      errorBorder: input(BorderSide(color: t.danger)),
      focusedErrorBorder: input(BorderSide(color: t.danger, width: 1.5)),
    ),
    chipTheme: t.bevel
        ? ChipThemeData(
            backgroundColor: panel,
            shape: BevelBorder(t.surfaceRaised),
          )
        : ChipThemeData(
            backgroundColor: t.surfaceRaised,
            selectedColor: Color.alphaBlend(
              t.accent.withValues(alpha: 0.16),
              t.background,
            ),
            secondarySelectedColor: Color.alphaBlend(
              t.accent.withValues(alpha: 0.16),
              t.background,
            ),
            // Ein Rand nur um das Gewählte.
            side: WidgetStateBorderSide.resolveWith(
              (states) => BorderSide(
                width: 1.5,
                color: states.contains(WidgetState.selected)
                    ? t.accent
                    : Colors.transparent,
              ),
            ),
            shape: RoundedRectangleBorder(borderRadius: control),
            showCheckmark: false,
            labelStyle: base.textTheme.labelLarge?.copyWith(
              color: t.text,
              fontWeight: FontWeight.w500,
            ),
            iconTheme: IconThemeData(color: t.accent, size: 18),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          ),
    segmentedButtonTheme: t.bevel
        ? const SegmentedButtonThemeData(
            style: ButtonStyle(
              shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
            ),
          )
        : SegmentedButtonThemeData(
            style: SegmentedButton.styleFrom(
              foregroundColor: t.text,
              selectedForegroundColor: t.text,
              selectedBackgroundColor: Color.alphaBlend(
                t.accent.withValues(alpha: 0.16),
                t.background,
              ),
              side: BorderSide(color: t.divider),
              shape: RoundedRectangleBorder(borderRadius: control),
            ),
          ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.bevel ? t.surfaceRaised : null,
        foregroundColor: t.bevel ? t.text : null,
        shape: shape(control),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        side: BorderSide(color: t.divider),
        shape: shape(control, BorderSide(color: t.divider)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.accent,
      foregroundColor: t.onAccent,
      elevation: 2,
      highlightElevation: 3,
      shape: shape(control),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: t.bevel
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: card.topLeft),
            ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape(control)),
    ),
    dialogTheme: DialogThemeData(
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: t.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: shape(
        card,
        // Auf bewegtem Hintergrund braucht ein Fenster einen Rand.
        t.backdrop == Backdrop.none ? null : BorderSide(color: t.divider),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: panel,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: shape(card, BorderSide(color: t.divider)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: control),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent),
  );
}

/// Wo eine Schrift fehlt, kommt die ähnlichste, die es gibt.
const _similar = {
  'monospace': [
    'DejaVu Sans Mono',
    'Consolas',
    'Menlo',
    'Roboto Mono',
    'Courier New',
  ],
  'Tahoma': ['Verdana', 'DejaVu Sans', 'Geneva', 'Roboto'],
};
