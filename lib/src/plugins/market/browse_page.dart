import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
import 'ad_page.dart';
import 'boards_page.dart';
import 'categories.dart';
import 'edit_page.dart';
import 'filter_page.dart';
import 'listing.dart';
import 'parts.dart';
import 'search.dart';
import 'store.dart';

/// Startseite des Marktplatzes: alle Anzeigen aller eigenen Märkte.
class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, required this.host});

  final PluginHost host;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  late final _store = MarketStore.of(widget.host);
  late final _words = TextEditingController(text: _store.query.words);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      if (!_store.ready) {
        return const Center(child: CircularProgressIndicator());
      }
      if (_store.boards.isEmpty) {
        return marketBoards(_store, isStart: true);
      }
      return WithAction(
        actionKey: const Key('market-new'),
        label: 'Anzeige aufgeben',
        icon: Icons.add,
        onPressed: () => openPage(context, EditPage(host: widget.host)),
        child: LayoutBuilder(builder: _list),
      );
    },
  );

  Widget _list(BuildContext context, BoxConstraints box) {
    final results = _store.results;
    final side = sideMargin(box.maxWidth, 1100);
    return CustomScrollView(
      key: const PageStorageKey('market-browse'),
      slivers: [
        // Rollt weg und kommt beim Zurückrollen sofort wieder.
        SliverFloatingHeader(
          child: ColoredBox(
            color: context.skin.background,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                  child: _searchBar(context),
                ),
                _types(side),
                _status(context, side),
              ],
            ),
          ),
        ),
        if (_store.query.isEmpty) SliverToBoxAdapter(child: _categories(side)),
        if (results.isEmpty)
          SliverToBoxAdapter(child: _nothing(context))
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 6, side, 0),
            sliver: AdGrid(
              count: results.length,
              itemBuilder: (context, i) {
                final ad = results[i];
                final saved = _store.isSaved(ad);
                return AdTile(
                  key: ValueKey(ad.id),
                  host: widget.host,
                  ad: ad,
                  home: _store.home,
                  saved: saved,
                  onSave: ad.card.isOwn
                      ? null
                      : () => _store.setSaved(ad, !saved),
                  onOpen: () => openPage(
                    context,
                    AdPage(host: widget.host, adId: ad.id, initial: ad),
                  ),
                );
              },
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
            child: Center(
              child: _store.isLoading
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _store.hasOlder
                  ? TextButton(
                      onPressed: _store.loadOlder,
                      child: const Text('Ältere laden'),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchBar(BuildContext context) {
    final count = _store.query.filterCount;
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('market-search'),
            controller: _words,
            textInputAction: TextInputAction.search,
            onChanged: (text) =>
                _store.setQuery(_store.query.copyWith(words: text)),
            decoration: InputDecoration(
              hintText: 'Was suchst du?',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _store.query.words.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Suche leeren',
                      onPressed: () {
                        _words.clear();
                        _store.setQuery(_store.query.copyWith(words: ''));
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Badge(
          isLabelVisible: count > 0,
          label: Text('$count'),
          backgroundColor: context.skin.accent,
          textColor: context.skin.onAccent,
          child: IconButton.filledTonal(
            key: const Key('market-filter'),
            tooltip: 'Filter',
            style: IconButton.styleFrom(
              backgroundColor: context.skin.surfaceRaised,
              foregroundColor: context.skin.text,
              minimumSize: const Size.square(48),
            ),
            onPressed: _openFilter,
            icon: const Icon(Icons.tune),
          ),
        ),
      ],
    );
  }

  Widget _types(double side) {
    final chosen = _store.query.types;
    Widget chip(String label, bool selected, Set<ListingType> types) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => _store.setQuery(_store.query.copyWith(types: types)),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(side, 6, side, 0),
      child: Row(
        children: [
          chip('Alles', chosen.isEmpty, const {}),
          for (final (type, label) in const [
            (ListingType.sell, 'Kaufen'),
            (ListingType.give, 'Geschenkt'),
            (ListingType.lend, 'Leihen'),
            (ListingType.swap, 'Tauschen'),
            (ListingType.help, 'Hilfe'),
            (ListingType.want, 'Gesuche'),
          ])
            chip(label, chosen.contains(type) && chosen.length == 1, {type}),
        ],
      ),
    );
  }

  /// Ein Tipp führt in die Kategorie. Nur die, in denen es etwas gibt.
  Widget _categories(double side) {
    final used = {for (final ad in _store.visible) ad.listing.category};
    if (used.length < 2) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(side, 0, side, 2),
      child: Row(
        children: [
          for (final category in categories)
            if (used.contains(category.id))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  key: Key('market-category-${category.id}'),
                  avatar: Icon(category.icon, size: 18),
                  label: Text(category.label),
                  onPressed: () => _store.setQuery(
                    _store.query.copyWith(category: () => category.id),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _status(BuildContext context, double side) {
    final query = _store.query;
    final home = _store.home;
    final place = home == null
        ? 'Ort wählen'
        : query.radiusKm == null
        ? home.name
        : '${home.name}, ${query.radiusKm} km';
    final style = TextButton.styleFrom(
      foregroundColor: context.skin.text,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 40),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side - 8),
      child: Row(
        children: [
          if (query.category case final id?)
            TextButton.icon(
              key: const Key('market-category-clear'),
              style: style,
              onPressed: () =>
                  _store.setQuery(query.copyWith(category: () => null)),
              icon: const Icon(Icons.close, size: 18),
              label: Text(categoryOf(id).label),
            ),
          TextButton.icon(
            key: const Key('market-place-button'),
            style: style,
            onPressed: () => showPlaceDialog(context, _store),
            icon: const Icon(Icons.place_outlined, size: 18),
            label: Text(place),
          ),
          MenuAnchor(
            menuChildren: [
              for (final sort in Sort.values)
                if (sort != Sort.nearest || home != null)
                  MenuItemButton(
                    onPressed: () =>
                        _store.setQuery(query.copyWith(sort: sort)),
                    trailingIcon: sort == query.sort
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    child: Text(sort.label),
                  ),
            ],
            builder: (context, menu, _) => TextButton.icon(
              key: const Key('market-sort'),
              style: style,
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(Icons.swap_vert, size: 18),
              label: Text(query.sort.label),
            ),
          ),
          TextButton.icon(
            key: const Key('market-boards'),
            style: style,
            onPressed: () => openPage(context, marketBoards(_store)),
            icon: Badge(
              isLabelVisible: _store.invitations.isNotEmpty,
              label: Text('${_store.invitations.length}'),
              child: const Icon(Icons.storefront_outlined, size: 18),
            ),
            label: Text(
              _store.boards.length == 1
                  ? _store.boards.first.name
                  : '${_store.boards.length} Märkte',
            ),
          ),
          if (!query.isEmpty)
            TextButton.icon(
              key: const Key('market-alert'),
              onPressed: () async {
                await _store.addAlert(query);
                if (context.mounted) {
                  showNote(
                    context,
                    'Suchauftrag gespeichert, er steht unter Gemerkt',
                  );
                }
              },
              icon: const Icon(Icons.notification_add_outlined, size: 18),
              label: const Text('Suche merken'),
            ),
        ],
      ),
    );
  }

  Widget _nothing(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 48),
    child: _store.query.isEmpty
        ? EmptyHint(
            icon: Icons.sell_outlined,
            text: _store.isLoading
                ? 'Anzeigen werden geladen'
                : 'Noch keine Anzeigen',
            action: _store.isLoading ? null : 'Die erste Anzeige aufgeben',
            onAction: () => openPage(context, EditPage(host: widget.host)),
          )
        : EmptyHint(
            icon: Icons.search_off,
            text: 'Nichts gefunden',
            action: 'Gesuch aufgeben',
            onAction: () => openPage(
              context,
              EditPage(
                host: widget.host,
                type: ListingType.want,
                title: _words.text.trim(),
              ),
            ),
          ),
  );

  Future<void> _openFilter() async {
    final query = await openPage<Query>(context, FilterPage(store: _store));
    if (query != null) await _store.setQuery(query);
  }
}

/// Fragt nach dem eigenen Ort und dem Umkreis.
Future<void> showPlaceDialog(BuildContext context, MarketStore store) =>
    showDialog<void>(
      context: context,
      builder: (context) => _PlaceDialog(store: store),
    );

class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog({required this.store});

  final MarketStore store;

  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  late PluginPlace? _place = widget.store.home;
  late int? _radius = widget.store.query.radiusKm;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Wo suchst du?'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            PlaceField(
              host: widget.store.host,
              value: _place,
              onChanged: (place) => setState(() => _place = place),
            ),
            const SizedBox(height: 16),
            RadiusPicker(
              value: _radius,
              onChanged: (radius) => setState(() => _radius = radius),
            ),
            const SizedBox(height: 12),
            Text(
              'Dein Ort bleibt auf diesem Gerät. Was verschickt wird, erscheint '
              'auch von weiter weg.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('market-place-ok'),
        onPressed: () {
          final store = widget.store;
          store.setHome(_place);
          store.setQuery(
            store.query.copyWith(
              radiusKm: () => _place == null ? null : _radius,
            ),
          );
          Navigator.pop(context);
        },
        child: const Text('Übernehmen'),
      ),
    ],
  );
}
