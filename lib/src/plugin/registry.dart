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
import '../plugins/tasks/tasks_plugin.dart';
import '../plugins/market/market_plugin.dart';
import '../plugins/dating/dating_plugin.dart';
import 'api.dart';
import 'area_files.dart';

/// Alle Plugins, die mit Simul kommen, in der Reihenfolge der Übersicht. Ein
/// neues ist ein eigener Ordner unter `lib/src/plugins/` und eine Zeile hier.
const builtInPlugins = <SimulPlugin>[
  TasksPlugin(),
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
  MarketPlugin(),
  DatingPlugin(),
];

/// Was mitkommt. Wer die App erweitert, überschreibt dieses Verzeichnis. Tests
/// auch.
final bundledPluginsProvider = Provider<List<SimulPlugin>>(
  (ref) => builtInPlugins,
);

/// Alle Bereiche: die mitgelieferten und die aus Dateien.
final pluginsProvider = Provider<List<SimulPlugin>>((ref) {
  final own = ref.watch(areaFilesProvider).value ?? const [];
  return [
    ...ref.watch(bundledPluginsProvider),
    ...own.map((f) => f.plugin).nonNulls,
  ];
});
