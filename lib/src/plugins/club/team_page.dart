import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'search.dart';
import 'store.dart';

/// Eine Gruppe verwalten: Name, Leitung und wer dazugehört.
class TeamPage extends StatefulWidget {
  const TeamPage({super.key, required this.store, required this.id});

  final ClubStore store;
  final String id;

  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  String _search = '';

  ClubStore get store => widget.store;
  String get id => widget.id;

  Future<void> _setLead(Team team, PluginUser user, bool leads) async {
    if (leads && !await confirmDiscard(context, store, user)) return;
    if (!mounted) return;
    await attempt(
      context,
      () => store.saveTeam(
        Team(team.name, [
          for (final other in team.leads)
            if (other != user.id) other,
          if (leads) user.id,
        ]),
        id: id,
      ),
    );
  }

  Future<void> _rename(BuildContext context, Team team) async {
    final name = await askText(
      context,
      title: 'Gruppe umbenennen',
      action: 'Speichern',
      label: 'Name',
      initial: team.name,
      maxLength: 40,
      lines: 1,
    );
    if (name != null && context.mounted) {
      await attempt(
        context,
        () => store.saveTeam(Team(name, team.leads), id: id),
      );
    }
  }

  Future<void> _drop(BuildContext context, Team team) async {
    final sure = await confirm(
      context,
      title: 'Gruppe ${team.name} entfernen?',
      text: 'Termine und Mitteilungen dieser Gruppe gelten danach für alle.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => store.dropTeam(id)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final team = store.team(id);
      if (team == null || !store.leads) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.groups_outlined,
            text: 'Diese Gruppe gibt es nicht mehr',
          ),
        );
      }
      final people = [
        for (final member in store.members)
          if (!member.invited) member.user,
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(team.name),
          actions: [
            PopupMenuButton<VoidCallback>(
              key: const Key('team-menu'),
              tooltip: 'Mehr',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const Key('team-rename'),
                  value: () => _rename(context, team),
                  child: const MenuLine(Icons.edit_outlined, 'Umbenennen'),
                ),
                PopupMenuItem(
                  key: const Key('team-drop'),
                  value: () => _drop(context, team),
                  child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                ),
              ],
            ),
          ],
        ),
        body: PageList(
          children: [
            const Heading(
              'Wer gehört dazu?',
              hint:
                  'Jedes Mitglied kann das für sich selbst ändern. Kinder '
                  'ordnen die Eltern zu. Die Leitung trägt Termine und '
                  'Mitteilungen ein, aber nur für diese Gruppe.',
            ),
            PersonSearch(
              count: people.length,
              onChanged: (text) => setState(() => _search = text),
            ),
            for (final user in people)
              if (matches(shortName(user), _search))
                CheckboxListTile(
                  key: Key('team-member-${user.id}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(shortName(user)),
                  value: store.teamsOf(user.id).contains(id),
                  onChanged: (_) =>
                      attempt(context, () => toggleTeam(store, user.id, id)),
                  secondary: FilterChip(
                    key: Key('team-lead-${user.id}'),
                    label: const Text('Leitung'),
                    selected: team.leads.contains(user.id),
                    onSelected: (value) => _setLead(team, user, value),
                  ),
                ),
          ],
        ),
      );
    },
  );
}

/// Nimmt jemanden in eine Gruppe auf oder heraus.
Future<void> toggleTeam(ClubStore store, String userId, String team) {
  final own = store.teamsOf(userId);
  final next = [
    for (final id in own)
      if (id != team && store.teams.containsKey(id)) id,
    if (!own.contains(team)) team,
  ];
  return userId == store.host.me.id
      ? store.setTeams(next)
      : store.assign(userId, next);
}

/// Die Gruppen einer Person.
class AssignSheet extends StatelessWidget {
  const AssignSheet({super.key, required this.store, required this.user});

