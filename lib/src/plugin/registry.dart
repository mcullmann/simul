import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugins/ask/ask_plugin.dart';
import '../plugins/generations/generations_plugin.dart';
import '../plugins/living/living_plugin.dart';
import '../plugins/neighbors/neighbors_plugin.dart';
import '../plugins/support/support_plugin.dart';
import '../plugins/tandem/tandem_plugin.dart';
import 'api.dart';
import 'area_files.dart';

/// Alle Plugins, die mit Simul kommen, in der Reihenfolge der Übersicht. Ein
/// neues ist ein eigener Ordner unter `lib/src/plugins/` und eine Zeile hier.
const builtInPlugins = <SimulPlugin>[
  AskPlugin(),
  NeighborsPlugin(),
  LivingPlugin(),
  TandemPlugin(),
  GenerationsPlugin(),
  SupportPlugin(),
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
