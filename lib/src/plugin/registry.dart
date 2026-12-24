import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugins/ask/ask_plugin.dart';
import '../plugins/club/club_plugin.dart';
import '../plugins/family/family_plugin.dart';
import '../plugins/generations/generations_plugin.dart';
import '../plugins/living/living_plugin.dart';
import '../plugins/meetups/meetups_plugin.dart';
import '../plugins/neighbors/neighbors_plugin.dart';
import '../plugins/players/players_plugin.dart';
import '../plugins/rides/rides_plugin.dart';
import '../plugins/support/support_plugin.dart';
import '../plugins/tandem/tandem_plugin.dart';
import 'api.dart';

/// Alle Plugins, die mit Simul kommen, in der Reihenfolge der Übersicht. Ein
/// neues ist ein eigener Ordner unter `lib/src/plugins/` und eine Zeile hier.
const builtInPlugins = <SimulPlugin>[
  FamilyPlugin(),
  ClubPlugin(),
  MeetupsPlugin(),
  PlayersPlugin(),
  RidesPlugin(),
  AskPlugin(),
  NeighborsPlugin(),
  LivingPlugin(),
  TandemPlugin(),
  GenerationsPlugin(),
  SupportPlugin(),
];

/// Wer die App erweitert, überschreibt dieses Verzeichnis. Tests auch.
final pluginsProvider = Provider<List<SimulPlugin>>((ref) => builtInPlugins);
