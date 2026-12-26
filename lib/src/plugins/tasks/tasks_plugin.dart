import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'pages.dart';
import 'store.dart';

/// Aufgaben: eigene Listen, geteilte Listen und die eigene Vikunja an einem Ort.
/// Aufbau in `docs/aufgaben.md`.
class TasksPlugin extends SimulPlugin {
  const TasksPlugin();

  @override
  String get id => 'tasks';
  @override
  String get name => 'Aufgaben';
  @override
  String get tagline => 'Was heute ansteht, aus allen Listen.';
  @override
  IconData get icon => Icons.task_alt_outlined;
  @override
  Color get color => const Color(0xFF34568B);
  @override
  PluginGroup get group => PluginGroup.close;
  @override
  Set<PluginNeed> get needs => const {PluginNeed.boards, PluginNeed.services};
  @override
  List<ServiceUse> get services => const [
    ServiceUse(
      ServiceKind.vikunja,
      why:
          'Zeigt deine Projekte und Aufgaben aus Vikunja neben den eigenen, legt '
          'neue an, ändert sie und hakt sie ab. Vikunja erfährt dabei deine '
          'IP-Adresse und was du dort änderst, aber nichts über deine eigenen '
          'Listen oder Chats.',
      writes: true,
    ),
  ];
  @override
  String get privacyNote =>
      'Eigene Listen sind Ende-zu-Ende verschlüsselt und auf allen deinen '
      'Geräten gleich. Der Server sieht, dass und wann sich etwas ändert, aber '
      'nicht was, auch keine Listennamen. Geteilte Listen lesen nur die '
      'Eingeladenen, wer das ist, sieht auch der Server. Verbindest du eine '
      'Vikunja, kann deren Betreiber alles lesen, was dort liegt.';

  @override
  void start(PluginHost host) => TaskStore.of(host);
  @override
  void stop(PluginHost host) => TaskStore.slot.close(host);

  @override
  String? unsent(PluginHost host, String serviceId) {
    final remote = TaskStore.of(host).remotes
        .where((r) => r.id == serviceId)
        .firstOrNull;
    return switch (remote?.ops.length ?? 0) {
      0 => null,
      1 => 'eine Änderung an deinen Aufgaben',
      final n => '$n Änderungen an deinen Aufgaben',
    };
  }

  @override
  Future<void> forgetService(PluginHost host, String serviceId) =>
      TaskStore.of(host).forgetService(serviceId);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'today',
      label: 'Heute',
      icon: Icons.today_outlined,
      build: (context, host) => TodayPage(store: TaskStore.of(host)),
    ),
    PluginSection(
      id: 'upcoming',
      label: 'Demnächst',
      icon: Icons.event_outlined,
      build: (context, host) => UpcomingPage(store: TaskStore.of(host)),
    ),
    PluginSection(
      id: 'lists',
      label: 'Listen',
      icon: Icons.checklist_outlined,
      build: (context, host) => ListsPage(store: TaskStore.of(host)),
    ),
  ];

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = TaskStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const Key('names'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Titel in Erinnerungen zeigen'),
            subtitle: const Text(
              'Sie stehen dann auch auf dem Sperrbildschirm',
            ),
            value: store.namesTasks,
            onChanged: (value) => attempt(context, () => store.setNames(value)),
          ),
          OwnData(
            store: store,
            asText: store.export,
            hint: store.remotes.isEmpty
                ? null
                : 'Aufgaben aus Vikunja sind nicht dabei, die exportiert Vikunja '
                      'selbst.',
          ),
        ],
      ),
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = TaskStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final open = [...store.late, ...store.today];
        if (open.isEmpty) return const Text('Für heute ist nichts offen');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${open.length} für heute',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final task in open.take(3))
              Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        );
      },
    );
  }
}
