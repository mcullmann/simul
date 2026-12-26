import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'home.dart';
import 'parts.dart';
import 'store.dart';
import 'swap.dart';

Widget _start(LivingStore store) =>
    BoardsView(store: store, words: livingBoards, isStart: true);

void openHome(BuildContext context, LivingStore store, Entry<Home> entry) =>
    openPage<void>(context, HomePage(store: store, id: entry.id));

class FindPage extends StatelessWidget {
  FindPage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final filter = store.filter;
      final shown = store.shown;
      return WithAction(
        actionKey: const Key('home-new'),
        label: 'Eintrag erstellen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditHome(store: store)),
        child: PageList(
          children: [
            BoardBar(store: store, words: livingBoards),
            const SizedBox(height: 8),
            Choices(
              values: HomeType.values,
              selected: filter.types.contains,
              label: (type) => type.label,
              keyOf: (type) => Key('find-${type.name}'),
              onTap: (type) => attempt(
                context,
                () => store.setFilter(
                  filter.copyWith(
                    types: filter.types.contains(type)
                        ? ({...filter.types}..remove(type))
                        : {...filter.types, type},
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('home-filter'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _FilterDialog(store: store),
                ),
                icon: const Icon(Icons.tune),
                label: Text(
                  filter.count == 0
                      ? 'Ort und Miete eingrenzen'
                      : [
                          if (filter.place != null)
                            '${filter.place!.name}, ${filter.km} km',
                          if (filter.rent != null)
                            'bis ${showMoney(filter.rent!)}',
                        ].join(' · '),
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final entry in shown)
              HomeTile(
                store: store,
                entry: entry,
                onOpen: () => openHome(context, store, entry),
              ),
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
          ],
        ),
      );
    },
  );
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog({required this.store});

  final LivingStore store;

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late HomeFilter _filter = widget.store.filter;
  late final _rent = TextEditingController(
    text: _filter.rent == null ? '' : '${_filter.rent! ~/ 100}',
  );

  @override
  void dispose() {
    _rent.dispose();
    super.dispose();
  }

  void _done(HomeFilter filter) {
    attempt(context, () => widget.store.setFilter(filter));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Eingrenzen'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            PlaceField(
              host: widget.store.host,
              value: _filter.place,
              onChanged: (place) => setState(
                () => _filter = _filter.copyWith(place: () => place),
              ),
            ),
            const SizedBox(height: 12),
            Text('Im Umkreis von ${_filter.km} km'),
            Slider(
              min: 5,
              max: 100,
              divisions: 19,
              value: _filter.km.toDouble().clamp(5, 100),
              onChanged: (km) =>
                  setState(() => _filter = _filter.copyWith(km: km.round())),
            ),
            FormText(
              controller: _rent,
              label: 'Höchste Warmmiete',
              suffix: '€',
              number: true,
              maxLength: 8,
            ),
            const SizedBox(height: 8),
            Text(
              'Deine Auswahl bleibt auf diesem Gerät.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => _done(HomeFilter(types: _filter.types)),
        child: const Text('Zurücksetzen'),
      ),
      FilledButton(
        onPressed: () =>
            _done(_filter.copyWith(rent: () => readMoney(_rent.text))),
        child: const Text('Anwenden'),
      ),
    ],
  );
}

