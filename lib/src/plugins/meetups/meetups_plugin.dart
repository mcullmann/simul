import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';

/// Treffen: ein Anlass, ein Ort, wenige Leute. Aufbau in
/// `docs/gemeinschaft.md`.
class MeetupsPlugin extends RoundPlugin {
  const MeetupsPlugin();

  @override
  String get id => 'meetups';
  @override
  String get name => 'Treffen';
  @override
  String get tagline => 'In kleiner Runde etwas unternehmen.';
  @override
  IconData get icon => Icons.groups_outlined;
  @override
  Color get color => const Color(0xFF5A4A9C);
  @override
  PluginGroup get group => PluginGroup.together;
  @override
  Set<PluginNeed> get needs => {...super.needs, PluginNeed.pictures};
  @override
  String get homeLabel => 'Treffen';
  @override
  IconData get homeIcon => Icons.groups_outlined;
  @override
  String get privacyNote =>
      'Treffen und Gesuche lesen die Mitglieder der Tafel, mit deinem Namen '
      'und deiner Matrix-ID, den Ort nur als Postleitzahlgebiet. Anfragen '
      'liest nur, wer das Treffen anbietet, den genauen Treffpunkt nur, wer '
      'eine Zusage hat. Der Server kennt die Mitglieder der Tafel und der '
      'Gruppen. Titel, Zeit und Ort eines Treffens kennt er nicht.';

  @override
  RoundArea get area => const MeetupArea();
}
