import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'own_store.dart';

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

  Future<void> _copy(String text) async {
    final sure = await confirm(
      context,
      title: 'In die Zwischenablage?',
      text:
          'Andere Apps können die Zwischenablage lesen, manche Geräte '
          'gleichen sie mit anderen ab. Kopier danach etwas Belangloses.',
      action: 'Kopieren',
    );
    if (!sure || !mounted) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showNote(context, 'Kopiert');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final text = reportText(widget.store.entries, _choice);
    return Scaffold(
      appBar: AppBar(title: const Text('Fürs Arztgespräch')),
      bottomNavigationBar: BottomActions(
        secondary: OutlinedButton(
          key: const Key('report-csv'),
          onPressed: text.isEmpty
              ? null
              : () => _copy(reportCsv(widget.store.entries, _choice)),
          child: const Text('Als Tabelle'),
        ),
        primary: FilledButton(
          key: const Key('report-text'),
          onPressed: text.isEmpty ? null : () => _copy(text),
          child: const Text('Als Text'),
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
          const Heading('Vorschau'),
          Panel(
            child: Text(
              text.isEmpty ? 'In diesem Zeitraum steht nichts davon.' : text,
              key: const Key('report-preview'),
              style: TextStyle(
                color: text.isEmpty ? skin.textMuted : skin.text,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
