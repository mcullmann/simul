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
