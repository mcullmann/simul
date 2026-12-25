import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'people.dart';
import 'recipes.dart';
import 'store.dart';
import 'things.dart';

/// Was es gibt, je sieben Tage ab heute.
class MealsPage extends StatefulWidget {
  const MealsPage({super.key, required this.store});

  final FamilyStore store;

  @override
  State<MealsPage> createState() => _MealsPageState();
}

class _MealsPageState extends State<MealsPage> {
  int _week = 0;

  FamilyStore get _store => widget.store;

  Future<void> _shop(List<DateTime> days) async {
    final chosen = await openSheet<List<String>>(
      context,
      _ShopSheet(_store.toShop(days)),
    );
    if (chosen == null || !mounted) return;
    await attempt(
      context,
      () => _store.shopFor(days, chosen),
      done: 'Steht auf dem Einkaufszettel',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Essensplan'),
      actions: [
        TextButton(
          key: const Key('go-recipes'),
          onPressed: () => openPage<void>(context, RecipesPage(store: _store)),
          child: const Text('Rezepte'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final first = addDays(dayOf(_store.now), 7 * _week);
        final days = [for (var i = 0; i < 7; i++) addDays(first, i)];
        final missing = _store.toShop(days);
        return PageList(
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('meals-back'),
                  tooltip: 'Woche zurück',
                  onPressed: _week > -4 ? () => setState(() => _week--) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${showDay(first, now: _store.now)} bis '
                    '${showDay(days.last, now: _store.now)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.skin.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('meals-next'),
                  tooltip: 'Woche vor',
                  onPressed: _week < 8 ? () => setState(() => _week++) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (missing.isNotEmpty) ...[
              FilledButton.icon(
                key: const Key('meals-shop'),
                onPressed: () => _shop(days),
                icon: const Icon(Icons.shopping_cart_outlined),
                label: Text(
                  missing.length == 1
                      ? '1 Zutat auf den Einkaufszettel'
                      : '${missing.length} Zutaten auf den Einkaufszettel',
                ),
              ),
              const SizedBox(height: 14),
            ],
            for (final day in days) _day(context, day),
          ],
        );
      },
    ),
  );

  Widget _day(BuildContext context, DateTime day) {
    final skin = context.skin;
    final meal = _store.meal(day)?.value;
    final cook = _store.person(meal?.cook ?? '');
    final recipe = _store.recipe(meal?.recipe ?? '');
    final name = showDayNear(day, _store.now);
    return Panel(
      key: Key('meal-${day.weekday}'),
      onTap: () => openSheet<void>(context, _MealSheet(_store, day)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name[0].toUpperCase() + name.substring(1),
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 2),
                EmojiText(
                  meal?.title ?? 'Noch offen',
                  style: TextStyle(
                    color: meal == null ? skin.textMuted : skin.text,
                    fontSize: 16,
                    fontWeight: meal == null ? null : FontWeight.w600,
                  ),
                ),
                if (meal != null && meal.things.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Facts([meal.things.join(', ')]),
                ],
                if (meal != null && meal.shopped) ...[
                  const SizedBox(height: 4),
                  const Facts(['Zutaten stehen auf dem Einkaufszettel']),
                ],
                if (recipe != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    key: Key('meal-recipe-${day.weekday}'),
                    onPressed: () => openPage<void>(
                      context,
                      RecipePage(store: _store, recipeKey: recipe.key),
                    ),
                    child: const Text('Zum Rezept'),
                  ),
                ],
              ],
            ),
          ),
          if (cook != null) KinMark(cook),
        ],
      ),
    );
  }
}

/// Zeigt, was auf den Zettel käme. Was noch da ist, lässt sich abwählen.
class _ShopSheet extends StatefulWidget {
  const _ShopSheet(this.things);

  final List<String> things;

  @override
  State<_ShopSheet> createState() => _ShopSheetState();
}

