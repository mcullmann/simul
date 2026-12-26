import 'package:material_ui/material_ui.dart';

import 'layout.dart';

export 'layout.dart';

/// Farben eines Skins für eine Helligkeit (hell oder dunkel).
class SkinPalette {
  const SkinPalette({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.text,
    required this.textMuted,
    required this.divider,
    required this.bubbleOther,
    required this.onBubbleOther,
    required this.danger,
    this.bubbleOwn,
    this.onBubbleOwn,
    this.header,
    this.onHeader,
    this.nameOther,
  });

  /// Hintergrund des Chats und der Anmeldung.
  final Color background;

  /// Hintergrund der Chatliste und ruhiger Flächen.
  final Color surface;

  /// Hintergrund von Eingabefeldern, Karten und Dialogen.
  final Color surfaceRaised;
  final Color text;
  final Color textMuted;
  final Color divider;
  final Color bubbleOther;
  final Color onBubbleOther;
  final Color danger;

  /// Eigene Sprechblase. Ohne Angabe gilt die Akzentfarbe.
  final Color? bubbleOwn;
  final Color? onBubbleOwn;

  /// Kopfzeile über Chatliste und Chat. Ohne Angabe wie der Hintergrund.
  final Color? header;
  final Color? onHeader;

  /// Name des Gegenübers in flachen Nachrichten. Ohne Angabe wie `text`.
  final Color? nameOther;

  factory SkinPalette.fromJson(Map<String, dynamic> json, SkinPalette base) {
    Color pick(String key, Color fallback) =>
        json.containsKey(key) ? parseColor(json[key], key) : fallback;
    Color? pickOptional(String key, Color? fallback) =>
        json.containsKey(key) ? parseColor(json[key], key) : fallback;
    return SkinPalette(
      background: pick('background', base.background),
      surface: pick('surface', base.surface),
      surfaceRaised: pick('surfaceRaised', base.surfaceRaised),
      text: pick('text', base.text),
      textMuted: pick('textMuted', base.textMuted),
      divider: pick('divider', base.divider),
      bubbleOther: pick('bubbleOther', base.bubbleOther),
      onBubbleOther: pick('onBubbleOther', base.onBubbleOther),
      danger: pick('danger', base.danger),
      bubbleOwn: pickOptional('bubbleOwn', base.bubbleOwn),
      onBubbleOwn: pickOptional('onBubbleOwn', base.onBubbleOwn),
      header: pickOptional('header', base.header),
      onHeader: pickOptional('onHeader', base.onHeader),
      nameOther: pickOptional('nameOther', base.nameOther),
    );
  }

  Map<String, dynamic> toJson() => {
    'background': colorToHex(background),
    'surface': colorToHex(surface),
    'surfaceRaised': colorToHex(surfaceRaised),
    'text': colorToHex(text),
    'textMuted': colorToHex(textMuted),
    'divider': colorToHex(divider),
    'bubbleOther': colorToHex(bubbleOther),
    'onBubbleOther': colorToHex(onBubbleOther),
    'danger': colorToHex(danger),
    if (bubbleOwn != null) 'bubbleOwn': colorToHex(bubbleOwn!),
    if (onBubbleOwn != null) 'onBubbleOwn': colorToHex(onBubbleOwn!),
    if (header != null) 'header': colorToHex(header!),
    if (onHeader != null) 'onHeader': colorToHex(onHeader!),
    if (nameOther != null) 'nameOther': colorToHex(nameOther!),
  };
}

/// Liest `#RRGGBB` oder `#AARRGGBB`.
Color parseColor(Object? value, String key) {
  if (value is String) {
    final hex = value.startsWith('#') ? value.substring(1) : value;
    final parsed = int.tryParse(hex, radix: 16);
    if (parsed != null && hex.length == 6) return Color(0xFF000000 | parsed);
    if (parsed != null && hex.length == 8) return Color(parsed);
  }
  throw FormatException(
    'Farbe „$key“ ist ungültig. Erwartet wird #RRGGBB oder #AARRGGBB.',
  );
}

String colorToHex(Color color) {
  final argb = color.toARGB32();
  final hex = argb.toRadixString(16).padLeft(8, '0').toUpperCase();
  return hex.startsWith('FF') ? '#${hex.substring(2)}' : '#$hex';
}

/// Was hinter dem Verlauf zu sehen ist.
enum Backdrop {
  none,

