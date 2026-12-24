import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugins/dating/dating_plugin.dart';
import 'api.dart';

/// Alle Plugins, die mit Simul kommen, in der Reihenfolge der Übersicht. Ein
/// neues ist ein eigener Ordner unter `lib/src/plugins/` und eine Zeile hier.
const builtInPlugins = <SimulPlugin>[DatingPlugin()];

/// Wer die App erweitert, überschreibt dieses Verzeichnis. Tests auch.
final pluginsProvider = Provider<List<SimulPlugin>>((ref) => builtInPlugins);
