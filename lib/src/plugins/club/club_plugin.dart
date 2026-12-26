import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'desk.dart';
import 'home.dart';
import 'members.dart';
import 'store.dart';
import 'tasks.dart';

/// Verein: Aushang, Termine mit Zusagen, Schichten, Abstimmung und Kasse. Aufbau
/// in `docs/gemeinschaft.md`.
class ClubPlugin extends SimulPlugin {
  const ClubPlugin();

  @override
  String get id => 'club';
  @override
  String get name => 'Verein';
  @override
  String get tagline => 'Aushang, Termine, Schichten, Abstimmung und Kasse.';
  @override
  IconData get icon => Icons.diversity_3_outlined;
  @override
  Color get color => const Color(0xFF3E6B3A);
  @override
  PluginGroup get group => PluginGroup.close;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.calls,
    PluginNeed.pictures,
    PluginNeed.services,
  };

  /// Freiwillig und nur für dieses Gerät.
  @override
  List<ServiceUse> get services => const [
    ServiceUse(
      ServiceKind.ics,
      why:
          'Verein liest den Kalender und zeigt ihn dir neben den Terminen des '
          'Vereins. Die anderen sehen nur, was du übernimmst.',
    ),
    ServiceUse(
      ServiceKind.caldav,
      why:
          'Verein liest die Kalender, die du auswählst, und zeigt sie dir '
          'neben den Terminen des Vereins. Die anderen sehen nur, was du '
          'übernimmst.',
    ),
  ];
  @override
  String get privacyNote =>
      'Alles hier lesen nur die Mitglieder des Vereins, mit deinem Namen und '
      'deiner Matrix-ID. Zu- und Absagen, Gruppen und eingetragene Kinder '
      'sehen alle Mitglieder. Anwesenheit und Beiträge liest nur, wer die '
      'Aufsicht hat; auf Nachfrage gibt sie dir Auskunft. Der Server kennt den '
      'Namen des Vereins und seine Mitglieder und wer die Aufsicht hat, aber '
      'keine Inhalte.';

  @override
  void start(PluginHost host) => DeskStore.of(host);
  @override
  void stop(PluginHost host) {
    DeskStore.slot.close(host);
    ClubStore.slot.close(host);
  }

  @override
  Future<void> forgetService(PluginHost host, String serviceId) =>
      ClubStore.of(host).forgetFeed(serviceId);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'home',
      label: 'Aushang',
      icon: Icons.campaign_outlined,
      build: (context, host) => ClubStart(
        host: host,
        builder: (store) => ClubHome(store: store),
      ),
    ),
    PluginSection(
      id: 'calendar',
      label: 'Termine',
      icon: Icons.calendar_month_outlined,
      build: (context, host) => ClubStart(
        host: host,
        builder: (store) => CalendarPage(store: store, words: clubCalendar),
      ),
    ),
    PluginSection(
      id: 'tasks',
      label: 'Mitmachen',
      icon: Icons.volunteer_activism_outlined,
      build: (context, host) => ClubStart(
        host: host,
        builder: (store) => TasksPage(store: store),
      ),
    ),
    PluginSection(
      id: 'members',
      label: 'Mitglieder',
      icon: Icons.group_outlined,
      build: (context, host) => ClubStart(
        host: host,
        builder: (store) => ClubMembersPage(store: store),
      ),
    ),
  ];

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = ClubStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('An Termine erinnern'),
            subtitle: const Text('Am Abend vorher, nur aus deinen Gruppen'),
            value: store.reminds,
            onChanged: (value) =>
                attempt(context, () => store.setReminds(value)),
          ),
          OwnData(store: store),
        ],
      ),
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = ClubStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) =>
          Text(_summary(store), maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  String _summary(ClubStore store) {
    if (store.circle == null) return tagline;
    if (store.waiting.firstOrNull case final next?) {
      return 'Antwort offen: ${next.title}, ${showDay(next.day)}';
    }
    final next = store
        .between(dayOf(store.now), addDays(store.now, 14))
        .where((h) => h.end.isAfter(store.now) && store.concerns(h.occasion))
        .firstOrNull;
    return next == null
        ? 'In den nächsten zwei Wochen steht nichts an'
        : '${showDayNear(next.day, store.now)}: ${next.title}';
  }
}
