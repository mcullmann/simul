import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
import 'categories.dart';
import 'listing.dart';
import 'money.dart';
import 'search.dart';

/// Der Preis, nach einer Senkung mit dem alten daneben.
class PriceText extends StatelessWidget {
  const PriceText(this.listing, {super.key, this.size = 16});

  final Listing listing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: listing.priceLabel),
          if (listing.oldCents case final old? when listing.cents != null) ...[
            const TextSpan(text: '  '),
            TextSpan(
              text: euros(old),
              semanticsLabel: ', vorher ${euros(old)}',
              style: TextStyle(
                color: skin.textMuted,
                fontSize: size * .8,
                fontWeight: FontWeight.w400,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: skin.text,
        fontSize: size,
        height: 1.25,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// Das erste Bild einer Anzeige, ohne Bild das Zeichen der Kategorie.
class AdPicture extends StatelessWidget {
  const AdPicture({super.key, required this.host, required this.ad});

  final PluginHost host;
  final Ad ad;

  @override
  Widget build(BuildContext context) {
    final image = ad.card.images.firstOrNull;
    if (image != null) return host.picture(image);
    return NoPicture(icon: categoryOf(ad.listing.category).icon);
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
    this.chosen,
  });

  final PluginHost host;
  final Ad ad;
  final VoidCallback onOpen;
  final PluginPlace? home;
  final bool saved;
  final VoidCallback? onSave;

  /// Ob sie ausgewählt ist. `null`: Es wird nicht ausgewählt.
  final bool? chosen;

  /// Höhe der Zeilen unter dem Bild.
  static double textHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(80) + 14;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final listing = ad.listing;
    final radius = BorderRadius.circular(skin.cardRadius);
    final distance = distanceKm(listing, home);
    final where = [
      if (listing.place case final place?) place.name,
      if (distance != null && distance >= nearKm) showDistance(distance),
      if (listing.shipping) 'Versand',
    ].join(' · ');
    return Semantics(
      button: true,
      selected: chosen,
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
                    if (chosen case final chosen?)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: chosen
                              ? skin.accent
                              : skin.background.withValues(alpha: .82),
                          child: chosen
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: skin.onAccent,
                                )
                              : null,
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
                      PriceText(listing),
                      const SizedBox(height: 2),
                      EmojiText(
                        listing.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.text,
                          fontSize: 14,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (listing.type != ListingType.sell)
                            listing.type.label,
                          if (where.isNotEmpty) where,
                        ].join(' · '),
                        maxLines: 1,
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
  Widget build(BuildContext context) {
    final skin = context.skin;
    return ColoredBox(
      color: skin.background.withValues(alpha: .5),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Tag(state.label),
        ),
      ),
    );
  }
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
