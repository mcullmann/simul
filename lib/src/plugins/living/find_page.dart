import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'form.dart';
import 'home.dart';
import 'home_page.dart';
import 'parts.dart';
import 'search.dart';
import 'store.dart';

class FindPage extends StatelessWidget {
  FindPage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  Widget _tile(BuildContext context, Entry<Home> entry) => HomeTile(
    store: store,
    entry: entry,
    onOpen: () => openHome(context, store, entry.id),
  );

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: livingStart(store),
    builder: (context) {
      final (shown, unclear) = (store.shown, store.unclear);
      return WithAction(
        actionKey: const Key('home-new'),
        label: 'Eintrag erstellen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditHome(store: store)),
        child: LayoutBuilder(
          builder: (context, box) => PageList(
            width: homesWidth,
            children: [
              BoardBar(store: store, words: livingBoards),
              const SizedBox(height: 8),
              _Bar(store: store),
              const SizedBox(height: 12),
              ...homeRows(box.maxWidth - 32, [
                for (final entry in shown) _tile(context, entry),
              ]),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: store.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : EmptyHint(
                          icon: Icons.apartment_outlined,
                          text: store.open.any((h) => !h.isOwn)
                              ? 'Nichts passt zu deiner Auswahl'
                              : 'Hier steht noch nichts',
                        ),
                ),
              if (unclear.isNotEmpty) ...[
                const Heading(
                  'Warmmiete nicht angegeben',
                  hint: 'Passt sonst zu deiner Auswahl. Frag nach den Kosten.',
                ),
                ...homeRows(box.maxWidth - 32, [
                  for (final entry in unclear) _tile(context, entry),
                ]),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Angebote oder Gesuche, Art, Auswahl und Reihenfolge.
class _Bar extends StatelessWidget {
  const _Bar({required this.store});

  final LivingStore store;

  Future<void> _keep(BuildContext context) => attempt(
    context,
    () => store.addAlert(store.filter),
    done: 'Gemerkt. Neue Treffer meldet Simul, solange es läuft.',
  );

  @override
  Widget build(BuildContext context) {
    final filter = store.filter;
    void set(HomeFilter value) =>
        attempt(context, () => store.setFilter(value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Segments(
            values: const [false, true],
            selected: filter.seeks,
            label: (seeks) => seeks ? 'Gesuche' : 'Angebote',
            keyOf: (seeks) => Key(seeks ? 'find-seeks' : 'find-offers'),
            onSelected: (seeks) =>
                set(filter.copyWith(seeks: seeks, types: const {})),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final type in HomeType.values)
                if (type.isSeek == filter.seeks)
                  FilterChip(
                    key: Key('find-${type.name}'),
                    label: Text(type.short),
                    selected: filter.types.contains(type),
                    onSelected: (on) => set(
                      filter.copyWith(
                        types: on
                            ? {...filter.types, type}
                            : ({...filter.types}..remove(type)),
                      ),
                    ),
                  ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('home-filter'),
                  onPressed: () =>
                      openPage<bool>(context, FilterPage(store: store)),
                  icon: const Icon(Icons.tune),
                  label: Text(
                    filter.facts.isEmpty
                        ? 'Eingrenzen'
                        : filter.facts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            PopupMenuButton<HomeOrder>(
              key: const Key('home-order'),
              tooltip: 'Reihenfolge: ${filter.order.label}',
              icon: const Icon(Icons.sort),
              initialValue: filter.order,
              onSelected: (order) => set(filter.copyWith(order: order)),
              itemBuilder: (_) => [
                for (final order in HomeOrder.values)
                  if (order != HomeOrder.near || filter.place != null)
                    PopupMenuItem(value: order, child: Text(order.label)),
              ],
            ),
            if (!filter.isEmpty)
              IconButton(
                key: const Key('home-alert'),
                tooltip: 'Als Suchauftrag merken',
                onPressed: store.hasAlert(filter) ? null : () => _keep(context),
                icon: const Icon(Icons.notification_add_outlined),
              ),
          ],
        ),
      ],
    );
  }
}

/// Alles zum Eingrenzen auf einer Seite.
class FilterPage extends StatefulWidget {
  const FilterPage({super.key, required this.store});

  final LivingStore store;

  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  late final HomeFilter _old = widget.store.filter;
  late PluginPlace? _place = _old.place;
  late int _km = _old.km;
  late DateTime? _by = _old.by;
  late Set<Feature> _features = _old.features;
  late bool _noWbs = _old.noWbs;
  late final _rent = TextEditingController(text: moneyText(_old.rent));
  late final _rooms = TextEditingController(text: roomsText(_old.rooms));
  late final _size = TextEditingController(text: '${_old.size ?? ''}');

  @override
  void dispose() {
    _rent.dispose();
    _rooms.dispose();
    _size.dispose();
    super.dispose();
  }

  void _refresh([Object? _]) => setState(() {});

  int? _readSize(String text) => readWhole(text, max: Home.maxSize);

  String? get _missing {
    if (isBad(_rent, readMoney)) return 'Prüfe die Miete.';
    if (isBad(_rooms, readRooms)) return 'Prüfe die Zimmer.';
    if (isBad(_size, _readSize)) return 'Prüfe die Fläche.';
    return null;
  }

  Future<bool> _save(BuildContext context) => attempt(
    context,
    () => widget.store.setFilter(
      HomeFilter(
        seeks: _old.seeks,
        types: _old.types,
        place: _place,
        km: _km,
        rent: readMoney(_rent.text),
        rooms: readRooms(_rooms.text),
        size: _readSize(_size.text),
        by: _by,
        features: _features,
        noWbs: _noWbs,
        order: _place == null && _old.order == HomeOrder.near
            ? HomeOrder.newest
            : _old.order,
      ),
    ),
  );

  Future<void> _reset() async {
    final done = await attempt(
      context,
      () => widget.store.setFilter(
        HomeFilter(seeks: _old.seeks, types: _old.types),
      ),
    );
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Eingrenzen',
    action: 'Anwenden',
    missing: _missing,
    onSave: _save,
    children: [
      PlaceField(
        host: widget.store.host,
        value: _place,
        onChanged: (place) => setState(() => _place = place),
      ),
      KmSlider(
        value: _km,
        onChanged: _place == null ? null : (km) => setState(() => _km = km),
      ),
      if (!_old.seeks) ...[
        FormText(
          key: const Key('filter-rent'),
          controller: _rent,
          label: 'Warmmiete bis',
          suffix: currencyOf(_place),
          number: true,
          maxLength: 10,
          onChanged: _refresh,
        ),
        FormPair(
          FormText(
            key: const Key('filter-rooms'),
            controller: _rooms,
            label: 'Zimmer ab',
            number: true,
            maxLength: 4,
            onChanged: _refresh,
          ),
          FormText(
            key: const Key('filter-size'),
            controller: _size,
            label: 'Fläche ab',
            suffix: 'm²',
            number: true,
            maxLength: 5,
            onChanged: _refresh,
          ),
        ),
        const SizedBox(height: 8),
        DayRow(
          label: 'Frei spätestens',
          empty: 'Egal',
          value: _by,
          now: widget.store.now,
          onChanged: (day) => setState(() => _by = day),
        ),
        const SizedBox(height: 8),
        Choices(
          values: Feature.values,
          selected: _features.contains,
          label: (feature) => feature.label,
          keyOf: (feature) => Key('filter-${feature.name}'),
          onTap: (feature) => setState(
            () => _features = _features.contains(feature)
                ? ({..._features}..remove(feature))
                : {..._features, feature},
          ),
        ),
        SwitchListTile(
          key: const Key('filter-wbs'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Ohne Wohnberechtigungsschein'),
          subtitle: const Text(
            'Lässt Wohnungen weg, für die man einen braucht',
          ),
          value: _noWbs,
          onChanged: (value) => setState(() => _noWbs = value),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        'Deine Auswahl bleibt auf diesem Gerät.',
        style: TextStyle(color: context.skin.textMuted, fontSize: 13),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const Key('filter-reset'),
          onPressed: _reset,
          child: const Text('Zurücksetzen'),
        ),
      ),
    ],
  );
}
