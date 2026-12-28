import 'package:material_ui/material_ui.dart';

import '../program.dart';

const _maxText = 80;
const _maxItems = 200;

/// Etwas auf der Liste.
class ShoppingItem {
  ShoppingItem(this.id, this.text);

  final String id;
  final String text;

  /// Wer es hat. `null`: fehlt noch.
  String? by;
}

/// Der Stand der Liste. Bei widersprüchlichen Zügen gilt der spätere.
List<ShoppingItem> readShopping(Json data, Iterable<ProgramMove> moves) {
  final items = <String, ShoppingItem>{};
  void add(String id, Object? value) {
    final text = textIn(value, _maxText);
    if (text == null || items.length >= _maxItems) return;
    items.putIfAbsent(id, () => ShoppingItem(id, text));
  }

  if (data['items'] case final List<Object?> start) {
    for (final (i, text) in start.indexed) {
      add('anfang-$i', text);
    }
  }
  for (final move in moves) {
    if (move.data['add'] case final List<Object?> texts) {
      for (final (i, text) in texts.indexed) {
        add('${move.id}-$i', text);
      }
    }
    if (move.data['got'] case final String id) {
      items[id]?.by = move.data['on'] == true ? move.by : null;
    }
    if (move.data['remove'] case final List<Object?> ids) {
      ids.forEach(items.remove);
    }
  }
  return items.values.toList();
}

/// „Milch, 2 Brote“ und mehrere Zeilen werden mehrere Einträge.
List<String> splitItems(String text) => [
  for (final part in text.split(RegExp(r'[\n;]|,(?!\d)')))
    ?textIn(part, _maxText),
];

class ShoppingList extends ChatProgram {
  const ShoppingList();

  @override
  String get id => 'einkaufsliste';
  @override
  String get name => 'Einkaufsliste';
  @override
  String get tagline => 'Alle schreiben mit, wer etwas hat, hakt es ab.';
  @override
  IconData get icon => Icons.shopping_basket_outlined;

  @override
  Future<NewCard?> setUp(BuildContext context) async {
    final text = await askText(
      context,
      title: 'Einkaufsliste',
      label: 'Was wird gebraucht?',
      hint: 'Milch, Brot, Äpfel',
      note: 'Mit Komma oder in eigenen Zeilen. Alle im Chat können ergänzen.',
      action: 'In den Chat stellen',
      maxLength: 2000,
      lines: 8,
      valid: (text) => splitItems(text).isNotEmpty,
    );
    if (text == null) return null;
    final items = splitItems(text);
    return NewCard(
      title: name,
      data: {'items': items},
      text: '$name\n${items.map((i) => '• $i').join('\n')}',
    );
  }

  @override
  Widget buildCard(BuildContext context, ProgramTable table) =>
      _ShoppingCard(table: table);
}

class _ShoppingCard extends StatefulWidget {
  const _ShoppingCard({required this.table});

  final ProgramTable table;

  @override
  State<_ShoppingCard> createState() => _ShoppingCardState();
}

class _ShoppingCardState extends State<_ShoppingCard> {
  final _text = EmojiTextController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final items = splitItems(_text.text);
    if (items.isEmpty) return;
    _text.clear();
    // Für das Nächste bleibt das Feld offen.
    _focus.requestFocus();
    await widget.table.play(context, {'add': items});
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final table = widget.table;
    final items = readShopping(table.data, table.moves);
    final got = [
      for (final item in items)
        if (item.by != null) item,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          items.isEmpty
              ? 'Die Liste ist leer'
              : got.length == items.length
              ? 'Alles besorgt'
              : '${got.length} von ${items.length} besorgt',
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 4),
        for (final item in items)
          if (item.by == null) _item(item),
        for (final item in got) _item(item),
        const SizedBox(height: 8),
        TextField(
          key: const Key('shopping-add'),
          controller: _text,
          focusNode: _focus,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            hintText: 'Ergänzen',
            isDense: true,
            suffixIcon: IconButton(
              key: const Key('shopping-add-button'),
              tooltip: 'Auf die Liste',
              icon: const Icon(Icons.add),
              onPressed: _add,
            ),
          ),
        ),
        if (got.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('shopping-clear'),
              onPressed: () => table.play(context, {
                'remove': [for (final item in got) item.id],
              }),
              child: const Text('Erledigtes entfernen'),
            ),
          ),
      ],
    );
  }

  Widget _item(ShoppingItem item) {
    final skin = context.skin;
    final by = item.by;
    return InkWell(
      key: Key('shopping-${item.text}'),
      borderRadius: BorderRadius.circular(skin.controlRadius),
      onTap: () =>
          widget.table.play(context, {'got': item.id, 'on': by == null}),
      child: Semantics(
        checked: by != null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Icon(
                by == null ? Icons.circle_outlined : Icons.check_circle,
                size: 22,
                color: by == null ? skin.textMuted : skin.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: EmojiText(
                  item.text,
                  style: TextStyle(
                    color: by == null ? skin.text : skin.textMuted,
                    fontSize: 15,
                    decoration: by == null ? null : TextDecoration.lineThrough,
                  ),
                ),
              ),
              if (by != null)
                Text(
                  by == widget.table.me ? 'Du' : widget.table.nameOf(by),
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
