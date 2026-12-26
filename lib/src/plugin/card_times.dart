import 'api.dart';

/// So weit dürfen die Uhren zweier Server auseinandergehen.
const _tolerance = Duration(minutes: 5);

/// Berichtigt Karten, die laut Zeitangabe aus der Zukunft stammen. Die Angabe
/// setzt der Server des Absenders. Unberichtigt stünde so eine Karte immer oben
/// und liefe nie ab.
///
/// [cards] steht in der Reihenfolge, in der sie ankamen, das Älteste zuerst. Eine
/// Karte ist also nicht jünger als die nächste mit glaubhafter Zeit, und ohne
/// eine solche nicht jünger als [now]. Eigene Karten bleiben, wie sie sind:
/// Sonst verschwänden sie, wenn die Uhr dieses Geräts falsch geht. Gemerkt wird
/// nichts, deshalb wirkt eine falsche Uhr auch bei fremden nicht nach.
List<PluginCard> withPlausibleTimes(List<PluginCard> cards, DateTime now) {
  final latest = now.add(_tolerance);
  final result = [...cards];
  var limit = now;
  for (var i = result.length - 1; i >= 0; i--) {
    final card = result[i];
    if (card.isOwn || !card.at.isAfter(latest)) {
      if (card.at.isBefore(latest)) limit = card.at;
      continue;
    }
    // Knapp davor, damit die Reihenfolge auch beim Sortieren bleibt.
    limit = limit.subtract(const Duration(milliseconds: 1));
    result[i] = card.dated(limit);
  }
  return result;
}