  /// Fallende Zeichen in der Akzentfarbe.
  rain,
}

/// Ein Skin beschreibt das Aussehen der App, ohne Programmcode: Farben,
/// Rundungen, Abstände und Schrift. Die Oberfläche liest ausschließlich
/// diese Werte (über [SkinTokens]) und kennt keine festen Farben.
///
/// Skins lassen sich als JSON-Datei ablegen, siehe `docs/skins.md`.
class Skin {
  const Skin({
    required this.id,
    required this.name,
    required this.light,
    required this.dark,
    this.accent,
    this.bubbleRadius = 20,
    this.cardRadius = 16,
    this.controlRadius = 14,
    this.roundAvatars = true,
    this.compact = false,
    this.fontFamily,
    this.bevel = false,
    this.backdrop = Backdrop.none,
    this.brightness,
    this.layout = const SkinLayout(),
  });

  /// Aufbau der JSON-Datei. Wird hochgezählt, wenn sich etwas ändert,
  /// das alte Dateien nicht mehr lesbar macht.
  static const formatVersion = 1;

  final String id;
  final String name;
  final SkinPalette light;
  final SkinPalette dark;

  /// Feste Akzentfarbe. Ohne Angabe gilt die Farbe, die der Nutzer wählt.
  final Color? accent;
  final double bubbleRadius;
  final double cardRadius;
  final double controlRadius;

  /// Runde Profilbilder. Sonst abgerundete Quadrate.
  final bool roundAvatars;

  /// Engere Abstände.
  final bool compact;

  /// Name einer auf dem Gerät vorhandenen Schrift.
  final String? fontFamily;

  /// Kanten mit Licht und Schatten statt flacher Flächen.
  final bool bevel;
  final Backdrop backdrop;

  /// Nur hell oder nur dunkel, unabhängig von den Einstellungen.
  final Brightness? brightness;

  /// Aufbau der Oberfläche: welche Bausteine wo erscheinen.
  final SkinLayout layout;

  /// Derselbe Skin mit anderem Aufbau.
  Skin withLayout(SkinLayout layout) => Skin(
    id: id,
    name: name,
    light: light,
    dark: dark,
    accent: accent,
    bubbleRadius: bubbleRadius,
    cardRadius: cardRadius,
    controlRadius: controlRadius,
    roundAvatars: roundAvatars,
    compact: compact,
    fontFamily: fontFamily,
    bevel: bevel,
    backdrop: backdrop,
    brightness: brightness,
    layout: layout,
  );

