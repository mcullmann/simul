import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'lists.dart';
import 'photos.dart';
import 'store.dart';
import 'things.dart';

/// Familie: Termine, Listen und Fotos, ohne Ortung. Aufbau in
/// `docs/gemeinschaft.md`.
class FamilyPlugin extends SimulPlugin {
  const FamilyPlugin();

  @override
  String get id => 'family';
  @override
  String get name => 'Familie';
  @override
  String get tagline => 'Termine, Einkauf und Fotos an einem Ort.';
  @override
  IconData get icon => Icons.family_restroom_outlined;
  @override
  Color get color => const Color(0xFF8A5A1C);
  @override
  PluginGroup get group => PluginGroup.close;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.pictures,
    PluginNeed.calls,
  };
  @override
  String get privacyNote =>
      'Termine, Listen und Fotos lesen nur die Eingeladenen, sie sind '
      'verschlüsselt. Der Server kennt den Namen des Kreises und wer '
      'dazugehört. Deinen Standort fragt Simul nie ab, und niemand sieht hier, '
      'wo du bist.';

  @override
  void start(PluginHost host) => FamilyStore.of(host);
  @override
  void stop(PluginHost host) => FamilyStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'today',
      label: 'Heute',
      icon: Icons.home_outlined,
      build: (context, host) => FamilyStart(
        host: host,
        builder: (store) => TodayPage(store: store),
      ),
    ),
    PluginSection(
      id: 'calendar',
      label: 'Kalender',
      icon: Icons.calendar_month_outlined,
      build: (context, host) => FamilyStart(
        host: host,
        builder: (store) => CalendarPage(store: store, words: familyCalendar),
      ),
    ),
    PluginSection(
      id: 'lists',
      label: 'Listen',
      icon: Icons.checklist_outlined,
      build: (context, host) => FamilyStart(
        host: host,
        builder: (store) => ListsPage(store: store),
      ),
    ),
    PluginSection(
      id: 'photos',
      label: 'Fotos',
      icon: Icons.photo_library_outlined,
      build: (context, host) => FamilyStart(
        host: host,
        builder: (store) => PhotosPage(store: store),
      ),
    ),
  ];

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = FamilyStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('An Termine und Aufgaben erinnern'),
            subtitle: const Text('Am Abend vorher'),
            value: store.reminds,
            onChanged: (value) =>
                attempt(context, () => store.setReminds(value)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Alle Termine melden'),
            subtitle: const Text('Auch solche, die nur andere betreffen'),
            value: store.hearsAll,
            onChanged: (value) =>
                attempt(context, () => store.setHearsAll(value)),
          ),
          OwnData(store: store),
        ],
      ),
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = FamilyStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) =>
          Text(_summary(store), maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  String _summary(FamilyStore store) {
    if (store.circle == null) return tagline;
    final next = store
        .on(dayOf(store.now))
        .where((h) => h.end.isAfter(store.now))
        .firstOrNull;
    if (next != null) {
      return next.occasion.minutes == null
          ? next.title
          : '${showTime(next.start)} ${next.title}';
    }
    final shop = store.open(shopList).length;
    return shop == 0 ? 'Heute steht nichts an' : '$shop auf dem Einkaufszettel';
  }
}
