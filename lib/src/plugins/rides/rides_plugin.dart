import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'pages.dart';

/// Mitfahren: Plätze zu einem Fest, in den Verein oder zur Arbeit. Aufbau in
/// `docs/gemeinschaft.md`.
class RidesPlugin extends RoundPlugin {
  const RidesPlugin();

  @override
  String get id => 'rides';
  @override
  String get name => 'Mitfahren';
  @override
  String get tagline => 'Gemeinsam zum Fest, in den Verein oder zur Arbeit.';
  @override
  IconData get icon => Icons.directions_car_outlined;
  @override
  Color get color => const Color(0xFF2C5C8F);
  @override
  PluginGroup get group => PluginGroup.together;
  @override
  String get homeLabel => 'Fahrten';
  @override
  IconData get homeIcon => Icons.directions_car_outlined;
  @override
  String get privacyNote =>
      'Fahrten und Gesuche lesen die Mitglieder der Tafel, mit deinem Namen '
      'und deiner Matrix-ID. Start und Ziel stehen dort nur als '
      'Postleitzahlgebiet. Wo ihr euch trefft, lesen erst die Zugesagten. Der '
      'Server kennt die Mitglieder der Tafel und der Gruppen und deren '
      'Namen, sonst keine Inhalte. Deinen Standort fragt Simul nie ab.';

  @override
  RoundArea get area => const RideArea();
  @override
  Widget home(PluginHost host) => RidesPage(host: host);
}