  /// Liest einen Skin. Fehlende Angaben kommen aus [base], so genügt es,
  /// in einer eigenen Datei nur das zu nennen, was anders sein soll.
  /// Mit `base` nennt die Datei einen eingebauten Skin als Grundlage.
  factory Skin.fromJson(Map<String, dynamic> json) {
    final baseId = json['base'] ?? klar.id;
    final base = builtIn.where((s) => s.id == baseId).firstOrNull;
    if (base == null) {
      throw FormatException(
        '„base“ muss einer von diesen sein: '
        '${builtIn.map((s) => s.id).join(', ')}.',
      );
    }
    final version = json['format'];
    if (version is! int || version > formatVersion) {
      throw const FormatException(
        'Skin hat kein oder ein neueres „format“. Erwartet wird 1.',
      );
    }
    final id = json['id'];
    final name = json['name'];
    if (id is! String || !RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$').hasMatch(id)) {
      throw const FormatException(
        'Skin braucht eine „id“ aus Kleinbuchstaben, Ziffern, - und _.',
      );
    }
    if (name is! String || name.trim().isEmpty || name.length > 40) {
      throw const FormatException(
        'Skin braucht einen „name“ (bis 40 Zeichen).',
      );
    }
    double radius(String key, double fallback) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is num && value >= 0 && value <= 40) return value.toDouble();
      throw FormatException('„$key“ muss eine Zahl von 0 bis 40 sein.');
    }

    bool flag(String key, bool fallback) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is bool) return value;
      throw FormatException('„$key“ muss true oder false sein.');
    }

    Map<String, dynamic> section(String key) {
      final value = json[key];
      if (value == null) return const {};
      if (value is Map<String, dynamic>) return value;
      throw FormatException('„$key“ muss ein Objekt sein.');
    }

    T? choice<T extends Enum>(String key, List<T> values, T? fallback) {
      final value = json[key];
      if (value == null) return fallback;
      return values.asNameMap()[value] ??
          (throw FormatException(
            '„$key“ muss einer von diesen Werten sein: '
            '${values.map((v) => v.name).join(', ')}.',
          ));
    }

    final font = json['fontFamily'];
    if (font != null && font is! String) {
      throw const FormatException('„fontFamily“ muss ein Text sein.');
    }
    return Skin(
      id: id,
      name: name.trim(),
      light: SkinPalette.fromJson(section('light'), base.light),
      dark: SkinPalette.fromJson(section('dark'), base.dark),
      accent: json['accent'] == null
          ? base.accent
          : parseColor(json['accent'], 'accent'),
      bubbleRadius: radius('bubbleRadius', base.bubbleRadius),
      cardRadius: radius('cardRadius', base.cardRadius),
      controlRadius: radius('controlRadius', base.controlRadius),
      roundAvatars: flag('roundAvatars', base.roundAvatars),
      compact: flag('compact', base.compact),
      fontFamily: (font as String?) ?? base.fontFamily,
      bevel: flag('bevel', base.bevel),
      backdrop: choice('backdrop', Backdrop.values, base.backdrop)!,
      brightness: choice('brightness', Brightness.values, base.brightness),
      layout: SkinLayout.fromJson(section('layout'), base: base.layout),
    );
  }

  Map<String, dynamic> toJson() => {
    'format': formatVersion,
    'id': id,
    'name': name,
    if (accent != null) 'accent': colorToHex(accent!),
    'bubbleRadius': bubbleRadius,
    'cardRadius': cardRadius,
    'controlRadius': controlRadius,
    'roundAvatars': roundAvatars,
    'compact': compact,
    if (fontFamily != null) 'fontFamily': fontFamily,
    'bevel': bevel,
    'backdrop': backdrop.name,
    if (brightness != null) 'brightness': brightness!.name,
    'light': light.toJson(),
    'dark': dark.toJson(),
    'layout': layout.toJson(),
  };

  /// Standard: ruhig, viel Luft, die Akzentfarbe trägt.
  static const klar = Skin(
    id: 'klar',
    name: 'Klar',
    light: SkinPalette(
      background: Color(0xFFFFFFFF),
      surface: Color(0xFFF5F6F8),
      surfaceRaised: Color(0xFFECEEF2),
      text: Color(0xFF12151A),
      textMuted: Color(0xFF687080),
      divider: Color(0xFFE4E7EC),
      bubbleOther: Color(0xFFEEF0F4),
      onBubbleOther: Color(0xFF12151A),
      danger: Color(0xFFD0342C),
    ),
    dark: SkinPalette(
      background: Color(0xFF0F1115),
      surface: Color(0xFF15181E),
      surfaceRaised: Color(0xFF1F232B),
      text: Color(0xFFECEEF2),
      textMuted: Color(0xFF8C94A3),
      divider: Color(0xFF252A33),
      bubbleOther: Color(0xFF21262F),
      onBubbleOther: Color(0xFFECEEF2),
      danger: Color(0xFFFF6B63),
    ),
  );

  /// Warm wie Papier, weichere Kontraste.
  static const papier = Skin(
    id: 'papier',
    name: 'Papier',
    bubbleRadius: 14,
    cardRadius: 12,
    controlRadius: 10,
    roundAvatars: false,
    light: SkinPalette(
      background: Color(0xFFFBF8F3),
      surface: Color(0xFFF3EEE6),
      surfaceRaised: Color(0xFFEAE3D8),
      text: Color(0xFF2A2520),
      textMuted: Color(0xFF756B60),
      divider: Color(0xFFE3DACD),
      bubbleOther: Color(0xFFEFE8DD),
      onBubbleOther: Color(0xFF2A2520),
      danger: Color(0xFFB3382C),
    ),
    dark: SkinPalette(
      background: Color(0xFF191613),
      surface: Color(0xFF201C18),
      surfaceRaised: Color(0xFF2B2621),
      text: Color(0xFFEFE9E0),
      textMuted: Color(0xFF9C9186),
      divider: Color(0xFF342E28),
      bubbleOther: Color(0xFF2E2823),
      onBubbleOther: Color(0xFFEFE9E0),
      danger: Color(0xFFF0796D),
    ),
  );

  /// Kantig und dicht, im Dunkeln echtes Schwarz.
  static const kante = Skin(
    id: 'kante',
    name: 'Kante',
    bubbleRadius: 6,
    cardRadius: 6,
    controlRadius: 6,
    roundAvatars: false,
    compact: true,
    light: SkinPalette(
      background: Color(0xFFFFFFFF),
      surface: Color(0xFFFFFFFF),
      surfaceRaised: Color(0xFFF0F0F0),
      text: Color(0xFF000000),
      textMuted: Color(0xFF5C5C5C),
      divider: Color(0xFFD9D9D9),
      bubbleOther: Color(0xFFF0F0F0),
      onBubbleOther: Color(0xFF000000),
      danger: Color(0xFFC62828),
    ),
    dark: SkinPalette(
      background: Color(0xFF000000),
      surface: Color(0xFF000000),
      surfaceRaised: Color(0xFF161616),
      text: Color(0xFFFFFFFF),
      textMuted: Color(0xFF9A9A9A),
      divider: Color(0xFF2A2A2A),
      bubbleOther: Color(0xFF1A1A1A),
      onBubbleOther: Color(0xFFFFFFFF),
      danger: Color(0xFFFF5A52),
    ),
  );

  /// Flach und dicht wie ein Arbeits-Chat: Zeilen statt Sprechblasen.
  static const linie = Skin(
    id: 'linie',
    name: 'Linie',
    bubbleRadius: 10,
    cardRadius: 10,
    controlRadius: 10,
    roundAvatars: false,
    layout: SkinLayout(
      listWidth: 300,
      chatMaxWidth: 1100,
      chatTile: 'compact',
      message: 'flat',
      composer: 'bar',
    ),
    light: SkinPalette(
      background: Color(0xFFFCFCFD),
      surface: Color(0xFFF1F2F6),
      surfaceRaised: Color(0xFFE6E8EF),
      text: Color(0xFF171A21),
      textMuted: Color(0xFF656D7C),
      divider: Color(0xFFDFE2EA),
      bubbleOther: Color(0xFFECEEF3),
      onBubbleOther: Color(0xFF171A21),
      danger: Color(0xFFC9372C),
    ),
    dark: SkinPalette(
      background: Color(0xFF16181D),
      surface: Color(0xFF101216),
      surfaceRaised: Color(0xFF22252D),
      text: Color(0xFFE7E9EE),
      textMuted: Color(0xFF8A91A0),
      divider: Color(0xFF262A33),
      bubbleOther: Color(0xFF22252D),
      onBubbleOther: Color(0xFFE7E9EE),
      danger: Color(0xFFFF6F66),
    ),
  );

  /// Grüne Zeichen fallen über Schwarz.
  static const regen = Skin(
    id: 'zeichenregen',
    name: 'Zeichenregen',
    accent: Color(0xFF00E05A),
    bubbleRadius: 4,
    cardRadius: 4,
    controlRadius: 4,
    roundAvatars: false,
    fontFamily: 'monospace',
    backdrop: Backdrop.rain,
    brightness: Brightness.dark,
    light: _regenPalette,
    dark: _regenPalette,
  );

  static const _regenPalette = SkinPalette(
    background: Color(0xFF000000),
    surface: Color(0xFF020A05),
    surfaceRaised: Color(0xFF08180E),
    text: Color(0xFFB9FFCF),
    textMuted: Color(0xFF55A873),
    divider: Color(0xFF0F3A20),
    bubbleOther: Color(0xFF07190E),
    onBubbleOther: Color(0xFFB9FFCF),
    bubbleOwn: Color(0xFF00532A),
    onBubbleOwn: Color(0xFFE2FFEB),
    danger: Color(0xFFFF6B63),
  );

  /// Graue Fenster mit Kanten, wie Messenger um die Jahrtausendwende.
  static const nostalgie = Skin(
    id: 'nostalgie',
    name: 'Nostalgie 98',
    accent: Color(0xFF00007B),
    bubbleRadius: 0,
    cardRadius: 0,
    controlRadius: 0,
    roundAvatars: false,
    compact: true,
    bevel: true,
    brightness: Brightness.light,
    fontFamily: 'Tahoma',
    layout: SkinLayout(
      listWidth: 260,
      chatMaxWidth: 1600,
      chatTile: 'compact',
      message: 'flat',
      composer: 'bar',
    ),
    light: _nostalgiePalette,
    dark: _nostalgiePalette,
  );

  static const _nostalgiePalette = SkinPalette(
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFC3C7CB),
    surfaceRaised: Color(0xFFC3C7CB),
    text: Color(0xFF000000),
    textMuted: Color(0xFF45494D),
    divider: Color(0xFF868A8E),
    bubbleOther: Color(0xFFFFFFFF),
    onBubbleOther: Color(0xFF000000),
    danger: Color(0xFFA00000),
    header: Color(0xFF00007B),
    onHeader: Color(0xFFFFFFFF),
    nameOther: Color(0xFFC00000),
  );

  static const builtIn = [klar, papier, kante, linie, regen, nostalgie];
}

