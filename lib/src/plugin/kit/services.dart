import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'ui.dart';

/// Zeigt die freigegebenen Dienste einer Art oder den Knopf zum Verbinden.
class ServiceGate extends StatefulWidget {
  const ServiceGate({
    super.key,
    required this.host,
    required this.kind,
    required this.builder,
  });

  final PluginHost host;
  final ServiceKind kind;

  /// Bekommt mindestens einen Dienst.
  final Widget Function(BuildContext context, List<PluginService> services)
  builder;

  @override
  State<ServiceGate> createState() => _ServiceGateState();
}

class _ServiceGateState extends State<ServiceGate> {
  late final _services = widget.host.services();

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _services,
    builder: (context, snapshot) {
      final all = snapshot.data;
      if (all == null) return const SizedBox.shrink();
      final services = [
        for (final s in all)
          if (s.kind == widget.kind) s,
      ];
      if (services.isNotEmpty) return widget.builder(context, services);
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: Key('connect-${widget.kind.name}'),
          onPressed: () => attempt(
            context,
            () => widget.host.connectService(context, widget.kind),
          ),
          icon: const Icon(Icons.add_link, size: 18),
          label: Text('${widget.kind.label} verbinden'),
        ),
      );
    },
  );
}

/// Ein Dienst, in dem der Nutzer Änderungen erlaubt hat. Gibt es keinen, fragt
/// Simul danach. `null`: abgebrochen oder nur zum Lesen erlaubt.
Future<PluginService?> writableService(
  BuildContext context,
  PluginHost host,
  ServiceKind kind,
) async {
  bool fits(PluginService service) => service.kind == kind && service.canWrite;
  PluginService? found;
  final asked = await attempt(context, () async {
    found = (await host.services().first).where(fits).firstOrNull;
    if (found == null && context.mounted) {
      found = await host.connectService(context, kind);
    }
  });
  final service = found;
  if (!asked || service == null) return null;
  if (fits(service)) return service;
  if (context.mounted) {
    showNote(context, 'In ${service.name} darf Simul nur lesen');
  }
  return null;
}
