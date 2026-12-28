import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';
import 'things.dart';

/// Für wie viele Personen, mit weniger und mehr.
class PeopleStepper extends StatelessWidget {
  const PeopleStepper({
    super.key,
    required this.people,
    required this.onChanged,
    this.label = 'Personen',
  });

  final int people;
  final ValueChanged<int> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          people == 1 && label == 'Personen' ? '1 Person' : '$people $label',
          key: const Key('people'),
          style: TextStyle(color: context.skin.text, fontSize: 16),
        ),
      ),
      IconButton(
        key: const Key('people-less'),
        tooltip: 'Weniger',
        onPressed: people > 1 ? () => onChanged(people - 1) : null,
        icon: const Icon(Icons.remove),
      ),
      IconButton(
        key: const Key('people-more'),
        tooltip: 'Mehr',
        onPressed: people < 50 ? () => onChanged(people + 1) : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

/// Alle Rezepte der Familie nach dem Alphabet.
class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key, required this.store});

  final FamilyStore store;

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rezepte')),
    body: ListenableBuilder(
      listenable: Listenable.merge([widget.store, _query]),
      builder: (context, _) {
        final all = widget.store.recipes;
        final wanted = _query.text.trim().toLowerCase();
        final found = [
          for (final recipe in all)
            if ([
              recipe.value.title,
              ...recipe.value.things,
            ].any((text) => text.toLowerCase().contains(wanted)))
              recipe,
        ];
        return WithAction(
          actionKey: const Key('recipe-new'),
          label: 'Rezept eintragen',
          icon: Icons.add,
          onPressed: () =>
              openPage<bool>(context, EditRecipe(store: widget.store)),
          child: PageList(
            children: [
              if (all.length > 5) ...[
                TextField(
                  key: const Key('recipe-search'),
                  controller: _query,
                  decoration: const InputDecoration(
                    labelText: 'Name oder Zutat',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              for (final recipe in found)
                Panel(
                  key: Key('recipe-${recipe.key}'),
                  onTap: () => openPage<void>(
                    context,
                    RecipePage(store: widget.store, recipeKey: recipe.key),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmojiText(
                        recipe.value.title,
                        style: TextStyle(
                          color: context.skin.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Facts([
                        if (recipe.value.minutes case final minutes?)
                          '$minutes Min.',
                        recipe.value.things.join(', '),
                      ]),
                    ],
                  ),
                ),
              if (found.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: EmptyHint(
                    icon: Icons.menu_book_outlined,
                    text: all.isEmpty
                        ? 'Hier stehen Rezepte, die ihr wieder kochen wollt'
                        : 'Kein Rezept passt dazu',
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class RecipePage extends StatefulWidget {
  const RecipePage({super.key, required this.store, required this.recipeKey});

  final FamilyStore store;
  final String recipeKey;

  @override
  State<RecipePage> createState() => _RecipePageState();
}

class _RecipePageState extends State<RecipePage> {
  int? _people;

  FamilyStore get _store => widget.store;

  Future<void> _drop(Shared<Recipe> recipe) async {
    final sure = await confirm(
      context,
      title: '${recipe.value.title} entfernen?',
      text: 'Das Rezept verschwindet für alle. Der Essensplan bleibt.',
      action: 'Entfernen',
    );
    if (!sure || !mounted) return;
    if (await attempt(context, () => _store.drop(recipe)) && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _plan(Shared<Recipe> recipe, int people) async {
    final day = await pickDay(context, now: _store.now, first: _store.now);
    if (day == null || !mounted) return;
    if (_store.meal(day)?.value case final old?) {
      final sure = await confirm(
        context,
        title: 'An dem Tag steht schon etwas',
        text: '${old.title} wird durch ${recipe.value.title} ersetzt.',
        action: 'Ersetzen',
      );
      if (!sure || !mounted) return;
    }
    await attempt(
      context,
      () => _store.setMeal(
        day,
        Meal(
          recipe.value.title,
          recipe.value.thingsFor(people),
          recipe: recipe.key,
        ),
      ),
      done: 'Steht im Essensplan für ${showDayNear(day, _store.now)}',
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final found = _store.recipe(widget.recipeKey);
      if (found == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.menu_book_outlined,
            text: 'Dieses Rezept gibt es nicht mehr',
          ),
        );
      }
      final skin = context.skin;
      final recipe = found.value;
      final people = _people ?? recipe.portions;
      final body = TextStyle(color: skin.text, fontSize: 16, height: 1.5);
      return Scaffold(
        appBar: AppBar(
          title: Text(recipe.title),
          actions: [
            PopupMenuButton<VoidCallback>(
              key: const Key('recipe-menu'),
              tooltip: 'Mehr',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const Key('recipe-edit'),
                  value: () => openPage<bool>(
                    context,
                    EditRecipe(store: _store, recipe: found),
                  ),
                  child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
                ),
                PopupMenuItem(
                  key: const Key('recipe-drop'),
                  value: () => _drop(found),
                  child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: BottomActions(
          primary: FilledButton(
            key: const Key('recipe-plan'),
            onPressed: () => _plan(found, people),
            child: const Text('In den Essensplan'),
          ),
          secondary: recipe.things.isEmpty
              ? null
              : OutlinedButton(
                  key: const Key('recipe-shop'),
                  onPressed: () => attempt(context, () async {
                    for (final thing in recipe.thingsFor(people)) {
                      await _store.add(shopList, thing);
                    }
                  }, done: 'Steht auf dem Einkaufszettel'),
                  child: const Text('Einkaufen'),
                ),
        ),
        body: PageList(
          children: [
            Facts([
              if (recipe.minutes case final minutes?) '$minutes Minuten',
              'Von ${shortName(found.by)}',
            ]),
            PeopleStepper(
              people: people,
              onChanged: (people) => setState(() => _people = people),
            ),
            if (recipe.things.isNotEmpty)
              Panel(
                child: SelectableText(
                  recipe.thingsFor(people).join('\n'),
                  key: const Key('recipe-things'),
                  style: body,
                ),
              ),
            if (recipe.steps.isNotEmpty) ...[
              const Heading('Zubereitung'),
              SelectableText(recipe.steps, style: body),
            ],
            if (recipe.link.isNotEmpty) ...[
              const Heading('Quelle'),
              Panel(
                key: const Key('recipe-link'),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: recipe.link));
                  if (context.mounted) showNote(context, 'Kopiert');
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        recipe.link,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.text),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      Icons.copy_outlined,
                      color: skin.accent,
                      semanticLabel: 'Kopieren',
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class EditRecipe extends StatefulWidget {
  const EditRecipe({super.key, required this.store, this.recipe});

  final FamilyStore store;
  final Shared<Recipe>? recipe;

  @override
  State<EditRecipe> createState() => _EditRecipeState();
}

class _EditRecipeState extends State<EditRecipe> {
  late final Recipe? _old = widget.recipe?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _things = TextEditingController(text: _old?.things.join('\n'));
  late final _steps = TextEditingController(text: _old?.steps);
  late final _minutes = TextEditingController(text: '${_old?.minutes ?? ''}');
  late final _link = TextEditingController(text: _old?.link);
  late int _portions = _old?.portions ?? 4;

  @override
  void dispose() {
    for (final field in [_title, _things, _steps, _minutes, _link]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<bool> _save(BuildContext context) => attempt(
    context,
    () => widget.store.saveRecipe(
      Recipe(
        title: _title.text.trim(),
        things: Recipe.lines(_things.text),
        steps: _steps.text.trim(),
        portions: _portions,
        minutes: int.tryParse(_minutes.text.trim()),
        link: _link.text.trim(),
      ),
      key: widget.recipe?.key,
    ),
  );

  @override
  Widget build(BuildContext context) => FormPage(
    title: _old == null ? 'Rezept eintragen' : 'Rezept bearbeiten',
    action: 'Speichern',
    missing: _title.text.trim().isEmpty ? 'Gib einen Namen an.' : null,
    onSave: _save,
    children: [
      FormText(
        key: const Key('recipe-title'),
        controller: _title,
        label: 'Name',
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      PeopleStepper(
        people: _portions,
        onChanged: (portions) => setState(() => _portions = portions),
      ),
      FormText(
        key: const Key('recipe-lines'),
        controller: _things,
        label: 'Zutaten',
        helper: 'Je Zeile eine, zum Beispiel 500 g Mehl',
        lines: 14,
        maxLength: 4000,
      ),
      FormText(
        key: const Key('recipe-steps'),
        controller: _steps,
        label: 'Zubereitung (freiwillig)',
        lines: 14,
        maxLength: 8000,
      ),
      FormText(
        controller: _minutes,
        label: 'Dauer (freiwillig)',
        suffix: 'Minuten',
        number: true,
        maxLength: 4,
      ),
      FormText(
        controller: _link,
        label: 'Quelle (freiwillig)',
        hint: 'Buch und Seite oder Adresse',
        maxLength: 500,
      ),
    ],
  );
}
