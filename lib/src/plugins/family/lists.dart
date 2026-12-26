import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'aisles.dart';
import 'amount.dart';
import 'people.dart';
import 'store.dart';
import 'things.dart';
import 'vikunja.dart';

/// Einkauf, Aufgaben und eigene Listen. Abhaken kann jeder.
class ListsPage extends StatefulWidget {
  const ListsPage({super.key, required this.store});

  final FamilyStore store;

  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  String _list = shopList;

  FamilyStore get _store => widget.store;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(String list) async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    _focus.requestFocus();
    final done = await attempt(context, () => _store.add(list, text));
    if (!done && mounted && _text.text.isEmpty) _text.text = text;
  }

  /// Übernimmt einen Vorschlag für das letzte Wort, die Menge davor bleibt.
  Future<void> _take(String list, String name) {
    final (before, last) = _split;
    final amount = Amount.split(last).$1;
    _text.text = '$before${amount.isEmpty ? name : '$amount $name'}';
    return _add(list);
  }

  /// Was vor dem letzten Komma steht und der Rest.
  (String, String) get _split {
    final text = _text.text;
    final cut = text.lastIndexOf(RegExp(r',\s')) + 1;
    return cut == 0
        ? ('', text)
        : ('${text.substring(0, cut)} ', text.substring(cut).trimLeft());
  }

  Future<void> _newList() async {
    final id = await openSheet<String>(context, _NewList(_store));
    if (id != null && mounted) setState(() => _list = id);
  }

  Future<void> _dropList(String id, String name) async {
    final sure = await confirm(
      context,
      title: 'Liste $name entfernen?',
      text: 'Sie verschwindet für alle, mit allem, was darauf steht.',
      action: 'Entfernen',
    );
    if (sure && mounted) await attempt(context, () => _store.dropList(id));
  }

  @override
  Widget build(BuildContext context) {
    final lists = _store.lists;
    final list = lists.containsKey(_list) ? _list : shopList;
    final (open, done) = (_store.open(list), _store.done(list));
    final shop = lists[list]!.shop;
    final hints = _store.suggest(list, _split.$2);
    final shelves = {for (final item in open) item.value.shelf};
    return PageList(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Choices(
                values: lists.keys,
                selected: (id) => id == list,
                label: (id) => lists[id]!.name,
                keyOf: (id) => Key('list-$id'),
                onTap: (id) => setState(() => _list = id),
              ),
            ),
            IconButton(
              key: const Key('list-new'),
              tooltip: 'Neue Liste',
              onPressed: _newList,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('item-text'),
          controller: _text,
          focusNode: _focus,
          maxLength: Item.maxTitle,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _add(list),
          decoration: InputDecoration(
            labelText: shop ? 'Was fehlt?' : 'Was ist zu tun?',
            hintText: shop ? '2 l Milch, Brot, 6 Eier' : null,
            counterText: '',
            suffixIcon: IconButton(
              key: const Key('item-add'),
              tooltip: 'Hinzufügen',
              onPressed: () => _add(list),
              icon: const Icon(Icons.add),
            ),
          ),
        ),
        if (hints.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in hints)
                ActionChip(
                  key: Key('hint-$name'),
                  label: Text(name),
                  onPressed: () => _take(list, name),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (shop && shelves.length > 1) ...[
          for (final aisle in _store.aisles)
            if (shelves.contains(aisle)) ...[
              _AisleTitle(aisle),
              for (final item in open)
                if (item.value.shelf == aisle)
                  ItemTile(store: _store, item: item),
            ],
        ] else
          for (final item in open) ItemTile(store: _store, item: item),
        if (open.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: EmptyHint(
              icon: Icons.checklist_outlined,
              text: 'Nichts offen',
            ),
          ),
        if (done.isNotEmpty) ...[
          Heading(
            shop ? 'Zuletzt gekauft' : 'Erledigt',
            hint: shop
                ? 'Antippen, wenn es wieder fehlt'
                : 'Verschwindet nach ${Item.memory.inDays} Tagen',
          ),
          if (shop)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in done.take(24))
                  ActionChip(
                    key: Key('again-${item.key}'),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(item.value.title)),
                        UnsentMark([item.card]),
                      ],
                    ),
                    onPressed: () => attempt(context, () => _store.tick(item)),
                  ),
              ],
            )
          else
            for (final item in done) ItemTile(store: _store, item: item),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('from-vikunja'),
            onPressed: () =>
                openPage<void>(context, VikunjaPage(store: _store, list: list)),
            icon: const Icon(Icons.playlist_add, size: 20),
            label: const Text('Aus Vikunja übernehmen'),
          ),
        ),
        if (shop && shelves.length > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('aisle-order'),
              onPressed: () => openSheet<void>(context, _AisleOrder(_store)),
              icon: const Icon(Icons.swap_vert, size: 20),
              label: const Text('Abteilungen ordnen'),
            ),
          ),
        if (list != shopList && list != todoList) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('list-drop'),
              onPressed: () => _dropList(list, lists[list]!.name),
              child: const Text('Liste entfernen'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Eine Zeile zum Abhaken. Antippen öffnet Menge, Tag und wer es übernimmt.
class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.store, required this.item});

  final FamilyStore store;
  final Shared<Item> item;

  Future<void> _tick(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await attempt(context, () => store.tick(item))) return;
    if (item.value.repeat == Repeat.none) return;
    // Wiederkehrendes verschwindet nicht unter „Erledigt“, deshalb der Weg
    // zurück hier.
    final next = store.item(item.key)?.value;
    if (next?.due == null) return;
    final who = store.person(next!.who);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            [
              'Nächstes Mal ${showDayNear(next.due!, store.now)}',
              if (who != null) who.label,
            ].join(', '),
          ),
          action: SnackBarAction(
            label: 'Rückgängig',
            onPressed: () => unawaited(
              store
                  .saveItem(item.value, key: item.key)
                  .onError<PluginException>((_, _) {}),
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = item.value;
    final done = value.done != null;
    final who = store.person(value.who);
    final late =
        !done && value.due != null && value.due!.isBefore(dayOf(store.now));
    return ListTile(
      key: Key('item-${item.key}'),
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        key: Key('tick-${item.key}'),
        value: done,
        onChanged: (_) => _tick(context),
      ),
      title: EmojiText(
        value.title,
        style: TextStyle(
          color: done ? skin.textMuted : skin.text,
          decoration: done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: switch ([
        if (value.amount.isNotEmpty) value.amount,
        if (value.due != null)
          '${late ? 'überfällig seit' : 'bis'} '
              '${showDayNear(value.due!, store.now)}',
        if (who != null) who.isOwn ? 'du' : who.name,
        if (value.repeat != Repeat.none && !done) value.repeat.label,
        if (value.note.isNotEmpty) value.note.replaceAll('\n', ' '),
      ]) {
        [] => null,
        final parts => Text(
          parts.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UnsentMark([item.card], key: ValueKey(item.key)),
          if (who != null && !done) ...[const SizedBox(width: 8), KinMark(who)],
        ],
      ),
      onTap: done
          ? null
          : () => openSheet<void>(context, _ItemSheet(store, item)),
    );
  }
}

class _AisleTitle extends StatelessWidget {
  const _AisleTitle(this.aisle);

  final Aisle aisle;

  @override
  Widget build(BuildContext context) => Padding(
    key: Key('aisle-${aisle.name}'),
    padding: const EdgeInsets.only(top: 14),
    child: Semantics(
      header: true,
      child: Text(
        aisle.label,
        style: TextStyle(
          color: context.skin.textMuted,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// So, wie man durch den eigenen Laden geht.
class _AisleOrder extends StatelessWidget {
  const _AisleOrder(this.store);

  final FamilyStore store;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading(
        'Abteilungen ordnen',
        hint: 'So, wie du durch deinen Laden gehst. Gilt nur für dieses Gerät.',
      ),
      ListenableBuilder(
        listenable: store,
        builder: (context, _) => ReorderableListView(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          physics: const NeverScrollableScrollPhysics(),
          onReorderItem: (from, to) {
            final order = [...store.aisles];
            order.insert(to, order.removeAt(from));
            attempt(context, () => store.setAisles(order));
          },
          children: [
            for (final (i, aisle) in store.aisles.indexed)
              ListTile(
                key: Key('order-${aisle.name}'),
                contentPadding: EdgeInsets.zero,
                title: Text(aisle.label),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _NewList extends StatefulWidget {
  const _NewList(this.store);

  final FamilyStore store;

  @override
  State<_NewList> createState() => _NewListState();
}

class _NewListState extends State<_NewList> {
  final _name = TextEditingController();
  bool _shop = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String? id;
    final done = await attempt(context, () async {
      id = await widget.store.addList(ItemList(_name.text.trim(), shop: _shop));
    });
    if (done && mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Neue Liste'),
      FormText(
        key: const Key('list-name'),
        controller: _name,
        label: 'Name',
        hint: _shop ? 'Baumarkt' : 'Urlaub packen',
        maxLength: 40,
        onChanged: (_) => setState(() {}),
      ),
      SwitchListTile(
        key: const Key('list-shop'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Zum Einkaufen'),
        subtitle: const Text('Mit Mengen, nach Abteilungen sortiert'),
        value: _shop,
        onChanged: (value) => setState(() => _shop = value),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('list-save'),
        onPressed: _name.text.trim().isEmpty ? null : _save,
        child: const Text('Anlegen'),
      ),
    ],
  );
}

/// Alles zu einem Eintrag: beim Einkauf Menge und Abteilung, sonst Tag,
/// Wiederholung und wer sich abwechselt.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet(this.store, this.item);

  final FamilyStore store;
  final Shared<Item> item;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  Item get _old => widget.item.value;
  late final _title = TextEditingController(text: _old.title);
  late final _amount = TextEditingController(text: _old.amount);
  late final _note = TextEditingController(text: _old.note);
  late Aisle _aisle = _old.shelf;
  late DateTime? _due = _old.due;
  late String _who = _old.who;
  late Repeat _repeat = _old.repeat;
  late final _turns = [..._old.turns];

  bool get _shop => widget.store.isShop(_old.list);
  bool get _takesTurns => !_shop && _repeat != Repeat.none && _turns.length > 1;

  @override
  void dispose() {
    for (final field in [_title, _amount, _note]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (await attempt(context, action) && mounted) Navigator.pop(context);
  }

  Item get _new {
    final title = _title.text.trim();
    final due = _repeat == Repeat.none ? _due : _due ?? dayOf(widget.store.now);
    return Item(
      list: _old.list,
      title: title,
      amount: _amount.text.trim(),
      // Nur merken, was vom Erratenen abweicht.
      aisle: _aisle == Aisle.of(title) ? null : _aisle,
      who: _takesTurns
          ? _turns.contains(_who)
                ? _who
                : _turns.first
          : _who,
      due: due,
      note: _note.text.trim(),
      repeat: _repeat,
      first: _repeat == Repeat.none
          ? null
          : _repeat == _old.repeat && due == _old.due
          ? _old.first ?? due
          : due,
      turns: _takesTurns ? _turns : const [],
      last: _old.last,
      lastBy: _old.lastBy,
    );
  }

  Future<void> _pickDue() async {
    final day = await pickDay(
      context,
      now: widget.store.now,
      initial: _due,
      first: widget.store.now,
    );
    if (day != null) setState(() => _due = day);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final by = store.person(_old.lastBy);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormText(
          key: const Key('item-title'),
          controller: _title,
          label: _shop ? 'Was' : 'Aufgabe',
          maxLength: Item.maxTitle,
          onChanged: (_) => setState(() {}),
        ),
        if (_shop) ...[
          FormText(
            key: const Key('item-amount'),
            controller: _amount,
            label: 'Menge',
            maxLength: 60,
          ),
          const SizedBox(height: 12),
          Picker(
            key: const Key('item-aisle'),
            label: 'Abteilung',
            values: Aisle.values,
            value: _aisle,
            show: (aisle) => aisle.label,
            onChanged: (aisle) => setState(() => _aisle = aisle ?? _aisle),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: PickField(
              key: const Key('item-due'),
              label: _repeat == Repeat.none
                  ? 'Bis (freiwillig)'
                  : 'Nächstes Mal',
              value: _due == null ? null : showDay(_due!, now: store.now),
              icon: Icons.event_outlined,
              onClear: () => setState(() => _due = null),
              onTap: _pickDue,
            ),
          ),
          const Heading('Wiederholung'),
          Choices(
            values: Repeat.values,
            selected: (repeat) => repeat == _repeat,
            label: (repeat) => repeat.label,
            keyOf: (repeat) => Key('item-repeat-${repeat.name}'),
            onTap: (repeat) => setState(() => _repeat = repeat),
          ),
        ],
        if (store.kin.length > 1) ...[
          const Heading('Wer übernimmt es?'),
          KinChoices(
            store: store,
            selected: (id) => id == _who,
            onTap: (id) => setState(() => _who = _who == id ? '' : id),
          ),
          if (!_shop && _repeat != Repeat.none) ...[
            const Heading(
              'Abwechseln',
              hint: 'In der Reihenfolge, in der du sie antippst.',
            ),
            KinChoices(
              store: store,
              keyName: 'turn',
              selected: _turns.contains,
              onTap: (id) => setState(() {
                if (!_turns.remove(id)) _turns.add(id);
              }),
            ),
            if (_takesTurns)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  [
                    for (final id in _turns)
                      if (store.person(id) case final kin?) kin.label,
                  ].join(', dann '),
                  key: const Key('item-turns'),
                  style: TextStyle(color: context.skin.textMuted),
                ),
              ),
          ],
        ],
        FormText(
          key: const Key('item-note'),
          controller: _note,
          label: 'Notiz (freiwillig)',
          lines: 4,
          maxLength: 1000,
        ),
        if (_old.last case final last? when !_shop)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              [
                'Zuletzt erledigt ${showDay(last, now: store.now)}',
                if (by != null) by.isOwn ? 'von dir' : 'von ${by.name}',
              ].join(' '),
              style: TextStyle(color: context.skin.textMuted),
            ),
          ),
        if (!_shop)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('item-to-vikunja'),
              onPressed: () => copyToVikunja(context, store, _new),
              icon: const Icon(Icons.outbox_outlined, size: 20),
              label: const Text('In meine Vikunja kopieren'),
            ),
          ),
        const SizedBox(height: 18),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('item-drop'),
                onPressed: () => _run(() => store.drop(widget.item)),
                child: const Text('Entfernen'),
              ),
            ),
            Expanded(
              child: FilledButton(
                key: const Key('item-save'),
                onPressed: _title.text.trim().isEmpty
                    ? null
                    : () => _run(
                        () => store.saveItem(_new, key: widget.item.key),
                      ),
                child: const Text('Speichern'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