  final ClubStore store;
  final PluginUser user;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          'Gruppen von ${shortName(user)}',
          hint: 'Die Person kann es selbst wieder ändern.',
        ),
        Choices(
          values: store.teams.keys,
          selected: store.teamsOf(user.id).contains,
          label: (id) => store.teams[id]!,
          keyOf: (id) => Key('assign-$id'),
          onTap: (id) => attempt(context, () => toggleTeam(store, user.id, id)),
        ),
        const SizedBox(height: 16),
      ],
    ),
  );
}

/// Eigene Kinder ohne Konto, für die man zu- und absagt.
class KidsPanel extends StatelessWidget {
  const KidsPanel({super.key, required this.store});

  final ClubStore store;

  @override
  Widget build(BuildContext context) {
    final kids = store.kidsOf(store.host.me.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          'Deine Kinder',
          trailing: kids.length >= Self.maxKids
              ? null
              : IconButton(
                  key: const Key('kid-new'),
                  tooltip: 'Kind eintragen',
                  onPressed: () =>
                      openPage<bool>(context, KidPage(store: store)),
                  icon: const Icon(Icons.add),
                ),
        ),
        if (kids.isEmpty)
          Text(
            'Für Kinder ohne eigenes Konto sagst du zu und ab.',
            style: TextStyle(color: context.skin.textMuted),
          ),
        for (final kid in kids)
          ListTile(
            key: Key('kid-${kid.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(kid.name),
            subtitle: Text(
              store.teamNames(kid.teams).isEmpty
                  ? 'Ohne Gruppe'
                  : store.teamNames(kid.teams),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                openPage<bool>(context, KidPage(store: store, kid: kid)),
          ),
      ],
    );
  }
}

class KidPage extends StatefulWidget {
  const KidPage({super.key, required this.store, this.kid});

  final ClubStore store;
  final Kid? kid;

  @override
  State<KidPage> createState() => _KidPageState();
}

class _KidPageState extends State<KidPage> {
  late final _name = TextEditingController(text: widget.kid?.name);
  late final _teams = {...?widget.kid?.teams};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _drop(Kid kid) async {
    final sure = await confirm(
      context,
      title: '${kid.name} entfernen?',
      text: 'Auch die Antworten für ${kid.name} verschwinden.',
      action: 'Entfernen',
    );
    if (!sure || !mounted) return;
    if (await attempt(context, () => widget.store.dropKid(kid.id)) && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teams = widget.store.teams;
    return FormPage(
      title: widget.kid == null ? 'Kind eintragen' : 'Kind bearbeiten',
      action: 'Speichern',
      missing: _name.text.trim().isEmpty ? 'Gib den Vornamen an.' : null,
      onSave: (context) => attempt(
        context,
        () => widget.store.saveKid(
          Kid(
            widget.kid?.id ?? newKey(),
            _name.text.trim(),
            _teams.where(teams.containsKey).toList(),
          ),
        ),
      ),
      children: [
        Notice(
          icon: Icons.visibility_outlined,
          text:
              'Alle Mitglieder von ${widget.store.circle?.name ?? 'eurem '
                      'Verein'} lesen den Namen und deine Antworten. Der '
              'Vorname genügt.',
        ),
        FormText(
          key: const Key('kid-name'),
          controller: _name,
          label: 'Vorname',
          helper:
              'Trag jedes Kind nur bei einem Elternteil ein, sonst zählt es '
              'doppelt.',
          maxLength: Kid.maxName,
          onChanged: (_) => setState(() {}),
        ),
        if (teams.isNotEmpty) ...[
          const Heading('Gruppen'),
          Choices(
            values: teams.keys,
            selected: _teams.contains,
            label: (id) => teams[id]!,
            keyOf: (id) => Key('kid-team-$id'),
            onTap: (id) => setState(() {
              if (!_teams.remove(id)) _teams.add(id);
            }),
          ),
        ],
        if (widget.kid case final kid?) ...[
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('kid-drop'),
              onPressed: () => _drop(kid),
              child: const Text('Kind entfernen'),
            ),
          ),
        ],
      ],
    );
  }
}