/// Die für die aktuelle Helligkeit aufgelösten Werte eines Skins.
/// Widgets holen sie mit `context.skin`.
@immutable
class SkinTokens extends ThemeExtension<SkinTokens> {
  const SkinTokens({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.text,
    required this.textMuted,
    required this.divider,
    required this.accent,
    required this.onAccent,
    required this.bubbleOwn,
    required this.onBubbleOwn,
    required this.bubbleOther,
    required this.onBubbleOther,
    required this.danger,
    required this.bubbleRadius,
    required this.cardRadius,
    required this.controlRadius,
    required this.roundAvatars,
    required this.gap,
    this.header,
    this.onHeader,
    this.nameOther,
    this.bevel = false,
    this.backdrop = Backdrop.none,
    this.layout = const SkinLayout(),
  });

  factory SkinTokens.resolve(Skin skin, Color userAccent, Brightness mode) {
    final palette = mode == Brightness.dark ? skin.dark : skin.light;
    final accent = skin.accent ?? userAccent;
    final onAccent = readableOn(accent);
    final bubbleOwn = palette.bubbleOwn ?? accent;
    return SkinTokens(
      background: palette.background,
      surface: palette.surface,
      surfaceRaised: palette.surfaceRaised,
      text: palette.text,
      textMuted: palette.textMuted,
      divider: palette.divider,
      accent: accent,
      onAccent: onAccent,
      bubbleOwn: bubbleOwn,
      onBubbleOwn: palette.onBubbleOwn ?? readableOn(bubbleOwn),
      bubbleOther: palette.bubbleOther,
      onBubbleOther: palette.onBubbleOther,
      danger: palette.danger,
      bubbleRadius: skin.bubbleRadius,
      cardRadius: skin.cardRadius,
      controlRadius: skin.controlRadius,
      roundAvatars: skin.roundAvatars,
      gap: skin.compact ? 0.7 : 1.0,
      header: palette.header,
      onHeader: switch (palette.header) {
        final header? => palette.onHeader ?? readableOn(header),
        null => null,
      },
      nameOther: palette.nameOther,
      bevel: skin.bevel,
      backdrop: skin.backdrop,
      layout: skin.layout,
    );
  }

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color text;
  final Color textMuted;
  final Color divider;
  final Color accent;
  final Color onAccent;
  final Color bubbleOwn;
  final Color onBubbleOwn;
  final Color bubbleOther;
  final Color onBubbleOther;
  final Color danger;
  final double bubbleRadius;
  final double cardRadius;
  final double controlRadius;
  final bool roundAvatars;

  /// Faktor für Abstände: 1 normal, kleiner bei dichten Skins.
  final double gap;

  /// Eigene Farbe der Kopfzeilen, sonst `null`.
  final Color? header;
  final Color? onHeader;
  final Color? nameOther;

  /// Nebentext in der Kopfzeile.
  Color get headerMuted => onHeader?.withValues(alpha: 0.75) ?? textMuted;
  final bool bevel;
  final Backdrop backdrop;

  /// Aufbau der Oberfläche.
  final SkinLayout layout;

  @override
  SkinTokens copyWith() => this;

  @override
  SkinTokens lerp(SkinTokens? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Schwarz oder Weiß, je nachdem, was sich stärker von [color] abhebt.
Color readableOn(Color color) {
  const dark = Color(0xFF101216), light = Color(0xFFFFFFFF);
  return contrast(color, dark) > contrast(color, light) ? dark : light;
}

/// Das Kontrastverhältnis nach WCAG, von 1 bis 21. Text braucht 4,5.
double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

extension SkinContext on BuildContext {
  SkinTokens get skin => Theme.of(this).extension<SkinTokens>()!;
}
