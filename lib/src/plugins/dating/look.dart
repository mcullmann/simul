import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart' show NoPicture;
import 'catalog.dart';
import 'controller.dart';
import 'model.dart';

export '../../plugin/kit/kit.dart'
    show
        AccessChoice,
        BoardOption,
        BottomActions,
        ChatCards,
        ChatPanel,
        DayTimeField,
        Heading,
        NoPicture,
        Notice,
        Panel,
        Risk,
        RiskNotice,
        Segments,
        Tag,
        addDays,
        confirm,
        dayOf,
        requestBoard,
        sealedBoard,
        showWhen,
        timeOn;

/// Wie sich eine Art der Suche anfühlt. Hell, dunkel und Schrift bleiben beim
/// Skin; nur der Abend ist immer dunkel, damit die Bilder wirken.
extension ModeLook on Mode {
  IconData get icon => switch (this) {
    Mode.serious => Icons.favorite_outline,
    Mode.tonight => Icons.nightlife,
    Mode.friends => Icons.groups_outlined,
  };

  Color accent({required bool dark}) => switch (this) {
    Mode.serious => dark ? const Color(0xFFE792A6) : const Color(0xFF8E2C48),
    Mode.tonight => const Color(0xFFFF4D74),
    Mode.friends => dark ? const Color(0xFF5CCBA4) : const Color(0xFF0B7A5C),
  };
}

ThemeData modeTheme(BuildContext context, Mode mode) {
  final base = Theme.of(context);
  final t = context.skin;
  final night = mode == Mode.tonight;
  final dark = night || base.brightness == Brightness.dark;
  final accent = mode.accent(dark: dark);
  final onAccent = accent.computeLuminance() > 0.3
      ? const Color(0xFF17080D)
      : const Color(0xFFFFFFFF);
  final background = night ? const Color(0xFF130A15) : t.background;
  final surface = night ? const Color(0xFF1D1220) : t.surface;
  final raised = night ? const Color(0xFF2B1B2F) : t.surfaceRaised;
  final text = night ? const Color(0xFFFBF1F6) : t.text;
  final muted = night ? const Color(0xFFBDA6B9) : t.textMuted;
  final divider = night ? const Color(0xFF3A2740) : t.divider;
  final danger = night ? const Color(0xFFFF8A7E) : t.danger;
  final tokens = SkinTokens(
    background: background,
    surface: surface,
    surfaceRaised: raised,
    text: text,
    textMuted: muted,
    divider: divider,
    accent: accent,
    onAccent: onAccent,
    bubbleOwn: accent,
    onBubbleOwn: onAccent,
    bubbleOther: night ? raised : t.bubbleOther,
    onBubbleOther: night ? text : t.onBubbleOther,
    danger: danger,
    bubbleRadius: t.bubbleRadius,
    cardRadius: t.cardRadius,
    controlRadius: t.controlRadius,
    roundAvatars: t.roundAvatars,
    gap: t.gap,
    layout: t.layout,
  );
  return base.copyWith(
    brightness: dark ? Brightness.dark : Brightness.light,
    extensions: [tokens],
    scaffoldBackgroundColor: background,
    canvasColor: background,
    dividerColor: divider,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          surface: background,
          onSurface: text,
          onSurfaceVariant: muted,
          surfaceContainerLowest: background,
          surfaceContainerLow: surface,
          surfaceContainer: surface,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: raised,
          secondaryContainer: Color.alphaBlend(
            accent.withValues(alpha: 0.2),
            background,
          ),
          onSecondaryContainer: text,
          outline: muted,
          outlineVariant: divider,
          error: danger,
        ),
    textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
    iconTheme: base.iconTheme.copyWith(color: text),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: background,
      foregroundColor: text,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(
        color: text,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      fillColor: raised,
      hintStyle: TextStyle(color: muted),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        side: BorderSide(color: divider),
      ).merge(base.outlinedButtonTheme.style),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(color: surface),
    dialogTheme: base.dialogTheme.copyWith(backgroundColor: background),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: background,
    ),
  );
}

/// Alles darin sieht aus wie [mode].
class ModeScope extends StatelessWidget {
  const ModeScope({super.key, required this.mode, required this.child});

  final Mode mode;
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: modeTheme(context, mode),
    child: Builder(
      builder: (context) => DefaultTextStyle.merge(
        style: TextStyle(color: context.skin.text),
        child: Material(color: context.skin.background, child: child),
      ),
    ),
  );
}

/// Öffnet eine Seite über dem Bereich, im Aussehen von [mode].
Future<T?> openPage<T>(BuildContext context, Mode mode, Widget page) {
  final theme = modeTheme(context, mode);
  return Navigator.of(context).push<T>(
    MaterialPageRoute(
      builder: (_) => Theme(data: theme, child: page),
    ),
  );
}

/// Öffnet ein Blatt von unten, im Aussehen von [mode].
Future<T?> openSheet<T>(BuildContext context, Mode mode, Widget sheet) {
  final theme = modeTheme(context, mode);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: theme.scaffoldBackgroundColor,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (context) => Theme(
      data: theme,
      child: Builder(
        builder: (context) => DefaultTextStyle.merge(
          style: TextStyle(color: context.skin.text),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(child: sheet),
          ),
        ),
      ),
    ),
  );
}

/// Führt [action] aus und zeigt einen Fehler an, statt ihn zu verschlucken.
Future<T?> attempt<T>(BuildContext context, Future<T> Function() action) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    return await action();
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          e is PluginException ? e.message : 'Das hat nicht geklappt.',
        ),
      ),
    );
    return null;
  }
}

