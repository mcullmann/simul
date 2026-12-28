import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'infos.dart';
import 'lists.dart';
import 'meals.dart';
import 'people.dart';
import 'recipes.dart';
import 'search.dart';
import 'store.dart';
import 'things.dart';

final CalendarWords familyCalendar = CalendarWords(
  types: const {
    'plan': ('Termin', Icons.event_outlined),
    'birthday': ('Geburtstag', Icons.cake_outlined),
    'school': ('Schule und Kita', Icons.school_outlined),
    'health': ('Arzt', Icons.medical_services_outlined),
    'sport': ('Verein und Hobby', Icons.sports_soccer_outlined),
    'trip': ('Reise', Icons.luggage_outlined),
    'home': ('Haus', Icons.home_repair_service_outlined),
  },
  groupsTitle: 'Für wen',
  groups: (store) => {
    for (final kin in (store as FamilyStore).kin) kin.id: kin.label,
  },
  marks: (store) => {
    for (final kin in (store as FamilyStore).kin) kin.id: kin.mark,
  },
  menu: (context, store) => calendarMenu(context, store, familyCalendar),
  birthdays: true,
);

const familyWords = BoardWords(
  one: 'Familie',
  many: 'Familien',
  newOne: 'Familie anlegen',
  icon: Icons.family_restroom_outlined,
  headline: 'Ein Ort für euch',
  intro:
      'Gemeinsamer Kalender, Einkaufszettel und Fotos. Lohnt sich ab zwei, '
      'auch für eine Wohngemeinschaft.',
  searchLabel: '',
  nameHint: 'Familie Berg',
  options: [closedBoard],
);

/// Zeigt [builder], sobald es einen Kreis gibt, und davor das Anlegen.
class FamilyStart extends StatelessWidget {
  const FamilyStart({super.key, required this.host, required this.builder});

  final PluginHost host;
  final Widget Function(FamilyStore store) builder;

  @override
  Widget build(BuildContext context) {
    final store = FamilyStore.of(host);
    return StoreBuilder(
      store: store,
      start: CircleFounding(store: store, words: familyWords),
      builder: (context) => builder(store),
    );
  }
}

/// Was heute ansteht.
class TodayPage extends StatelessWidget {
  const TodayPage({super.key, required this.store});

  final FamilyStore store;

  /// Übermorgen bis in zwei Wochen, damit noch Zeit für ein Geschenk ist.
  List<Happening> _birthdays(DateTime today) => [
    for (final next in store.between(addDays(today, 2), addDays(today, 14)))
      if (next.occasion.type == 'birthday') next,
  ];

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final today = dayOf(store.now);
    final now = [
      for (final next in store.on(today))
        if (next.end.isAfter(store.now)) next,
    ];
    final tomorrow = [
      for (final next in store.on(addDays(today, 1)))
        if (next.day != today || next.occasion.last == null) next,
    ];
    final tasks = store.dueBy(today);
    final birthdays = _birthdays(today);
    final shop = store.open(shopList);
    final meal = store.meal(today)?.value;
    Widget link(
      String key,
      IconData icon,
      String title,
      String hint,
      VoidCallback onTap,
    ) => ListTile(
      key: Key(key),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
    return PageList(
      children: [
        for (final board in store.invitations)
          InvitationPanel(store: store, board: board),
        CircleBar(
          store: store,
          icon: Icons.family_restroom_outlined,
          onMembers: () => openPage<void>(
            context,
            CircleMembersPage(store: store, words: familyWords),
          ),
        ),
        ListTile(
          key: const Key('go-search'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.search),
          title: const Text('Suchen'),
          onTap: () => openPage<void>(context, SearchPage(store: store)),
        ),
        const Heading('Heute'),
        for (final next in now)
          OccasionTile(store: store, words: familyCalendar, next: next),
        if (now.isEmpty)
          Text(
            'Heute steht nichts mehr an.',
            style: TextStyle(color: skin.textMuted),
          ),
        if (tomorrow.isNotEmpty) const Heading('Morgen'),
        for (final next in tomorrow)
          OccasionTile(store: store, words: familyCalendar, next: next),
        if (birthdays.isNotEmpty) const Heading('Geburtstage'),
        for (final next in birthdays)
          OccasionTile(
            store: store,
            words: familyCalendar,
            next: next,
            dated: true,
          ),
        if (tasks.isNotEmpty) const Heading('Zu erledigen'),
        for (final item in tasks) ItemTile(store: store, item: item),
        const Heading('Alles Weitere'),
        link(
          'go-shop',
          Icons.shopping_cart_outlined,
          'Einkauf',
          shop.isEmpty
              ? 'Nichts auf dem Zettel'
              : shop.map((i) => i.value.title).join(', '),
          () => store.host.openSection('lists'),
        ),
        link(
          'go-meals',
          Icons.restaurant_outlined,
          'Essensplan',
          meal == null ? 'Für heute nichts geplant' : 'Heute: ${meal.title}',
          () => openPage<void>(context, MealsPage(store: store)),
        ),
        link(
          'go-recipes',
          Icons.soup_kitchen_outlined,
          'Rezepte',
          switch (store.recipes.length) {
            0 => 'Zum Wiederkochen',
            1 => 'Eins gesammelt',
            final count => '$count gesammelt',
          },
          () => openPage<void>(context, RecipesPage(store: store)),
        ),
        link(
          'go-people',
          Icons.palette_outlined,
          'Personen und Farben',
          store.kin.map((kin) => kin.label).join(', '),
          () => openPage<void>(context, PeoplePage(store: store)),
        ),
        link(
          'go-infos',
          Icons.menu_book_outlined,
          'Nachschlagen',
          'Größen, Kontakte, Haus und Technik',
          () => openPage<void>(context, InfosPage(store: store)),
        ),
        if (store.chat case final chat?)
          link(
            'go-chat',
            Icons.forum_outlined,
            'Gespräch',
            chat.lastText ?? 'Schreiben und anrufen',
            () => store.host.openChat(chat.id),
          ),
      ],
    );
  }
}
