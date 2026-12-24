import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'categories.dart';
import 'days.dart';
import 'listing.dart';
import 'search.dart';

/// Öffnet [page] über dem Bereich, in dessen Farben.
Future<T?> openPage<T>(BuildContext context, Widget page) {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    MaterialPageRoute<T>(builder: (_) => themes.wrap(page)),
  );
}

void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Führt [action] aus und zeigt einen Fehler an. `true`: Es hat geklappt.
Future<bool> attempt(
  BuildContext context,
  Future<void> Function() action, {
  String? done,
}) async {
  try {
    await action();
    if (done != null && context.mounted) showNote(context, done);
    return true;
  } on PluginException catch (error) {
    if (context.mounted) showNote(context, error.message);
    return false;
  }
}

/// Fragt nach, bevor etwas verloren geht.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('market-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Seitlicher Rand, der den Inhalt auf breiten Fenstern in der Mitte hält.
double sideMargin(double width, double content) =>
    ((width - content) / 2).clamp(16, double.infinity);

/// Der Preis als Anhänger mit Loch, das Erkennungszeichen des Marktplatzes.
class PriceTag extends StatelessWidget {
  const PriceTag(this.listing, {super.key, this.size = 15});

  final Listing listing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final old = listing.oldCents;
    return CustomPaint(
      painter: _TagPainter(skin.accent, skin.onAccent),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          size * 1.5,
          size * .3,
          size * .7,
          size * .3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                listing.priceLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: skin.onAccent,
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
            ),
            if (old != null && listing.cents != null) ...[
              SizedBox(width: size * .4),
              Semantics(
                label: 'gesenkt',
                child: Icon(
                  Icons.south,
                  size: size * .95,
                  color: skin.onAccent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TagPainter extends CustomPainter {
  const _TagPainter(this.color, this.hole);

  final Color color;
  final Color hole;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, w = size.width, tip = h * .42;
    final path = Path()
      ..moveTo(0, h / 2)
      ..lineTo(tip, 0)
      ..lineTo(w - 4, 0)
      ..quadraticBezierTo(w, 0, w, 4)
      ..lineTo(w, h - 4)
      ..quadraticBezierTo(w, h, w - 4, h)
      ..lineTo(tip, h)
      ..close();
    canvas
      ..drawPath(path, Paint()..color = color)
      ..drawCircle(Offset(tip * .95, h / 2), h * .09, Paint()..color = hole);
  }

  @override
  bool shouldRepaint(_TagPainter old) => old.color != color || old.hole != hole;
}

/// Fläche und Schrift einer Kategorie, passend zu Hell und Dunkel.
(Color, Color) noteColors(BuildContext context, Category category) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  Color tone(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, category.hue, saturation, lightness).toColor();
  return dark ? (tone(.32, .24), tone(.6, .86)) : (tone(.7, .88), tone(.6, .2));
}

/// Das erste Bild einer Anzeige. Ohne Bild hängt ein Zettel mit dem Titel da.
class AdPicture extends StatelessWidget {
  const AdPicture({super.key, required this.host, required this.ad});

  final PluginHost host;
  final Ad ad;

  @override
  Widget build(BuildContext context) {
    final image = ad.card.images.firstOrNull;
    if (image != null) return host.picture(image);
    final category = categoryOf(ad.listing.category);
    final (paper, ink) = noteColors(context, category);
    return ColoredBox(
      color: paper,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              right: -box.maxWidth * .08,
              bottom: -box.maxWidth * .08,
              child: Icon(
                category.icon,
                size: box.biggest.shortestSide * .7,
                color: ink.withValues(alpha: .13),
              ),
            ),
            if (box.maxWidth > 110)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 40, 44),
                child: ExcludeSemantics(
                  child: EmojiText(
                    ad.listing.title,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: 18,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Eine Anzeige in der Übersicht.
class AdTile extends StatelessWidget {
  const AdTile({
    super.key,
    required this.host,
    required this.ad,
    required this.onOpen,
    this.home,
    this.saved = false,
    this.onSave,
  });

  final PluginHost host;
  final Ad ad;
  final VoidCallback onOpen;
  final PluginPlace? home;
  final bool saved;
  final VoidCallback? onSave;

  /// Höhe der Zeilen unter dem Bild.
  static double textHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(66) + 12;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final listing = ad.listing;
    final radius = BorderRadius.circular(skin.cardRadius);
    final distance = distanceKm(listing, home);
    final where = [
      if (listing.place case final place?) place.name,
      if (distance != null) showDistance(distance),
      if (listing.shipping) 'Versand',
    ].join(' · ');
    return Semantics(
      button: true,
      label:
          '${listing.title}, ${listing.priceLabel}'
          '${where.isEmpty ? '' : ', $where'}',
      child: InkWell(
        onTap: onOpen,
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AdPicture(host: host, ad: ad),
                    if (listing.state != ListingState.open)
                      _StateBand(listing.state),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: PriceTag(listing),
                      ),
                    ),
                    if (onSave != null)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: SaveButton(saved: saved, onPressed: onSave!),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: textHeight(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmojiText(
                        listing.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (listing.type != ListingType.sell)
                            listing.type.label,
                          if (where.isNotEmpty) where,
                          if (listing.type == ListingType.sell)
                            ago(ad.card.at, DateTime.now()),
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StateBand extends StatelessWidget {
  const _StateBand(this.state);

  final ListingState state;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.skin.background.withValues(alpha: .55),
    child: Align(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        color: context.skin.text,
        child: Text(
          state.label,
          style: TextStyle(
            color: context.skin.background,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.saved, required this.onPressed});

  final bool saved;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return IconButton(
      tooltip: saved ? 'Nicht mehr merken' : 'Merken',
      isSelected: saved,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: skin.background.withValues(alpha: .82),
        foregroundColor: saved ? skin.accent : skin.text,
      ),
      icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, size: 20),
    );
  }
}

/// Anzeigen in so vielen Spalten, wie Platz ist.
class AdGrid extends StatelessWidget {
  const AdGrid({super.key, required this.count, required this.itemBuilder});

  final int count;
  final Widget Function(BuildContext context, int index) itemBuilder;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final columns = (box.crossAxisExtent / 215).ceil().clamp(2, 6);
      const gap = 14.0;
      final width = (box.crossAxisExtent - gap * (columns - 1)) / columns;
      return SliverGrid.builder(
        itemCount: count,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: 14,
          mainAxisExtent: width + AdTile.textHeight(context),
        ),
        itemBuilder: itemBuilder,
      );
    },
  );
}

/// Schmale Zeile mit Bild, für Listen und Köpfe.
class AdLine extends StatelessWidget {
  const AdLine({
    super.key,
    required this.host,
    required this.ad,
    this.onTap,
    this.trailing,
    this.note,
    this.noteColor,
  });

  final PluginHost host;
  final Ad ad;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Steht statt des Orts unter dem Titel.
  final String? note;
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8 * skin.gap),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(skin.controlRadius),
              child: SizedBox.square(
                dimension: 52,
                child: AdPicture(host: host, ad: ad),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(
                    ad.listing.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      ad.listing.priceLabel,
                      note ?? ad.listing.place?.name ?? ad.listing.type.label,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: noteColor ?? skin.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// Überschrift eines Abschnitts.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: TextStyle(
                color: context.skin.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Ortswahl mit Vorschlägen. Gespeichert wird nur das Postleitzahlgebiet.
class PlaceField extends StatelessWidget {
  const PlaceField({
    super.key,
    required this.host,
    required this.value,
    required this.onChanged,
    this.label = 'Postleitzahl oder Ort',
  });

  final PluginHost host;
  final PluginPlace? value;
  final ValueChanged<PluginPlace?> onChanged;
  final String label;

  static String show(PluginPlace place) =>
      '${place.postcode} ${place.name}'.trim();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Autocomplete<PluginPlace>(
      initialValue: TextEditingValue(text: value == null ? '' : show(value!)),
      displayStringForOption: show,
      optionsBuilder: (input) async {
        final text = input.text.trim();
        if (text.length < 2 || (value != null && text == show(value!))) {
          return const [];
        }
        try {
          return await host.places(text);
        } on PluginException {
          return const [];
        }
      },
      onSelected: onChanged,
      fieldViewBuilder: (context, controller, focus, submit) => TextField(
        key: const Key('market-place'),
        controller: controller,
        focusNode: focus,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        // Getippt, aber nicht gewählt: Der alte Ort gilt nicht mehr.
        onChanged: (text) {
          if (value != null && text != show(value!)) onChanged(null);
        },
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.place_outlined),
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 6,
          color: context.skin.surfaceRaised,
          borderRadius: BorderRadius.circular(context.skin.controlRadius),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 260, maxWidth: box.maxWidth),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final place in options)
                  ListTile(
                    title: Text(show(place)),
                    subtitle: place.region == null
                        ? null
                        : Text('${place.region}, ${place.country}'),
                    onTap: () => onSelected(place),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