class _ShopSheetState extends State<_ShopSheet> {
  late final _chosen = {...widget.things};

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading(
        'Auf den Einkaufszettel',
        hint: 'Nimm heraus, was noch da ist.',
      ),
      for (final thing in widget.things)
        CheckboxListTile(
          key: Key('shop-$thing'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(thing),
          value: _chosen.contains(thing),
          onChanged: (value) => setState(() {
            if (value ?? false) {
              _chosen.add(thing);
            } else {
              _chosen.remove(thing);
            }
          }),
        ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('shop-ok'),
        onPressed: () => Navigator.pop(context, [
          for (final thing in widget.things)
            if (_chosen.contains(thing)) thing,
        ]),
        child: Text(
          _chosen.isEmpty ? 'Alles ist da' : '${_chosen.length} eintragen',
        ),
      ),
    ],
  );
}

class _MealSheet extends StatefulWidget {
  const _MealSheet(this.store, this.day);

  final FamilyStore store;
  final DateTime day;

  @override
  State<_MealSheet> createState() => _MealSheetState();
}

class _MealSheetState extends State<_MealSheet> {
  late final Meal? _old = widget.store.meal(widget.day)?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _things = TextEditingController(text: _old?.things.join('\n'));
  late String _recipe = _old?.recipe ?? '';
  late String _cook = _old?.cook ?? '';
  int? _people;
  bool _keep = false;

  FamilyStore get _store => widget.store;

  @override
  void dispose() {
    _title.dispose();
    _things.dispose();
    super.dispose();
  }

  void _use(Shared<Recipe> recipe, [int? people]) => setState(() {
    _recipe = recipe.key;
    _people = people ?? recipe.value.portions;
    _title.text = recipe.value.title;
    _things.text = recipe.value.thingsFor(_people!).join('\n');
  });

  Future<void> _save() async {
    final (title, things) = (_title.text.trim(), Recipe.lines(_things.text));
    final done = await attempt(context, () async {
      if (_keep && _recipe.isEmpty && title.isNotEmpty) {
        _recipe = await _store.saveRecipe(Recipe(title: title, things: things));
      }
      await _store.setMeal(
        widget.day,
        Meal(
          title,
          things,
          recipe: _recipe,
          cook: _cook,
          // Neue Zutaten fehlen noch auf dem Zettel.
          shopped:
              (_old?.shopped ?? false) &&
              things.join('\n') == _old!.things.join('\n'),
        ),
      );
    });
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final recipe = _store.recipe(_recipe);
    final text = _title.text.trim().toLowerCase();
    final offers = [
      for (final one in _store.recipes)
        if (one.key != _recipe && one.value.title.toLowerCase().contains(text))
          one,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(showDay(widget.day, now: _store.now)),
        FormText(
          key: const Key('meal-title'),
          controller: _title,
          label: 'Was gibt es?',
          onChanged: (text) => setState(() {
            if (recipe != null && text.trim() != recipe.value.title) {
              _recipe = '';
            }
          }),
        ),
        if (recipe == null && offers.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final one in offers.take(6))
                ActionChip(
                  key: Key('meal-use-${one.key}'),
                  label: Text(one.value.title),
                  onPressed: () => _use(one),
                ),
            ],
          ),
        ],
        if (recipe != null && _people != null)
          PeopleStepper(
            people: _people!,
            onChanged: (people) => _use(recipe, people),
          ),
        FormText(
          key: const Key('meal-things'),
          controller: _things,
          label: 'Zutaten (freiwillig)',
          helper: 'Je Zeile eine, zum Beispiel 500 g Mehl',
          lines: 8,
          maxLength: 4000,
          onChanged: (_) => setState(() {}),
        ),
        if (recipe == null && _title.text.trim().isNotEmpty)
          SwitchListTile(
            key: const Key('meal-keep'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Als Rezept behalten'),
            value: _keep,
            onChanged: (value) => setState(() => _keep = value),
          ),
        if (_store.kin.length > 1) ...[
          const Heading('Wer kocht?'),
          KinChoices(
            store: _store,
            keyName: 'cook',
            selected: (id) => id == _cook,
            onTap: (id) => setState(() => _cook = _cook == id ? '' : id),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            if (_old != null)
              Expanded(
                child: OutlinedButton(
                  key: const Key('meal-drop'),
                  onPressed: () async {
                    if (await attempt(
                          context,
                          () => _store.setMeal(widget.day, null),
                        ) &&
                        context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  child: const Text('Entfernen'),
                ),
              ),
            Expanded(
              child: FilledButton(
                key: const Key('meal-save'),
                onPressed: _title.text.trim().isEmpty ? null : _save,
                child: const Text('Speichern'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
