import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'own_store.dart';
import 'take_out.dart';

/// Eigene Aufzeichnungen zum Mitnehmen. Vorher ist genau zu sehen, was
/// hinausgeht; Texte sind anfangs nicht dabei.
class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.host, required this.store});

  final PluginHost host;
  final OwnStore store;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  int? _days = 28;
  bool _mood = true;
  bool _texts = false;
  bool _table = false;
  late Set<String> _marks = {for (final m in widget.store.marks) m.id};

  ReportChoice get _choice => ReportChoice(
    from: _days == null ? null : addDays(dayOf(widget.store.now), 1 - _days!),
    mood: _mood,
    texts: _texts,
    marks: [
      for (final mark in widget.store.marks)
        if (_marks.contains(mark.id)) mark,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final text = _table
        ? reportCsv(widget.store.entries, _choice)
        : reportText(widget.store.entries, _choice);
    final empty = reportText(widget.store.entries, _choice).isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Zum Mitnehmen')),
      bottomNavigationBar: BottomActions(
        secondary: OutlinedButton(
          key: const Key('report-copy'),
          onPressed: empty ? null : () => copyOwn(context, widget.host, text),
          child: const Text('Kopieren'),
        ),
        primary: FilledButton(
          key: const Key('report-save'),
          onPressed: empty
              ? null
              : () => saveOwn(
                  context,
                  widget.host,
                  name: 'aufzeichnungen.${_table ? 'csv' : 'txt'}',
                  text: text,
                ),
          child: const Text('Als Datei'),
        ),
      ),
      body: PageList(
        children: [
          const Heading('Zeitraum'),
          Choices<int?>(
            values: const [14, 28, 90, null],
            selected: (days) => days == _days,
            label: (days) => switch (days) {
              14 => '2 Wochen',
              28 => '4 Wochen',
              90 => '3 Monate',
              _ => 'Alles',
            },
            keyOf: (days) => Key('report-days-$days'),
            onTap: (days) => setState(() => _days = days),
          ),
          const Heading('Was soll hinein?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('Befinden'),
                selected: _mood,
                onSelected: (value) => setState(() => _mood = value),
              ),
              for (final mark in widget.store.marks)
                FilterChip(
                  key: Key('report-mark-${mark.id}'),
                  label: Text(mark.name),
                  selected: _marks.contains(mark.id),
                  onSelected: (value) => setState(
                    () => _marks = value
                        ? {..._marks, mark.id}
                        : ({..._marks}..remove(mark.id)),
                  ),
                ),
              FilterChip(
                key: const Key('report-texts'),
                label: const Text('Meine Texte'),
                selected: _texts,
                onSelected: (value) => setState(() => _texts = value),
              ),
            ],
          ),
          const Heading('Form'),
          Segments(
            values: const [false, true],
            selected: _table,
            label: (table) => table ? 'Tabelle' : 'Text',
            keyOf: (table) => Key('report-table-$table'),
            onSelected: (table) => setState(() => _table = table),
          ),
          const Heading('Vorschau'),
          Panel(
            child: Text(
              empty ? 'In diesem Zeitraum steht nichts davon.' : text,
              key: const Key('report-preview'),
              style: TextStyle(
                color: empty ? skin.textMuted : skin.text,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
