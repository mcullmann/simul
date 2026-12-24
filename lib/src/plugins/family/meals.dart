import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';
import 'things.dart';

/// Was es in den nächsten sieben Tagen gibt.
class MealsPage extends StatelessWidget {
  const MealsPage({super.key, required this.store});

  final FamilyStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Essensplan')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageList(
        children: [
          for (var i = 0; i < 7; i++)
            _day(context, addDays(dayOf(store.now), i)),
        ],
      ),
    ),
  );

  Widget _day(BuildContext context, DateTime day) {
    final skin = context.skin;
    final meal = store.meal(day)?.value;
    final open = {
      for (final item in store.open(shopList)) item.value.title.toLowerCase(),
    };
    final missing = [
      for (final thing in meal?.things ?? const <String>[])
        if (!open.contains(Item.split(thing).$2.toLowerCase())) thing,
    ];
    final name = showDayNear(day, store.now);
    return Panel(
      key: Key('meal-${day.weekday}'),
      onTap: () => openSheet<void>(context, _MealSheet(store, day)),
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
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              key: Key('meal-shop-${day.weekday}'),
              onPressed: () => attempt(context, () async {
                for (final thing in missing) {
                  await store.add(shopList, thing);
                }
              }, done: 'Steht auf dem Einkaufszettel'),
              child: const Text('Auf den Einkaufszettel'),
            ),
          ],
        ],
      ),
    );
  }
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

  @override
  void dispose() {
    _title.dispose();
    _things.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(showDay(widget.day)),
      FormText(
        key: const Key('meal-title'),
        controller: _title,
        label: 'Was gibt es?',
      ),
      FormText(
        key: const Key('meal-things'),
        controller: _things,
        label: 'Zutaten (freiwillig)',
        helper: 'Je Zeile eine, zum Beispiel 500 g Mehl',
        lines: 8,
        maxLength: 1000,
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('meal-save'),
        onPressed: () async {
          final done = await attempt(
            context,
            () => widget.store.setMeal(widget.day, _title.text.trim(), [
              for (final line in _things.text.split('\n'))
                if (line.trim().isNotEmpty) line.trim(),
            ]),
          );
          if (done && context.mounted) Navigator.pop(context);
        },
        child: const Text('Speichern'),
      ),
    ],
  );
}
