import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'boards.dart';
import 'edit_fact.dart';
import 'import_bins.dart';
import 'note.dart';
import 'replies.dart';
import 'store.dart';

const _goodToo = 'Empfehlen auch';

/// Bleibendes: Hausmeister, Müll, Regeln.
class FactsPage extends StatelessWidget {
  FactsPage({super.key, required PluginHost host})
    : store = NeighborStore.of(host);

  final NeighborStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: startBoards(store),
    builder: (context) {
      final facts = store.facts;
      final coming = [
        for (final date in store.dates)
          if (date.entry case final Entry<Fact> fact) (date.when, fact),
      ];
      // Was einen Termin hat, steht nur dort.
      final dated = {for (final (_, fact) in coming) fact.id};
      final rest = facts.where((f) => !dated.contains(f.id)).toList();
      return WithAction(
        actionKey: const Key('fact-new'),
        label: 'Eintragen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditFact(store: store)),
        child: PageList(
          children: [
            const Heading('Nächste Termine'),
            for (final (day, fact) in coming)
              FactPanel(store: store, fact: fact, day: day),
            if (coming.isNotEmpty)
              SwitchListTile(
                key: const Key('fact-remind'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Am Abend vorher erinnern'),
                value: store.reminds,
                onChanged: (value) =>
                    attempt(context, () => store.setReminds(value)),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('bins-import'),
                onPressed: () =>
                    openPage<bool>(context, ImportBins(store: store)),
                icon: const Icon(Icons.event_repeat_outlined, size: 18),
                label: const Text('Müllkalender übernehmen'),
              ),
            ),
            for (final type in FactType.values)
              if (rest.where((f) => f.value.type == type).toList()
                  case final some when some.isNotEmpty) ...[
                Heading(type.label),
                for (final fact in some) FactPanel(store: store, fact: fact),
              ],
            if (facts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.lightbulb_outline,
                  text: 'Hier stehen bald Hausmeister, Regeln und Empfehlungen',
                ),
              ),
            const SizedBox(height: 72),
          ],
        ),
      );
    },
  );
}

/// Ein Eintrag unter „Gut zu wissen“, mit [day] als nächstem Termin.
class FactPanel extends StatelessWidget {
  const FactPanel({
    super.key,
    required this.store,
    required this.fact,
    this.day,
  });

  static final _phone = RegExp(r'(\+|\b0)[1-9][\d /()-]{5,}\d');

  final NeighborStore store;
  final Entry<Fact> fact;
  final DateTime? day;

  Future<void> _dial(BuildContext context, String number) =>
      attempt(context, () async {
        if (await store.host.dial(number) || !context.mounted) return;
        showNote(context, '$number ist kopiert');
      });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = fact.value;
    final echoes = store.echoes(fact);
    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (day case final day?)
            SizedBox(
              width: 84,
              child: Text(
                showDayNear(day, store.now),
                style: TextStyle(
                  color: skin.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else ...[
            Icon(value.type.icon, color: skin.accent),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  value.title,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (value.text.isNotEmpty)
                  SelectableText(
                    value.text,
                    style: TextStyle(color: skin.text, height: 1.4),
                  ),
                for (final match in _phone.allMatches(value.text).take(2))
                  TextButton.icon(
                    onPressed: () => _dial(context, match[0]!),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text(match[0]!),
                  ),
                if (fact.card.images.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Pictures(host: store.host, images: fact.card.images),
                  ),
                const SizedBox(height: 4),
                Facts([
                  if (day != null && value.days.isEmpty)
                    Fact.rhythm(value.weeks),
                  if (value.days.isNotEmpty)
                    'noch ${value.days.where((d) => !d.isBefore(dayOf(store.now))).length} Termine',
                  'von ${fact.isOwn ? 'dir' : shortName(fact.sender)}',
                  if (echoes.isNotEmpty) '$_goodToo: ${namesOf(echoes)}',
                ]),
                if (value.type == FactType.tip && !fact.isOwn)
                  TextButton(
                    key: Key('fact-echo-${fact.id}'),
                    onPressed: () => attempt(
                      context,
                      () => store.echo(fact, '$_goodToo: ${value.title}'),
                    ),
                    child: Text(
                      echoes.any((e) => e.isOwn)
                          ? 'Zustimmung zurücknehmen'
                          : 'Kann ich auch empfehlen',
                    ),
                  ),
              ],
            ),
          ),
          CardMenu(
            host: store.host,
            onRemove: store.removeCard,
            card: fact.card,
            moderates: store.moderates(fact.boardId),
            own: [
              if (value.days.isEmpty)
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    EditFact(store: store, entry: fact),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