/// Eine Fläche, auf der Antippen sichtbar bleibt.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    this.margin = const EdgeInsets.only(bottom: 12),
    required this.padding,
    required this.child,
  });

  final EdgeInsets margin;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: context.skin.surface,
      borderRadius: BorderRadius.circular(context.skin.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: double.infinity,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class Tags extends StatelessWidget {
  const Tags(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: children);
}

/// Zeichen und Farbe je Gebiet, damit ein Interesse auf einen Blick zu
/// erkennen ist.
(IconData, double) _areaLook(String? area) => switch (area) {
  'Draußen' => (Icons.terrain_outlined, 138),
  'Sport' => (Icons.sports_volleyball_outlined, 16),
  'Spiele' => (Icons.casino_outlined, 268),
  'Machen' => (Icons.handyman_outlined, 36),
  'Musik' => (Icons.music_note_outlined, 330),
  'Kultur' => (Icons.theater_comedy_outlined, 212),
  'Ausgehen' => (Icons.local_cafe_outlined, 356),
  'Miteinander' => (Icons.waving_hand_outlined, 186),
  _ => (Icons.auto_awesome_outlined, 60),
};

IconData interestIcon(String interest) => _areaLook(areaOf(interest)).$1;

Color interestColor(BuildContext context, String interest) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(
    1,
    _areaLook(areaOf(interest)).$2,
    dark ? 0.55 : 0.62,
    dark ? 0.72 : 0.33,
  ).toColor();
}

/// Ein Bild aus dem Profil oder, solange es verdeckt ist, seine Farben.
class ProfilePhoto extends StatelessWidget {
  const ProfilePhoto({
    super.key,
    required this.host,
    required this.person,
    this.index = 0,
    this.showHint = true,
  });

  final PluginHost host;
  final Person person;
  final int index;
  final bool showHint;

  @override
  Widget build(BuildContext context) {
    final photos = person.photos;
    if (index < photos.length) return host.picture(photos[index]);
    final profile = person.profile;
    if (profile.photoRule != PhotoRule.open && index < profile.photoCount) {
      return Veil(
        colors: profile.veil.elementAtOrNull(index),
        hint: !showHint
            ? null
            : profile.photoRule == PhotoRule.match
            ? 'Zu sehen, sobald ihr euch beide gemeldet habt'
            : '${profile.name} zeigt Bilder erst im Gespräch',
      );
    }
    return const NoPicture(icon: Icons.person_outlined);
  }
}

/// Weiche Farbflächen anstelle eines verdeckten Bildes. Mehr als diese Farben
/// hat das Gerät nicht, es gibt also nichts scharf zu stellen.
class Veil extends StatelessWidget {
  const Veil({super.key, this.colors, this.hint});

  final List<int>? colors;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, box) => ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: box.maxWidth / 9,
                sigmaY: box.maxHeight / 11,
                tileMode: TileMode.clamp,
              ),
              child: CustomPaint(
                painter: _VeilPainter(
                  colors ?? List.filled(veilSize, 0x9A8790),
                ),
              ),
            ),
          ),
          if (hint case final hint?)
            Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                margin: const EdgeInsets.all(14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: skin.background.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(skin.controlRadius),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 17,
                      color: skin.text,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(hint, style: TextStyle(color: skin.text)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VeilPainter extends CustomPainter {
  const _VeilPainter(this.colors);

  final List<int> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / veilColumns;
    final h = size.height / veilRows;
    for (final (i, color) in colors.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(i % veilColumns * w, i ~/ veilColumns * h, w + 1, h + 1),
        Paint()..color = Color(0xFF000000 | color),
      );
    }
  }

  @override
  bool shouldRepaint(_VeilPainter old) => old.colors != colors;
}

/// Die Farbflächen eines Bildes: 6 mal 8 Werte, zu wenig, um jemanden zu
/// erkennen.
Future<List<int>> veilOf(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: veilColumns,
    targetHeight: veilRows,
  );
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData();
  frame.image.dispose();
  codec.dispose();
  return [
    for (var i = 0; i < veilSize; i++)
      (data!.getUint8(i * 4) << 16) |
          (data.getUint8(i * 4 + 1) << 8) |
          data.getUint8(i * 4 + 2),
  ];
}

/// Bilder groß, eins nach dem anderen.
Future<void> showPhotos(
  BuildContext context, {
  required int count,
  required int first,
  required Widget Function(int index) build,
  void Function(int index)? onReact,
}) {
  final theme = modeTheme(context, Mode.tonight);
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => Theme(
        data: theme,
        child: _PhotoPage(
          count: count,
          first: first,
          build: build,
          onReact: onReact,
        ),
      ),
    ),
  );
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({
    required this.count,
    required this.first,
    required this.build,
    required this.onReact,
  });

  final int count;
  final int first;
  final Widget Function(int index) build;
  final void Function(int index)? onReact;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  late final _pages = PageController(initialPage: widget.first);
  late int _at = widget.first;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) {
    final next = _at + step;
    if (next >= 0 && next < widget.count) _pages.jumpToPage(next);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).pop(),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          title: widget.count > 1
              ? Text('${_at + 1} von ${widget.count}')
              : null,
          actions: [
            if (widget.onReact case final onReact?)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton.icon(
                  key: const Key('dating-photo-react'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onReact(_at);
                  },
                  icon: const Icon(Icons.reply, size: 18),
                  label: const Text('Antworten'),
                ),
              ),
          ],
        ),
        body: PageView.builder(
          controller: _pages,
          itemCount: widget.count,
          onPageChanged: (i) => setState(() => _at = i),
          itemBuilder: (_, i) => InteractiveViewer(child: widget.build(i)),
        ),
      ),
    ),
  );
}
