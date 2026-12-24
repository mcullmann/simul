import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'area.dart';
import 'round.dart';

/// Womit man die Liste der Runden eingrenzt. Leeres grenzt nicht ein.
class RoundFilter {
  const RoundFilter({
    this.topics = const {},
    this.times = const {},
    this.own = const {},
    this.place,
    this.radius = 25,
  });

  final Set<String> topics;
  final Set<DayPart> times;

  /// Kennungen aus `RoundArea.filter`.
  final Set<String> own;
  final PluginPlace? place;
  final int radius;

  int get count => [
    topics.isNotEmpty,
    times.isNotEmpty,
    own.isNotEmpty,
    place != null,
  ].where((set) => set).length;

  bool passes(RoundArea area, Round round, DateTime now) =>
      (topics.isEmpty || topics.contains(round.topic)) &&
      (own.isEmpty || own.any((id) => area.passes(round, id))) &&
      Wish(
        topics: const [],
        times: times,
        place: place,
        radius: radius,
        until: now,
      ).suits(round, now);
}

class FilterSheet extends StatefulWidget {
  const FilterSheet({
    super.key,
    required this.area,
    required this.host,
    required this.filter,
  });

  final RoundArea area;
  final PluginHost host;
  final RoundFilter filter;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late final _topics = {...widget.filter.topics};
  late final _times = {...widget.filter.times};
  late final _own = {...widget.filter.own};
  late PluginPlace? _place = widget.filter.place;
  late int _radius = widget.filter.radius;

  void _toggle<T>(Set<T> set, T value) => setState(() {
    if (!set.remove(value)) set.add(value);
  });

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading('Thema'),
        Choices(
          values: area.topics.keys,
          selected: _topics.contains,
          label: area.topicName,
          keyOf: (topic) => Key('filter-$topic'),
          onTap: (topic) => _toggle(_topics, topic),
        ),
        const Heading('Zeit'),
        Choices(
          values: DayPart.values,
          selected: _times.contains,
          label: (time) => time.label,
          keyOf: (time) => Key('filter-${time.name}'),
          onTap: (time) => _toggle(_times, time),
        ),
        if (area.filter case (final title, final values)?) ...[
          Heading(title),
          Choices(
            values: values.keys,
            selected: _own.contains,
            label: (id) => values[id]!,
            keyOf: (id) => Key('filter-$id'),
            onTap: (id) => _toggle(_own, id),
          ),
        ],
        const Heading('Umkreis'),
        PlaceField(
          host: widget.host,
          value: _place,
          onChanged: (place) => setState(() => _place = place),
        ),
        if (_place != null) ...[
          const SizedBox(height: 10),
          RadiusChoice(
            value: _radius,
            onChanged: (radius) => setState(() => _radius = radius),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('filter-clear'),
                onPressed: () => Navigator.pop(context, const RoundFilter()),
                child: const Text('Alles zeigen'),
              ),
            ),
            Expanded(
              child: FilledButton(
                key: const Key('filter-ok'),
                onPressed: () => Navigator.pop(
                  context,
                  RoundFilter(
                    topics: _topics,
                    times: _times,
                    own: _own,
                    place: _place,
                    radius: _radius,
                  ),
                ),
                child: const Text('Anwenden'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class RadiusChoice extends StatelessWidget {
  const RadiusChoice({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Choices(
    values: const [5, 10, 25, 50, 100],
    selected: (km) => km == value,
    label: (km) => '$km km',
    keyOf: (km) => Key('radius-$km'),
    onTap: onChanged,
  );
}