/// Tauschmöglichkeiten zu zweit und zu dritt.
class SwapPage extends StatelessWidget {
  SwapPage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final skin = context.skin;
      final (swaps, rings) = (store.mySwaps, store.rings);
      return PageList(
        children: [
          if (swaps.isEmpty) ...[
            const Heading('Tauschen statt suchen'),
            Text(
              'Trag deine Wohnung ein und was du suchst. Simul vergleicht auf '
              'deinem Gerät, wer zu dir passt, auch über drei Ecken: Du ziehst '
              'zu A, A zu B und B zu dir.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('swap-new'),
              onPressed: () => openPage<bool>(
                context,
                EditHome(store: store, type: HomeType.swap),
              ),
              child: const Text('Wohnung zum Tausch eintragen'),
            ),
          ] else ...[
            Heading(
              rings.isEmpty
                  ? 'Noch kein passender Tausch'
                  : rings.length == 1
                  ? '1 Tauschmöglichkeit'
                  : '${rings.length} Tauschmöglichkeiten',
              hint: rings.isEmpty
                  ? 'Simul meldet sich, sobald einer entsteht. Je weiter dein '
                        'Umkreis, desto eher klappt es.'
                  : null,
            ),
            for (final ring in rings)
              RingPanel(
                store: store,
                ring: ring,
                onOpen: (entry) => openHome(context, store, entry),
              ),
          ],
          const SizedBox(height: 8),
          const Notice(
            icon: Icons.gavel_outlined,
            title: 'Ohne Vermieter geht es nicht',
            text:
                'Alle beteiligten Vermieter müssen schriftlich zustimmen. '
                'Kündigt erst, wenn die neuen Verträge feststehen. Die neue '
                'Miete kann höher sein als die alte.',
          ),
        ],
      );
    },
  );
}

/// Ein Tausch als Liste der Umzüge.
class RingPanel extends StatelessWidget {
  const RingPanel({
    super.key,
    required this.store,
    required this.ring,
    required this.onOpen,
  });

  final LivingStore store;
  final SwapRing ring;
  final ValueChanged<Entry<Home>> onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final homes = ring.homes;
    return Panel(
      key: Key('ring-${homes.skip(1).map((h) => h.sender.name).join('-')}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Facts([ring.isDirect ? 'Direkter Tausch' : 'Tausch zu dritt']),
          for (final (i, from) in homes.indexed)
            if (homes[(i + 1) % homes.length] case final to)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: store.host.avatar(from.sender, size: 36),
                title: Text(
                  '${from.isOwn ? 'Du ziehst' : '${shortName(from.sender)} zieht'} '
                  '${to.isOwn ? 'zu dir' : 'zu ${shortName(to.sender)}'}',
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  [?to.value.place?.name, ...to.value.facts].join(' · '),
                ),
                trailing: to.isOwn ? null : const Icon(Icons.chevron_right),
                onTap: to.isOwn ? null : () => onOpen(to),
              ),
        ],
      ),
    );
  }
}

