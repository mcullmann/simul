import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'infos.dart';
import 'lists.dart';
import 'photos.dart';
import 'recipes.dart';
import 'store.dart';

/// Ob jedes Wort von [query] in einem der [texts] steht.
bool matches(String query, Iterable<String> texts) {
  final text = texts.join('\n').toLowerCase();
  final words = query.toLowerCase().split(RegExp(r'\s+'));
  return words.every(text.contains);
}

/// Sucht in allem, was der Kreis hat. Nur auf dem Gerät.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.store});

  final FamilyStore store;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();

  FamilyStore get _store => widget.store;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Suchen')),
    body: ListenableBuilder(
      listenable: Listenable.merge([_store, _query]),
      builder: (context, _) {
        final query = _query.text.trim();
        final found = query.length < 2 ? const <Widget>[] : _find(query);
        return PageList(
          children: [
            TextField(
              key: const Key('search-text'),
              controller: _query,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Termine, Listen, Rezepte, Nachschlagen, Fotos',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            ...found,
            if (found.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.search,
                  text: query.length < 2
                      ? 'Gib mindestens zwei Buchstaben ein'
                      : 'Nichts gefunden',
                ),
              ),
          ],
        );
      },
    ),
  );

  List<Widget> _find(String query) {
    final today = dayOf(_store.now);
    final events = <Widget>[];
    for (final item in _store.occasions) {
      final o = item.value;
      if (!matches(query, [
        o.title,
        o.place,
        o.note,
        familyCalendar.groupText(_store, o),
      ])) {
        continue;
      }
      // Das nächste Mal, sonst das erste.
      final day = o.days(today, addDays(today, 400)).firstOrNull ?? o.day;
      events.add(
        OccasionTile(
          store: _store,
          words: familyCalendar,
          next: Happening(item, day),
          dated: true,
        ),
      );
    }
    final items = [
      for (final list in _store.lists.keys)
        for (final item in _store.open(list))
          if (matches(query, [
            item.value.title,
            item.value.note,
            _store.person(item.value.who)?.name ?? '',
          ]))
            ItemTile(store: _store, item: item),
    ];
    final recipes = [
      for (final recipe in _store.recipes)
        if (matches(query, [
          recipe.value.title,
          ...recipe.value.things,
          recipe.value.steps,
        ]))
          _line(
            'found-recipe-${recipe.key}',
            Icons.menu_book_outlined,
            recipe.value.title,
            recipe.value.things.join(', '),
            RecipePage(store: _store, recipeKey: recipe.key),
          ),
    ];
    final infos = [
      for (final info in _store.infos)
        if (matches(query, [
          info.value.title,
          info.value.text,
          info.value.type.label,
        ]))
          _line(
            'found-info-${info.key}',
            Icons.info_outline,
            info.value.title,
            info.value.text,
            EditInfo(store: _store, info: info),
          ),
    ];
    final albums = [
      for (final album in _store.albums)
        if (matches(query, [album.value.title, shortName(album.by)]))
          _line(
            'found-album-${album.key}',
            Icons.photo_library_outlined,
            album.value.title.isEmpty ? 'Fotos' : album.value.title,
            '${album.value.images.length} Bilder, '
                '${showDay(album.stamp, now: _store.now)}',
            PhotoView(
              host: _store.host,
              title: album.value.title,
              images: album.value.images,
              start: 0,
            ),
          ),
    ];
    return [
      for (final (title, tiles) in [
        ('Termine', events),
        ('Listen', items),
        ('Rezepte', recipes),
        ('Nachschlagen', infos),
        ('Fotos', albums),
      ])
        if (tiles.isNotEmpty) ...[Heading(title), ...tiles.take(20)],
    ];
  }

  Widget _line(
    String key,
    IconData icon,
    String title,
    String hint,
    Widget page,
  ) => ListTile(
    key: Key(key),
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    subtitle: hint.isEmpty
        ? null
        : Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openPage<void>(context, page),
  );
}
