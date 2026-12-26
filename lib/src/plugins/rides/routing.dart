import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Was ein Routendienst über eine Strecke sagt.
typedef Road = ({int km, int minutes});

/// Fragt den Dienst des Nutzers nach Länge und Dauer. Er erfährt nur die Mitten
/// der Postleitzahlgebiete, die auch auf der Tafel stehen.
Future<Road> askRoad(
  PluginHost host,
  PluginService service,
  List<PluginPlace> stops,
) async {
  final points = [
    for (final stop in stops)
      if (placeToData(stop) case {
        'lat': final double lat,
        'lon': final double lon,
      })
        (lat, lon),
  ];
  final request = service.kind == ServiceKind.valhalla
      ? ServiceRequest.json('POST', 'route', {
          'locations': [
            for (final (lat, lon) in points) {'lat': lat, 'lon': lon},
          ],
          'costing': 'auto',
          'units': 'kilometers',
          'directions_type': 'none',
        })
      : ServiceRequest(
          'route/v1/driving/'
          '${[for (final (lat, lon) in points) '$lon,$lat'].join(';')}',
          query: const {'overview': 'false', 'steps': 'false'},
        );
  final answer = await host.request(service.id, request);
  final road = answer.ok ? readRoad(answer.json) : null;
  if (road == null) {
    throw const PluginException(
      'Der Dienst kennt zu dieser Strecke keinen Weg.',
    );
  }
  return road;
}

/// Liest die Antwort von OSRM oder Valhalla. `null`: nichts Brauchbares.
Road? readRoad(Object? json) => switch (json) {
  {
    'routes': [
      {'distance': final num meters, 'duration': final num seconds},
      ...,
    ],
  } =>
    _road(meters / 1000, seconds),
  {'trip': {'summary': {'length': final num km, 'time': final num seconds}}} =>
    _road(km.toDouble(), seconds),
  _ => null,
};

Road? _road(double km, num seconds) =>
    km.isFinite && seconds.isFinite && km > 0 && km <= 5000 && seconds > 0
    // Abgerundet, weil an der Länge die Grenze für die Beteiligung hängt.
    ? (km: max(1, km.floor()), minutes: (seconds / 60).ceil().clamp(1, 3000))
    : null;

/// Fragt nach Länge und Dauer von [stops], über den Dienst des Nutzers.
class RoadButton extends StatefulWidget {
  const RoadButton({
    super.key,
    required this.host,
    required this.stops,
    required this.onRoad,
  });

  final PluginHost host;

  /// Leer, solange die Strecke nicht feststeht.
  final List<PluginPlace> stops;
  final ValueChanged<Road> onRoad;

  @override
  State<RoadButton> createState() => _RoadButtonState();
}

class _RoadButtonState extends State<RoadButton> {
  static const _kinds = [ServiceKind.osrm, ServiceKind.valhalla];
  late final _services = widget.host.services();
  bool _busy = false;

  Future<void> _ask(PluginService service) async {
    setState(() => _busy = true);
    await attempt(context, () async {
      final road = await askRoad(widget.host, service, widget.stops);
      if (mounted) widget.onRoad(road);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _connect() async {
    final kind = await openSheet<ServiceKind>(
      context,
      Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Routendienst verbinden'),
            Text(
              'Ein Dienst, den du selbst betreibst oder dem du vertraust. Er '
              'erfährt Start, Ziel und Zwischenhalte als Mitte des '
              'Postleitzahlgebiets, dazu deine IP-Adresse und den Zeitpunkt. '
              'Er fragt nur, wenn du auf „Länge berechnen“ tippst.',
              style: TextStyle(color: context.skin.textMuted, height: 1.4),
            ),
            const SizedBox(height: 12),
            for (final kind in _kinds)
              ListTile(
                key: Key('road-${kind.name}'),
                title: Text(kind.label),
                onTap: () => Navigator.pop(context, kind),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    await attempt(context, () => widget.host.connectService(context, kind));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _services,
    builder: (context, snapshot) {
      final service = (snapshot.data ?? const <PluginService>[])
          .where((s) => _kinds.contains(s.kind))
          .firstOrNull;
      return Align(
        alignment: Alignment.centerLeft,
        child: service == null
            ? TextButton(
                key: const Key('road-connect'),
                onPressed: _connect,
                child: const Text('Eigenen Routendienst verbinden'),
              )
            : TextButton.icon(
                key: const Key('road-ask'),
                onPressed: _busy || widget.stops.isEmpty
                    ? null
                    : () => _ask(service),
                icon: const Icon(Icons.route_outlined, size: 18),
                label: Text('Länge berechnen (${service.name})'),
              ),
      );
    },
  );
}
