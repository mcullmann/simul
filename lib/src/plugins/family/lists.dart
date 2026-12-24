import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';
import 'things.dart';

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

  Future<void> _newList() async {
    final name = await askText(
      context,
      title: 'Neue Liste',
      action: 'Anlegen',
      label: 'Name',
      hint: 'Urlaub packen',
      maxLength: 40,
      lines: 1,
    );
    if (name == null || !mounted) return;
    await attempt(context, () async {
      final id = await _store.addList(name);
      if (mounted) setState(() => _list = id);
    });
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
    return PageList(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Choices(
                values: lists.keys,
                selected: (id) => id == list,
                label: (id) => lists[id]!,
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
          onSubmitted: (_) => _add(list),
          decoration: InputDecoration(
            labelText: list == shopList ? 'Was fehlt?' : 'Was ist zu tun?',
            hintText: list == shopList ? '2 l Milch' : null,
            counterText: '',
            suffixIcon: IconButton(
              key: const Key('item-add'),
              tooltip: 'Hinzufügen',
              onPressed: () => _add(list),
              icon: const Icon(Icons.add),
            ),
          ),
        ),
        const SizedBox(height: 10),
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
            list == shopList ? 'Zuletzt gekauft' : 'Erledigt',
            hint: list == shopList
                ? 'Antippen, wenn es wieder fehlt'
                : 'Verschwindet nach ${Item.memory.inDays} Tagen',
          ),
          if (list == shopList)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in done)
                  ActionChip(
                    key: Key('again-${item.key}'),
                    label: Text(item.value.title),
                    onPressed: () => attempt(context, () => _store.tick(item)),
                  ),
              ],
            )
          else
            for (final item in done) ItemTile(store: _store, item: item),
        ],
        if (list != shopList && list != todoList) ...[
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('list-drop'),
              onPressed: () => _dropList(list, lists[list]!),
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

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = item.value;
    final done = value.done != null;
    final who = value.who == store.host.me.id
        ? 'du'
        : store.member(value.who)?.user;
    final late =
        !done && value.due != null && value.due!.isBefore(dayOf(store.now));
    return ListTile(
      key: Key('item-${item.key}'),
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        key: Key('tick-${item.key}'),
        value: done,
        onChanged: (_) => attempt(context, () => store.tick(item)),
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
        if (who is PluginUser) shortName(who) else if (who is String) who,
      ]) {
        [] => null,
        final parts => Text(parts.join(' · ')),
      },
      onTap: done
          ? null
          : () => openSheet<void>(context, _ItemSheet(store, item)),
    );
  }
}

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
  late DateTime? _due = _old.due;
  late String _who = _old.who;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (await attempt(context, action) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final shop = _old.list == shopList;
    final people = [
      for (final member in store.members)
        if (!member.invited) member,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormText(
          key: const Key('item-title'),
          controller: _title,
          label: shop ? 'Was' : 'Aufgabe',
          maxLength: Item.maxTitle,
          onChanged: (_) => setState(() {}),
        ),
        if (shop)
          FormText(controller: _amount, label: 'Menge', maxLength: 30)
        else
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: PickField(
              key: const Key('item-due'),
              label: 'Bis (freiwillig)',
              value: _due == null ? null : showDay(_due!),
              icon: Icons.event_outlined,
              onClear: () => setState(() => _due = null),
              onTap: () async {
                final day = await pickDay(
                  context,
                  now: store.now,
                  initial: _due,
                  first: store.now,
                );
                if (day != null) setState(() => _due = day);
              },
            ),
          ),
        if (people.length > 1) ...[
          const Heading('Wer übernimmt es?'),
          Choices(
            values: people,
            selected: (m) => m.user.id == _who,
            label: (m) => m.isOwn ? 'Du' : shortName(m.user),
            keyOf: (m) => Key('who-${m.user.id}'),
            onTap: (m) =>
                setState(() => _who = _who == m.user.id ? '' : m.user.id),
          ),
        ],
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
                        () => store.saveItem(
                          Item(
                            list: _old.list,
                            title: _title.text.trim(),
                            amount: _amount.text.trim(),
                            who: _who,
                            due: _due,
                          ),
                          key: widget.item.key,
                        ),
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