class MinePage extends StatelessWidget {
  MinePage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final mine = store.mine;
      return WithAction(
        label: 'Eintrag erstellen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditHome(store: store)),
        child: PageList(
          children: [
            for (final entry in mine)
              HomeTile(
                store: store,
                entry: entry,
                onOpen: () => openHome(context, store, entry),
              ),
            if (mine.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.edit_note,
                  text: 'Du hast noch nichts eingetragen',
                ),
              ),
          ],
        ),
      );
    },
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.store, required this.id});

  final LivingStore store;
  final String id;

  Future<void> _contact(BuildContext context, Entry<Home> entry) async {
    final text = await askText(
      context,
      title: entry.value.type.hasHome
          ? 'Stell dich kurz vor'
          : 'Zimmer anbieten',
      action: 'Senden',
      label: 'Deine Nachricht',
      hint: 'Wer du bist, ab wann du kannst und was dir wichtig ist',
      note:
          'Nur ${shortName(entry.sender)} liest das. Schick Ausweis, '
          'Gehaltsnachweis oder Schufa noch nicht mit.',
      maxLength: 2000,
      lines: 8,
      required: false,
    );
    if (text == null || !context.mounted) return;
    String? chat;
    final done = await attempt(context, () async {
      chat = await store.contact(entry, text);
    });
    if (!done || !context.mounted) return;
    Navigator.pop(context);
    store.host.openChat(chat!);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final entry = store.home(id);
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.apartment_outlined,
            text: 'Diesen Eintrag gibt es nicht mehr',
          ),
        );
      }
      final home = entry.value;
      final open = home.isOpen(store.now);
      final rows = <(String, String)>[
        if (home.cold != null) ('Kaltmiete', showMoney(home.cold!)),
        if (home.extra != null) ('Nebenkosten', showMoney(home.extra!)),
        if (home.cold != null && home.extra != null)
          ('Warmmiete', showMoney(home.warm!)),
        if (home.deposit != null) ('Kaution', showMoney(home.deposit!)),
        if (home.size != null)
          (
            home.type == HomeType.room ? 'Zimmergröße' : 'Fläche',
            '${home.size} m²',
          ),
        if (home.rooms != null) ('Wohnung', showRooms(home.rooms!)),
        if (home.people != null)
          (
            'Mitbewohner',
            home.people == 1 ? '1 Person' : '${home.people} Personen',
          ),
        if (home.from != null) ('Ab', showDay(home.from!)),
        if (home.to != null) ('Bis', showDay(home.to!)),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(home.type.label),
          actions: [
            CardMenu(
              host: store.host,
              onRemove: store.removeCard,
              card: entry.card,
              moderates: store.moderates(entry.boardId),
              onGone: () => Navigator.maybePop(context),
              own: [
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    EditHome(store: store, entry: entry),
                  ),
                ),
                (
                  Icons.bookmark_outline,
                  home.reserved ? 'Wieder frei' : 'Als reserviert zeigen',
                  () => attempt(
                    context,
                    () => store.update(
                      entry,
                      home.copyWith(reserved: !home.reserved),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: PageList(
          children: [
            if (entry.card.images.isNotEmpty)
              SizedBox(
                height: 240,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: entry.card.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(skin.cardRadius),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: store.host.picture(entry.card.images[i]),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            SelectableText(
              home.title,
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Facts([
              if (home.place != null) showPlace(home.place!),
              showDistance(store.filter.place, home.place),
              if (home.reserved) 'reserviert',
              open ? 'steht bis ${showDay(home.until)}' : 'abgelaufen',
            ]),
            const SizedBox(height: 14),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            if (home.cold != null && (home.deposit ?? 0) > home.cold! * 3)
              const Notice(
                icon: Icons.gavel_outlined,
                text:
                    'Die Kaution ist höher als drei Kaltmieten. Mehr darf ein '
                    'Vermieter in Deutschland nicht verlangen.',
              ),
            if (home.features.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final f in home.features) Tag(f.label)],
              ),
            ],
            if (home.text.isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(
                home.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            ],
            if (home.type.hasWish && home.wish.facts.isNotEmpty) ...[
              const Heading('Gesucht'),
              Text(
                home.wish.facts.join(' · '),
                style: TextStyle(color: skin.text),
              ),
            ],
            if (home.type == HomeType.swap)
              Notice(
                icon: home.landlordKnows
                    ? Icons.check_circle_outline
                    : Icons.gavel_outlined,
                text: home.landlordKnows
                    ? 'Der Vermieter weiß nach eigener Angabe vom Tauschwunsch.'
                    : 'Der Vermieter weiß noch nichts vom Tauschwunsch.',
              ),
            if (home.habits.isNotEmpty) ...[
              const Heading('So wohnt man hier'),
              HabitTable(
                theirs: home.habits,
                mine: entry.isOwn ? const {} : store.myHabits,
              ),
            ],
            const SizedBox(height: 20),
            if (entry.isOwn)
              FilledButton(
                key: const Key('home-extend'),
                onPressed: () => attempt(
                  context,
                  () => store.extend(entry),
                  done: 'Steht wieder ${Home.days} Tage',
                ),
                child: Text(open ? 'Verlängern' : 'Neu einstellen'),
              )
            else if (open) ...[
              if (home.type.hasHome)
                const Notice(
                  icon: Icons.shield_outlined,
                  text:
                      'Zahle nichts, bevor du die Wohnung gesehen und den '
                      'Vertrag unterschrieben hast.',
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const Key('home-contact'),
                onPressed: () => _contact(context, entry),
                icon: const Icon(Icons.mail_outline),
                label: Text('${shortName(entry.sender)} schreiben'),
              ),
            ],
          ],
        ),
      );
    },
  );
}
