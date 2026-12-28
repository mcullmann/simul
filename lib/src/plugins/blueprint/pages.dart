import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'blueprint.dart';
import 'store.dart';
import 'values.dart';

BoardWords wordsOf(Blueprint blueprint) => BoardWords(
  one: blueprint.boardOne,
  many: blueprint.boardMany,
  newOne: '${blueprint.boardOne} eröffnen',
  icon: blueprint.icon,
  headline: blueprint.name,
  intro:
      '${blueprint.tagline} Tritt bei, wo es das schon gibt, oder eröffne es '
      'selbst und lade andere ein.',
  searchLabel: 'Ort oder Name',
  nameHint: 'Lindenviertel',
  options: [
    for (final access in blueprint.access)
      switch (access) {
        BoardAccess.closed => closedBoard,
        BoardAccess.sealed => sealedBoard,
        BoardAccess.onRequest => requestBoard,
        BoardAccess.open => openBoard,
      },
  ],
);

Widget _start(BlueprintStore store, WidgetBuilder builder) => StoreBuilder(
  store: store,
  start: BoardsView(
    store: store,
    words: wordsOf(store.blueprint),
    isStart: true,
  ),
  builder: builder,
);

void _create(BuildContext context, BlueprintStore store) =>
    openPage<void>(context, EditPage(store: store));

