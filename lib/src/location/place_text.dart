import 'dart:math' as math;

import '../core/messenger_core.dart';

typedef LatLon = ({double lat, double lon});

const _number = r'[-+]?\d{1,3}(?:\.\d+)?';

/// Kartenlinks nennen den Ort an unterschiedlichen Stellen. Die genaueste
/// Angabe steht vorn: Bei Google ist `!3d…!4d…` der Ort selbst, `@…` nur die
/// Mitte des Ausschnitts.
final _linkForms = [
  RegExp('!3d($_number)!4d($_number)'),
  RegExp('[?&]mlat=($_number)&mlon=($_number)'),
  RegExp(
    '[?&](?:q|query|ll|sll|coordinate|destination|daddr)='
    '(?:loc:)?($_number)(?:,|%2C)[+ ]?($_number)',
    caseSensitive: false,
  ),
  RegExp('@($_number),($_number)'),
  RegExp('#map=[\\d.]+/($_number)/($_number)'),
  RegExp('/($_number),[+ ]?($_number)(?:[/?]|\$)'),
];

final _geo = RegExp('^geo:($_number),($_number)', caseSensitive: false);

/// `52.5163, 13.3777` oder `52,5163 13,3777`, auf Wunsch mit Gradzeichen und
/// Himmelsrichtung.
final _plain = RegExp(
  r'^([-+]?\d{1,3}(?:[.,]\d+)?)\s*°?\s*([NS])?\s*[,;/\s]\s*'
  r'([-+]?\d{1,3}(?:[.,]\d+)?)\s*°?\s*([EOW])?$',
  caseSensitive: false,
);

/// `52°30'58.7"N 13°22'39.7"E`
final _degrees = RegExp(
  r'''^(\d{1,3})°\s*(\d{1,2})['′’]\s*(?:(\d{1,2}(?:[.,]\d+)?)["″”]\s*)?([NS])'''
  r'''[,;\s]*(\d{1,3})°\s*(\d{1,2})['′’]\s*(?:(\d{1,2}(?:[.,]\d+)?)["″”]\s*)?([EOW])$''',
  caseSensitive: false,
);

double _parse(String text) => double.parse(text.replaceAll(',', '.'));

/// Liest einen Ort aus Koordinaten, einer `geo:`-Adresse oder dem Link eines
/// Kartendienstes. `null`: Darin steht keiner.
LatLon? parsePlace(String text) {
  // Viele Leerzeichen hintereinander hielten die Muster minutenlang auf.
  text = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  final LatLon place;
  if (_geo.firstMatch(text) case final m?) {
    place = (lat: _parse(m[1]!), lon: _parse(m[2]!));
  } else if (text.startsWith(RegExp('https?://', caseSensitive: false))) {
    final m = _linkForms
        .map((form) => form.firstMatch(text))
        .nonNulls
        .firstOrNull;
    if (m == null) return null;
    place = (lat: _parse(m[1]!), lon: _parse(m[2]!));
  } else if (_degrees.firstMatch(text) case final m?) {
    double value(int i) =>
        _parse(m[i]!) + _parse(m[i + 1]!) / 60 + _parse(m[i + 2] ?? '0') / 3600;
    place = (
      lat: value(1) * _sign(m[4], 'S'),
      lon: value(5) * _sign(m[8], 'W'),
    );
  } else if (_plain.firstMatch(text) case final m?) {
    place = (
      lat: _parse(m[1]!) * _sign(m[2], 'S'),
      lon: _parse(m[3]!) * _sign(m[4], 'W'),
    );
  } else {
    return null;
  }
  return place.lat.abs() <= 90 && place.lon.abs() <= 180 ? place : null;
}

int _sign(String? direction, String negative) =>
    direction?.toUpperCase() == negative ? -1 : 1;

String coordinates(double lat, double lon) =>
    '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';

/// So weit liegt ein gerundeter Ort höchstens daneben, in Metern.
const roughMeters = 1000;

/// Rundet auf Hundertstel Grad, das sind gut ein Kilometer.
LatLon roughly(LatLon place) => (
  lat: (place.lat * 100).round() / 100,
  lon: (place.lon * 100).round() / 100,
);

/// `20 m` oder `1,5 km`.
String distance(int meters) {
  if (meters < 1000) return '$meters m';
  final km = meters / 1000;
  return '${km.toStringAsFixed(km < 10 && meters % 1000 != 0 ? 1 : 0).replaceAll('.', ',')} km';
}

/// Der Ort auf OpenStreetMap, bei großem Umkreis mit weiterem Ausschnitt.
String mapLink(LocationInfo place) {
  final accuracy = math.max(place.accuracy ?? 0, 1);
  final zoom = accuracy >= 5000
      ? 11
      : accuracy >= 500
      ? 14
      : 17;
  final lat = place.lat.toStringAsFixed(6);
  final lon = place.lon.toStringAsFixed(6);
  return 'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon'
      '#map=$zoom/$lat/$lon';
}
