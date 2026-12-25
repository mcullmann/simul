import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'own_store.dart';
import 'track_chart.dart';

/// Befinden und Merkmale über die Zeit, je Merkmal ein eigenes Bild. Simul
/// deutet nichts und stellt keine Zusammenhänge her.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.store});

  final OwnStore store;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final to = dayOf(store.now);
    final from = addDays(to, 1 - _days);
    final entries = [
      for (final entry in store.entries)
        if (!entry.at.isBefore(from) && entry.at.isBefore(addDays(to, 1)))
          entry,
    ];
    Widget chart(Mark mark) {
      final points = perDay(entries, (e) => e.values[mark.id]);
      return TrackChart(
        title: mark.name,
        points: points,
        from: from,
        to: to,
        min: 0,
        max: switch (mark.kind) {
          MarkKind.scale => 10,
          MarkKind.check => 1,
          MarkKind.number => max(
            1,
            points.fold(0.0, (top, p) => max(top, p.$2)).ceilToDouble(),
          ),
        },
        show: mark.kind == MarkKind.check
            ? (v) => v == 0
                  ? 'nein'
                  : v == 1
                  ? 'ja'
                  : 'teils'
            : mark.show,
        minLabel: '0',
        maxLabel: mark.kind == MarkKind.scale ? '10' : null,
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Verlauf')),
      body: PageList(
        children: [
          Segments(
            values: const [30, 90, 365],
            selected: _days,
            label: (days) => days == 365 ? '1 Jahr' : '$days Tage',
            keyOf: (days) => Key('history-$days'),
            onSelected: (days) => setState(() => _days = days),
          ),
          const SizedBox(height: 12),
          TrackChart(
            title: 'Befinden',
            points: perDay(entries, (e) => e.mood?.index.toDouble()),
            from: from,
            to: to,
            min: 0,
            max: (Mood.values.length - 1).toDouble(),
            show: (v) => Mood.values[v.round()].label,
          ),
          for (final mark in store.marks) chart(mark),
          Text(
            'Bei mehreren Einträgen an einem Tag steht hier die Mitte. Simul '
            'deutet nichts. Was es bedeutet, besprichst du am besten mit '
            'jemandem, der dich behandelt.',
            style: TextStyle(color: context.skin.textMuted, height: 1.4),
          ),
        ],
      ),
    );
  }
}
