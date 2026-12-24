import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';

/// Mitspieler: Leute für Brettspiel, Sport und Computerspiel, nach Zeit und
/// Können. Aufbau in `docs/gemeinschaft.md`.
class PlayersPlugin extends RoundPlugin {
  const PlayersPlugin();

  @override
  String get id => 'players';
  @override
  String get name => 'Mitspieler';
  @override
  String get tagline => 'Leute für Brettspiel, Sport und Computerspiel.';
  @override
  IconData get icon => Icons.extension_outlined;
  @override
  Color get color => const Color(0xFF7A3A86);
  @override
  PluginGroup get group => PluginGroup.together;
  @override
  String get homeLabel => 'Runden';
  @override
  IconData get homeIcon => Icons.extension_outlined;
  @override
  String get privacyNote =>
      'Runden und Gesuche lesen die Mitglieder der Tafel, mit deinem Namen '
      'und deiner Matrix-ID, den Ort nur als Postleitzahlgebiet. Anfragen '
      'liest nur, wer die Runde anbietet. Der Server kennt die Mitglieder der '
      'Tafel und der Gruppen und deren Namen, sonst keine Inhalte.';

  @override
  RoundArea get area => const PlayArea();
}