/// Alle Einträge mit Suche und Filtern.
class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, required this.store});

  final BlueprintStore store;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  Filter _filter = const Filter();

  BlueprintStore get _store => widget.store;
  Blueprint get _blueprint => widget.store.blueprint;

  Future<void> _choose() => openSheet<void>(
    context,
    _FilterSheet(
      store: _store,
      filter: _filter,
      onChanged: (filter) => setState(() => _filter = filter),
    ),
  );

  @override
  Widget build(BuildContext context) => _start(_store, (context) {
    final found = _store.search(_filter);
    return WithAction(
      label: _blueprint.newEntry,
      icon: Icons.add,
      actionKey: const Key('entry-new'),
      onPressed: () => _create(context, _store),
      child: PageList(
        children: [
          BoardBar(store: _store, words: wordsOf(_blueprint)),
          const SizedBox(height: 4),
          TextField(
            key: const Key('entry-search'),
            onChanged: (text) =>
                setState(() => _filter = _filter.copyWith(words: text)),
            decoration: InputDecoration(
              hintText: '${_blueprint.entryMany} durchsuchen',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                key: const Key('entry-filter'),
                tooltip: 'Eingrenzen',
                onPressed: _choose,
                icon: Badge(
                  isLabelVisible: _filter.count > 0,
                  label: Text('${_filter.count}'),
                  child: const Icon(Icons.tune),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (final entry in found) EntryTile(store: _store, entry: entry),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: _store.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : EmptyHint(
                      icon: _blueprint.icon,
                      text: _store.all.isEmpty
                          ? 'Hier stehen die ${_blueprint.entryMany} aller Mitglieder'
                          : 'Nichts gefunden',
                    ),
            ),
          if (_store.hasOlder && !_store.isLoading)
            TextButton(
              onPressed: _store.loadOlder,
              child: const Text('Ältere laden'),
            ),
        ],
      ),
    );
  });
}

/// Die eigenen Einträge.
class MinePage extends StatelessWidget {
  const MinePage({super.key, required this.store});

  final BlueprintStore store;

  @override
  Widget build(BuildContext context) => _start(store, (context) {
    final mine = store.mine;
    return WithAction(
      label: store.blueprint.newEntry,
      icon: Icons.add,
      actionKey: const Key('entry-new'),
      onPressed: () => _create(context, store),
      child: PageList(
        children: [
          for (final entry in mine)
            EntryTile(
              store: store,
              entry: entry,
              note: 'Zu sehen bis ${showDay(store.until(entry))}',
            ),
          if (mine.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: EmptyHint(
                icon: Icons.person_outline,
                text: 'Hier stehen deine Einträge',
              ),
            ),
        ],
      ),
    );
  });
}

class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.store,
    required this.entry,
    this.note,
  });

  final BlueprintStore store;
  final Entry<Record> entry;

  /// Statt Name und Alter.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final blueprint = store.blueprint;
    final Record(:values, :status) = entry.value;
    final km = store.distance(entry.value);
    return Panel(
      key: Key('entry-${entry.key}'),
      padding: const EdgeInsets.all(12),
      onTap: () =>
          openPage<void>(context, EntryPage(store: store, id: entry.id)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (blueprint.images > 0) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(skin.controlRadius),
              child: SizedBox.square(
                dimension: 84,
                child: switch (entry.card.images.firstOrNull) {
                  final image? => store.host.picture(image),
                  null => NoPicture(icon: blueprint.icon),
                },
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  store.titleOf(entry.value),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Facts([
                  for (final id in blueprint.facts)
                    showFact(blueprint.field(id), values[id]),
                  if (km != null) km < 3 ? 'in der Nähe' : '${km.round()} km',
                ]),
                const SizedBox(height: 4),
                Facts([
                  note ?? shortName(entry.sender),
                  if (note == null) showAgo(entry.since),
                ], lines: 1),
                if (status > 0) ...[
                  const SizedBox(height: 8),
                  Tag(blueprint.status[status]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ein Eintrag mit allen Angaben.
class EntryPage extends StatelessWidget {
  const EntryPage({super.key, required this.store, required this.id});

  final BlueprintStore store;
  final String id;

  Future<void> _write(BuildContext context, Entry<Record> entry) async {
    final blueprint = store.blueprint;
    final text = await askText(
      context,
      title: blueprint.contact,
      action: 'Senden',
      label: 'Nachricht',
      hint: blueprint.contactHint,
      maxLength: 1000,
      lines: 6,
      required: false,
    );
    if (text == null || !context.mounted) return;
    final navigator = Navigator.of(context);
    await attempt(context, () async {
      final chat = await store.write(entry, text);
      navigator.popUntil((route) => route.isFirst);
      store.host.openChat(chat);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final entry = store.find(id);
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.event_busy_outlined,
            text: 'Diesen Eintrag gibt es nicht mehr',
          ),
        );
      }
      return _page(context, entry);
    },
  );

  Widget _page(BuildContext context, Entry<Record> entry) {
    final skin = context.skin;
    final blueprint = store.blueprint;
    final Record(:values, :status) = entry.value;
    final images = entry.card.images;
    final chat = chatsAbout(store, entry).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (!entry.isOwn)
            IconButton(
              key: const Key('entry-save'),
              tooltip: 'Merken',
              onPressed: () => store.toggleSaved(entry),
              icon: Icon(
                store.saved.contains(entry.id)
                    ? Icons.bookmark
                    : Icons.bookmark_border,
              ),
            ),
          CardMenu(
            host: store.host,
            onRemove: store.removeCard,
            card: entry.card,
            moderates: store.moderates(entry.boardId),
            onGone: () => Navigator.maybePop(context),
          ),
        ],
      ),
      body: PageList(
        children: [
          if (images.isNotEmpty)
            SizedBox(
              height: 280,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) => ClipRRect(
                  borderRadius: BorderRadius.circular(skin.cardRadius),
                  child: AspectRatio(
                    aspectRatio: switch (images[index]) {
                      PluginImage(:final width?, :final height?)
                          when height > 0 =>
                        (width / height).clamp(0.6, 1.8),
                      _ => 1,
                    },
                    child: store.host.picture(images[index]),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          SelectableText(
            store.titleOf(entry.value),
            style: TextStyle(
              color: skin.text,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (status > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tag(blueprint.status[status]),
              ),
            ),
          const SizedBox(height: 12),
          Details([
            for (final field in blueprint.fields)
              if (field.type != FieldType.long && field.id != blueprint.title)
                (field.label, showValue(field, values[field.id])),
          ]),
          for (final field in blueprint.fields)
            if (field.type == FieldType.long && values[field.id] != null) ...[
              Heading(field.label),
              EmojiText(
                '${values[field.id]}',
                style: TextStyle(color: skin.text, height: 1.4),
              ),
            ],
          const SizedBox(height: 20),
          Row(
            children: [
              store.host.avatar(entry.sender, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shortName(entry.sender),
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Facts([
                      store.board(entry.boardId)?.name,
                      showAgo(entry.since),
                    ]),
                  ],
                ),
              ),
            ],
          ),
          if (entry.isOwn) ..._own(context, entry),
        ],
      ),
      bottomNavigationBar: BottomActions(
        secondary: entry.isOwn
            ? OutlinedButton(
                key: const Key('entry-extend'),
                onPressed: () => attempt(
                  context,
                  () => store.extend(entry),
                  done: 'Verlängert um ${blueprint.days} Tage',
                ),
                child: const Text('Verlängern'),
              )
            : null,
        primary: entry.isOwn
            ? FilledButton(
                key: const Key('entry-edit'),
                onPressed: () => openPage<void>(
                  context,
                  EditPage(store: store, entry: entry),
                ),
                child: const Text('Bearbeiten'),
              )
            : FilledButton(
                key: const Key('entry-contact'),
                onPressed: chat == null
                    ? () => _write(context, entry)
                    : () {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                        store.host.openChat(chat.id);
                      },
                child: Text(chat == null ? blueprint.contact : 'Zum Gespräch'),
              ),
      ),
    );
  }

  List<Widget> _own(BuildContext context, Entry<Record> entry) {
    final stages = store.blueprint.status;
    return [
      if (stages.length > 1) ...[
        const Heading('Stand'),
        Choices(
          values: List.generate(stages.length, (i) => i),
          selected: (i) => i == entry.value.status,
          label: (i) => stages[i],
          keyOf: (i) => Key('status-$i'),
          onTap: (i) => attempt(context, () => store.setStatus(entry, i)),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        'Zu sehen bis ${showDay(store.until(entry))}',
        style: TextStyle(color: context.skin.textMuted),
      ),
    ];
  }
}

/// Einen Eintrag anlegen oder ändern.
class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.store, this.entry});

  final BlueprintStore store;
  final Entry<Record>? entry;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late Values _values = widget.entry?.value.values ?? const {};
  late List<CardImage> _images = [...?widget.entry?.card.images];
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  Blueprint get _blueprint => widget.store.blueprint;

  Future<void> _addImages() => attempt(context, () async {
    final picked = await widget.store.host.pickImages();
    if (!mounted) return;
    setState(
      () => _images = [..._images, ...picked].take(_blueprint.images).toList(),
    );
  });

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.entry == null ? _blueprint.newEntry : 'Bearbeiten',
    action: widget.entry == null ? 'Veröffentlichen' : 'Speichern',
    missing: missingIn(_blueprint.fields, _values),
    onSave: (context) async {
      final said = _values.values.whereType<String>().join('\n');
      if (!await checkPersonal(context, said) || !context.mounted) return false;
      return attempt(
        context,
        () => widget.store.save(
          _board!,
          _values,
          images: _images,
          old: widget.entry,
        ),
      );
    },
    children: [
      if (_blueprint.images > 0) ...[
        SizedBox(
          height: 96,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final image in _images)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _Picked(
                    image: image,
                    host: widget.store.host,
                    onRemove: () => setState(
                      () => _images = [
                        for (final other in _images)
                          if (!identical(other, image)) other,
                      ],
                    ),
                  ),
                ),
              if (_images.length < _blueprint.images)
                SizedBox(
                  height: 96,
                  child: OutlinedButton.icon(
                    key: const Key('entry-images'),
                    onPressed: _addImages,
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: const Text('Fotos'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
      FieldForm(
        host: widget.store.host,
        fields: _blueprint.fields,
        values: _values,
        onChanged: (values) => setState(() => _values = values),
      ),
      if (widget.entry == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'Wohin?',
          onChanged: (id) => setState(() => _board = id),
        ),
    ],
  );
}

class _Picked extends StatelessWidget {
  const _Picked({
    required this.image,
    required this.host,
    required this.onRemove,
  });

  final CardImage image;
  final PluginHost host;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(context.skin.controlRadius),
    child: SizedBox.square(
      dimension: 96,
      child: Stack(
        fit: StackFit.expand,
        children: [
          switch (image) {
            NewImage(:final bytes) => Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheHeight: 288,
              errorBuilder: (_, _, _) =>
                  const NoPicture(icon: Icons.broken_image_outlined),
            ),
            final PluginImage sent => host.picture(sent),
          },
          Align(
            alignment: Alignment.topRight,
            child: IconButton.filledTonal(
              tooltip: 'Entfernen',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.store,
    required this.filter,
    required this.onChanged,
  });

  final BlueprintStore store;
  final Filter filter;
  final ValueChanged<Filter> onChanged;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  static const _radii = [5, 10, 25, 50, 100];

  late Filter _filter = widget.filter;

  void _set(Filter filter) {
    setState(() => _filter = filter);
    widget.onChanged(filter);
  }

  Widget _part(BlueprintField field) {
    final chosen = _filter.chosen[field.id] ?? const <String>{};
    void toggle(String option) => _set(
      _filter.copyWith(
        chosen: {
          ..._filter.chosen,
          field.id: chosen.contains(option)
              ? ({...chosen}..remove(option))
              : {...chosen, option},
        },
      ),
    );
    return switch (field.type) {
      FieldType.choice || FieldType.choices => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(field.label),
          Choices(
            values: field.options,
            selected: chosen.contains,
            label: (option) => option,
            keyOf: (option) => Key('filter-${field.id}-$option'),
            onTap: toggle,
          ),
        ],
      ),
      FieldType.yesno => SwitchListTile(
        key: Key('filter-${field.id}'),
        contentPadding: EdgeInsets.zero,
        title: Text(field.label),
        value: chosen.isNotEmpty,
        onChanged: (_) => toggle('Ja'),
      ),
      FieldType.number => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
          key: Key('filter-${field.id}'),
          initialValue: switch (_filter.limits[field.id]) {
            final limit? => showNumber(limit),
            null => '',
          },
          keyboardType: TextInputType.number,
          onChanged: (text) => _set(
            _filter.copyWith(
              limits: {
                for (final MapEntry(:key, :value) in _filter.limits.entries)
                  if (key != field.id) key: value,
                field.id: ?parseNumber(text),
              },
            ),
          ),
          decoration: InputDecoration(
            labelText: '${field.label} höchstens',
            suffixText: field.unit.isEmpty ? null : field.unit,
          ),
        ),
      ),
      FieldType.place => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(field.label, hint: 'Dein Ort bleibt auf diesem Gerät.'),
          PlaceField(
            host: widget.store.host,
            value: widget.store.home,
            fieldKey: Key('filter-${field.id}'),
            onChanged: (place) {
              widget.store.setHome(place);
              _set(
                _filter.copyWith(
                  near: place == null
                      ? ({..._filter.near}..remove(field.id))
                      : {..._filter.near, field.id},
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Choices(
            values: _radii,
            selected: (km) =>
                km == _filter.radius && _filter.near.contains(field.id),
            label: (km) => '$km km',
            onTap: (km) {
              final same =
                  km == _filter.radius && _filter.near.contains(field.id);
              _set(
                _filter.copyWith(
                  radius: km,
                  near: same || widget.store.home == null
                      ? ({..._filter.near}..remove(field.id))
                      : {..._filter.near, field.id},
                ),
              );
            },
          ),
        ],
      ),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      SwitchListTile(
        key: const Key('filter-saved'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Nur Gemerkte'),
        value: _filter.saved,
        onChanged: (on) => _set(_filter.copyWith(saved: on)),
      ),
      for (final field in widget.store.blueprint.fields)
        if (field.filter) _part(field),
      const SizedBox(height: 20),
      Row(
        children: [
          TextButton(
            onPressed: () {
              widget.onChanged(Filter(words: _filter.words));
              Navigator.pop(context);
            },
            child: const Text('Zurücksetzen'),
          ),
          const Spacer(),
          FilledButton(
            key: const Key('filter-done'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Anzeigen'),
          ),
        ],
      ),
    ],
  );
}
