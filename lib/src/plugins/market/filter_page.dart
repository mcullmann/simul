import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'categories.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'search.dart';
import 'store.dart';

class RadiusChips extends StatelessWidget {
  const RadiusChips({super.key, required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final km in const [null, 5, 10, 25, 50, 100])
        ChoiceChip(
          label: Text(km == null ? 'Überall' : '$km km'),
          selected: value == km,
          showCheckmark: false,
          onSelected: (_) => onChanged(km),
        ),
    ],
  );
}

/// Alle Filter auf einer Seite. Liefert die neue Suche.
class FilterPage extends StatefulWidget {
  const FilterPage({super.key, required this.store});

  final MarketStore store;

  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  late final Query _old = widget.store.query;
  late PluginPlace? _home = widget.store.home;
  late String? _category = _old.category;
  late String? _part = _old.part;
  late int? _radius = _old.radiusKm;
  late final _conditions = {..._old.conditions};
  late bool _shipping = _old.shippingOnly;
  late bool _pictures = _old.picturesOnly;
  late bool _private = _old.privateOnly;
  late bool _free = _old.freeOnly;
  late final _min = TextEditingController(text: _amount(_old.minCents));
  late final _max = TextEditingController(text: _amount(_old.maxCents));
  late final _attributes = <String, Object>{..._old.attributes};

  /// Zählt hoch, wenn die Felder der Kategorie neu beginnen sollen.
  int _generation = 0;

  static String _amount(int? cents) =>
      cents == null ? '' : euros(cents).replaceAll(' €', '');

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Query get _query => Query(
    words: _old.words,
    types: _old.types,
    sort: _old.sort,
    category: _category,
    part: _part,
    minCents: parseEuros(_min.text),
    maxCents: parseEuros(_max.text),
    radiusKm: _home == null ? null : _radius,
    conditions: {..._conditions},
    shippingOnly: _shipping,
    picturesOnly: _pictures,
    privateOnly: _private,
    freeOnly: _free,
    attributes: {..._attributes},
  );

  void _setCategory(String? id) => setState(() {
    _category = id;
    _part = null;
    _attributes.clear();
    _generation++;
  });

  void _reset() => setState(() {
    _category = _part = _radius = null;
    _conditions.clear();
    _attributes.clear();
    _shipping = _pictures = _private = _free = false;
    _min.clear();
    _max.clear();
    _generation++;
  });

  void _range(String id, int index, String text) => setState(() {
    final range = switch (_attributes[id]) {
      final List<Object?> old => [...old],
      _ => <Object?>[null, null],
    };
    range[index] = num.tryParse(text.trim().replaceAll(',', '.'));
    if (range.every((v) => v == null)) {
      _attributes.remove(id);
    } else {
      _attributes[id] = range;
    }
  });

  @override
  Widget build(BuildContext context) {
    final category = _category == null ? null : categoryOf(_category);
    final count = search(widget.store.visible, _query, home: _home).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Filter'),
        actions: [
          TextButton(
            key: const Key('market-filter-reset'),
            onPressed: _reset,
            child: const Text('Zurücksetzen'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('market-filter-ok'),
                  onPressed: () {
                    if (_home != widget.store.home) widget.store.setHome(_home);
                    Navigator.pop(context, _query);
                  },
                  child: Text(
                    count == 1 ? '1 Anzeige zeigen' : '$count Anzeigen zeigen',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) => ListView(
          padding: EdgeInsets.symmetric(
            horizontal: sideMargin(box.maxWidth, 680),
            vertical: 4,
          ),
          children: [
            const Heading('Kategorie'),
            _chips([
              ('Alle', _category == null, () => _setCategory(null)),
              for (final c in categories)
                (c.label, _category == c.id, () => _setCategory(c.id)),
            ]),
            if (category != null && category.parts.isNotEmpty) ...[
              const SizedBox(height: 12),
              _chips([
                for (final MapEntry(:key, :value) in category.parts.entries)
                  (
                    value,
                    _part == key,
                    () => setState(() => _part = _part == key ? null : key),
                  ),
              ]),
            ],
            const Heading('Preis in Euro'),
            _pair(
              _field('von', controller: _min, key: 'market-min'),
              _field('bis', controller: _max, key: 'market-max'),
            ),
            const Heading('Umkreis'),
            const SizedBox(height: 6),
            PlaceField(
              host: widget.store.host,
              value: _home,
              onChanged: (place) => setState(() => _home = place),
            ),
            const SizedBox(height: 12),
            if (_home != null)
              RadiusChips(
                value: _radius,
                onChanged: (km) => setState(() => _radius = km),
              ),
            const Heading('Zustand'),
            _chips([
              for (final condition in Condition.values)
                (
                  condition.label,
                  _conditions.contains(condition),
                  () => setState(
                    () => _conditions.contains(condition)
                        ? _conditions.remove(condition)
                        : _conditions.add(condition),
                  ),
                ),
            ]),
            for (final attribute
                in category?.attributes ?? const <Attribute>[]) ...[
              Heading(
                attribute.unit.isEmpty
                    ? attribute.label
                    : '${attribute.label} in ${attribute.unit}',
              ),
              KeyedSubtree(
                key: ValueKey('${category!.id}-${attribute.id}-$_generation'),
                child: _attribute(attribute),
              ),
            ],
            const Heading('Nur zeigen'),
            _switch('Mit Versand', _shipping, (v) => _shipping = v),
            _switch('Mit Bild', _pictures, (v) => _pictures = v),
            _switch('Von Privat', _private, (v) => _private = v),
            _switch('Nicht reserviert', _free, (v) => _free = v),
          ],
        ),
      ),
    );
  }

  Widget _attribute(Attribute attribute) {
    final value = _attributes[attribute.id];
    if (attribute.isChoice) {
      return _chips([
        for (final option in attribute.options)
          (
            option,
            value == option,
            () => setState(
              () => value == option
                  ? _attributes.remove(attribute.id)
                  : _attributes[attribute.id] = option,
            ),
          ),
      ]);
    }
    if (attribute.isNumber) {
      final range = value is List ? value : const [null, null];
      return _pair(
        _field(
          'von',
          initial: range.firstOrNull,
          onChanged: (text) => _range(attribute.id, 0, text),
        ),
        _field(
          'bis',
          initial: range.elementAtOrNull(1),
          onChanged: (text) => _range(attribute.id, 1, text),
        ),
      );
    }
    return _field(
      'enthält',
      initial: value,
      number: false,
      onChanged: (text) => setState(
        () => text.trim().isEmpty
            ? _attributes.remove(attribute.id)
            : _attributes[attribute.id] = text.trim(),
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      const SizedBox(width: 12),
      Expanded(child: b),
    ],
  );

  Widget _field(
    String label, {
    TextEditingController? controller,
    Object? initial,
    ValueChanged<String>? onChanged,
    bool number = true,
    String? key,
  }) => TextFormField(
    key: key == null ? null : Key(key),
    controller: controller,
    initialValue: controller == null ? '${initial ?? ''}' : null,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    onChanged: onChanged ?? (_) => setState(() {}),
    decoration: InputDecoration(labelText: label),
  );

  Widget _chips(List<(String, bool, VoidCallback)> items) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (label, selected, tap) in items)
        FilterChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => tap(),
        ),
    ],
  );

  Widget _switch(String label, bool value, void Function(bool) set) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: (v) => setState(() => set(v)),
      );
}
