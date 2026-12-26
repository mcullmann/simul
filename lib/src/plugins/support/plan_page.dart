import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'own_store.dart';
import 'plan.dart';
import 'take_out.dart';

/// Der eigene Plan zum Lesen und Ändern, ein Abschnitt je Schritt.
class PlanPage extends StatelessWidget {
  const PlanPage({super.key, required this.host, required this.store});

  final PluginHost host;
  final OwnStore store;

  Future<void> _edit(BuildContext context, PlanPart part, [int? index]) async {
    final lines = store.plan[part];
    final old = index == null ? null : lines[index];
    final line = await openSheet<PlanLine>(
      context,
      _LineSheet(part: part, old: old),
    );
    if (line == null || !context.mounted) return;
    await attempt(
      context,
      () => store.setPlan(
        store.plan.change(part, [
          for (final (i, known) in lines.indexed)
            if (i != index) known else if (line.text.isNotEmpty) line,
          if (index == null) line,
        ]),
      ),
    );
  }

  Future<void> _call(BuildContext context, String number) async {
    if (!await host.dial(number) && context.mounted) {
      showNote(context, '$number ist kopiert.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Mein Plan'),
          actions: [
            if (!store.plan.isEmpty)
              PopupMenuButton<VoidCallback>(
                key: const Key('plan-more'),
                tooltip: 'Mehr',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('plan-file'),
                    value: () => saveOwn(
                      context,
                      host,
                      name: 'plan.txt',
                      text: store.plan.asText,
                    ),
                    child: const MenuLine(
                      Icons.save_alt_outlined,
                      'Als Datei speichern',
                    ),
                  ),
                  PopupMenuItem(
                    key: const Key('plan-copy'),
                    value: () => copyOwn(context, host, store.plan.asText),
                    child: const MenuLine(Icons.copy_outlined, 'Kopieren'),
                  ),
                ],
              ),
            QuitButton(host: host),
          ],
        ),
        body: PageList(
          children: [
            Text(
              store.plan.isEmpty
                  ? 'Schreib in einer ruhigen Stunde auf, was dir in einer '
                        'schweren hilft. Am besten zusammen mit jemandem, dem du '
                        'vertraust, oder in deiner Therapie. Der Plan liegt nur '
                        'auf diesem Gerät.'
                  : 'Geh ihn von oben nach unten durch. Hilft ein Schritt '
                        'nicht, nimm den nächsten. In Gefahr ruf gleich 112.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
            for (final part in PlanPart.values)
              Panel(
                title: part.title,
                hint: store.plan[part].isEmpty ? part.hint : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, line) in store.plan[part].indexed)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              line.text,
                              style: TextStyle(
                                color: skin.text,
                                fontSize: 16,
                                height: 1.4,
                              ),
                            ),
                          ),
                          if (line.number.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _call(context, line.number),
                              icon: const Icon(Icons.call_outlined, size: 18),
                              label: Text(line.number),
                            ),
                          IconButton(
                            key: Key('plan-${part.name}-$i'),
                            tooltip: 'Ändern',
                            onPressed: () => _edit(context, part, i),
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: skin.textMuted,
                            ),
                          ),
                        ],
                      ),
                    TextButton(
                      key: Key('plan-add-${part.name}'),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => _edit(context, part),
                      child: const Text('Eintragen'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Eine Zeile des Plans. Ohne Text gespeichert verschwindet sie.
class _LineSheet extends StatefulWidget {
  const _LineSheet({required this.part, this.old});

  final PlanPart part;
  final PlanLine? old;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final _text = TextEditingController(text: widget.old?.text);
  late final _number = TextEditingController(text: widget.old?.number);

  @override
  void dispose() {
    _text.dispose();
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        widget.part.title,
        style: TextStyle(
          color: context.skin.text,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 4),
      Text(widget.part.hint, style: TextStyle(color: context.skin.textMuted)),
      FormText(
        key: const Key('plan-text'),
        controller: _text,
        label: widget.part.hasNumber ? 'Name' : 'Eintrag',
        hint: widget.part.example,
        maxLength: 300,
        lines: widget.part.hasNumber ? 1 : 3,
        onChanged: (_) => setState(() {}),
      ),
      if (widget.part.hasNumber)
        FormText(
          key: const Key('plan-number'),
          controller: _number,
          label: 'Telefonnummer',
          maxLength: 40,
        ),
      const SizedBox(height: 16),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 8,
        children: [
          if (widget.old != null)
            TextButton(
              key: const Key('plan-remove'),
              onPressed: () => Navigator.pop(context, const PlanLine('')),
              child: const Text('Entfernen'),
            ),
          FilledButton(
            key: const Key('plan-save'),
            onPressed: _text.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    PlanLine(_text.text.trim(), _number.text.trim()),
                  ),
            child: const Text('Speichern'),
          ),
        ],
      ),
    ],
  );
}
