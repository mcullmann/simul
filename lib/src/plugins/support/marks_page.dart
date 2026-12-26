import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'own_store.dart';

/// Was jemand neben dem Befinden mitschreibt.
class MarksPage extends StatelessWidget {
  const MarksPage({super.key, required this.store});

  static const most = 12;

  final OwnStore store;

  Future<void> _add(BuildContext context, Mark mark) =>
      attempt(context, () => store.setMarks([...store.marks, mark]));

  Future<void> _own(BuildContext context) async {
    final mark = await openSheet<Mark>(context, const _MarkSheet());
    if (mark != null && context.mounted) await _add(context, mark);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final known = {for (final mark in store.marks) mark.id};
      final offers = [
        for (final mark in suggestedMarks)
          if (!known.contains(mark.id)) mark,
      ];
      final full = store.marks.length >= most;
      return Scaffold(
        appBar: AppBar(title: const Text('Merkmale')),
        body: PageList(
          width: 620,
          children: [
            Text(
              'Nimm nur, was du wirklich wissen willst. Weniger ist leichter '
              'durchzuhalten.',
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
            const SizedBox(height: 8),
            for (final mark in store.marks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(mark.name),
                subtitle: Text(
                  mark.unit.isEmpty
                      ? mark.kind.label
                      : '${mark.kind.label} in ${mark.unit}',
                ),
                trailing: IconButton(
                  key: Key('mark-drop-${mark.id}'),
                  tooltip: 'Nicht mehr mitschreiben',
                  onPressed: () => attempt(
                    context,
                    () => store.setMarks([
                      for (final other in store.marks)
                        if (other.id != mark.id) other,
                    ]),
                    done:
                        'Frühere Angaben bleiben gespeichert, bis du den '
                        'Eintrag entfernst.',
                  ),
                  icon: const Icon(Icons.close),
                ),
              ),
            if (full)
              const Notice(text: 'Mehr als zwölf Merkmale gehen nicht.')
            else ...[
              if (offers.isNotEmpty) ...[
                const Heading('Hinzufügen'),
                Choices(
                  values: offers,
                  selected: (_) => false,
                  label: (mark) => mark.name,
                  keyOf: (mark) => Key('mark-add-${mark.id}'),
                  onTap: (mark) => _add(context, mark),
                ),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const Key('mark-own'),
                  onPressed: () => _own(context),
                  child: const Text('Eigenes Merkmal'),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _MarkSheet extends StatefulWidget {
  const _MarkSheet();

  @override
  State<_MarkSheet> createState() => _MarkSheetState();
}

class _MarkSheetState extends State<_MarkSheet> {
  final _name = TextEditingController();
  final _unit = TextEditingController();
  MarkKind _kind = MarkKind.scale;

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FormText(
        key: const Key('mark-name'),
        controller: _name,
        label: 'Name',
        hint: 'Schwindel',
        maxLength: Mark.maxName,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      Choices(
        values: MarkKind.values,
        selected: (kind) => kind == _kind,
        label: (kind) => kind.label,
        keyOf: (kind) => Key('mark-kind-${kind.name}'),
        onTap: (kind) => setState(() => _kind = kind),
      ),
      if (_kind == MarkKind.number)
        FormText(
          key: const Key('mark-unit'),
          controller: _unit,
          label: 'Einheit',
          hint: 'Std.',
          maxLength: 12,
        ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          key: const Key('mark-save'),
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  Mark(
                    id: newKey(),
                    name: _name.text.trim(),
                    kind: _kind,
                    unit: _kind == MarkKind.number ? _unit.text.trim() : '',
                  ),
                ),
          child: const Text('Hinzufügen'),
        ),
      ),
    ],
  );
}
