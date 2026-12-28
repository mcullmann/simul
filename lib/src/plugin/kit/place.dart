import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';

/// Ein Postleitzahlgebiet für eine Karte. Genauer wird es nie.
Map<String, dynamic> placeToData(PluginPlace place) => {
  'postcode': place.postcode,
  'name': place.name,
  if (place.region != null) 'region': place.region,
  'country': place.country,
  'lat': (place.lat * 100).round() / 100,
  'lon': (place.lon * 100).round() / 100,
};

PluginPlace? placeFrom(Object? json) {
  if (json is! Map) return null;
  final (lat, lon) = (json['lat'], json['lon']);
  final name = json.text('name', 80);
  if (name.isEmpty || lat is! num || lon is! num) return null;
  if (!(lat.abs() <= 90 && lon.abs() <= 180)) return null;
  final region = json.text('region', 60);
  return PluginPlace(
    postcode: json.text('postcode', 10),
    name: name,
    region: region.isEmpty ? null : region,
    country: json.text('country', 2),
    lat: lat.toDouble(),
    lon: lon.toDouble(),
  );
}

String showPlace(PluginPlace place) => '${place.postcode} ${place.name}'.trim();

/// „12 km“, in der Nähe nur „in der Nähe“, weil Postleitzahlgebiete nicht
/// genauer sind. `null`, wenn ein Ort fehlt.
String? showDistance(PluginPlace? a, PluginPlace? b) {
  if (a == null || b == null) return null;
  final km = a.distanceTo(b);
  return km < 3 ? 'in der Nähe' : '${km.round()} km';
}

/// Ortswahl mit Vorschlägen. Nach außen geht nur das Postleitzahlgebiet.
class PlaceField extends StatelessWidget {
  const PlaceField({
    super.key,
    required this.host,
    required this.value,
    required this.onChanged,
    this.label = 'Postleitzahl oder Ort',
    this.fieldKey = const Key('kit-place'),
  });

  final PluginHost host;
  final PluginPlace? value;
  final ValueChanged<PluginPlace?> onChanged;
  final String label;
  final Key fieldKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Autocomplete<PluginPlace>(
      initialValue: TextEditingValue(
        text: value == null ? '' : showPlace(value!),
      ),
      displayStringForOption: showPlace,
      optionsBuilder: (input) async {
        final text = input.text.trim();
        if (text.length < 2 || (value != null && text == showPlace(value!))) {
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
        key: fieldKey,
        controller: controller,
        focusNode: focus,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        // Getippt, aber nicht gewählt: Der alte Ort gilt nicht mehr.
        onChanged: (text) {
          if (value != null && text != showPlace(value!)) onChanged(null);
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
                    title: Text(showPlace(place)),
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
