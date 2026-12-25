import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'store.dart';

/// Mitglieder mit Ämtern und Gruppen.
class ClubMembersPage extends StatefulWidget {
  const ClubMembersPage({super.key, required this.store});

  final ClubStore store;

  @override
  State<ClubMembersPage> createState() => _ClubMembersPageState();
}

class _ClubMembersPageState extends State<ClubMembersPage> {
  String? _team;

  ClubStore get _store => widget.store;

  Future<void> _addTeam() async {
    final name = await askText(
      context,
      title: 'Neue Gruppe',
      action: 'Anlegen',
      label: 'Name',
      hint: 'Jugend, Vorstand, Tenor',
      maxLength: 40,
      lines: 1,
    );
    if (name != null && mounted) {
      await attempt(context, () => _store.addTeam(name));
    }
  }

  Future<void> _dropTeam(String id, String name) async {
    final sure = await confirm(
      context,
      title: 'Gruppe $name entfernen?',
      text: 'Termine dieser Gruppe gelten danach für alle.',
      action: 'Entfernen',
    );
    if (sure && mounted) await attempt(context, () => _store.dropTeam(id));
  }

  Future<void> _role(PluginMember member) async {
    final title = await askText(
      context,
      title: 'Amt von ${shortName(member.user)}',
      action: 'Speichern',
      label: 'Amt',
      hint: 'Kassenwart',
      note: 'Ein leeres Feld entfernt das Amt.',
      initial: _store.rolesOf(member.user.id).firstOrNull ?? '',
      maxLength: 60,
      lines: 1,
      required: false,
    );
    if (title != null && mounted) {
      await attempt(context, () => _store.setRole(member.user.id, title));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final teams = store.teams;
    final team = teams.containsKey(_team) ? _team : null;
    final mine = store.teamsOf(store.host.me.id);
    String? note(PluginUser user) {
      final parts = [
        ...store.rolesOf(user.id),
        ...store.teamsOf(user.id).map((t) => teams[t]).nonNulls,
      ];
      return parts.isEmpty ? null : parts.join(', ');
    }

    return PageList(
      children: [
        Heading(
          'Gruppen',
          trailing: store.leads
              ? IconButton(
                  key: const Key('team-new'),
                  tooltip: 'Neue Gruppe',
                  onPressed: _addTeam,
                  icon: const Icon(Icons.add),
                )
              : null,
        ),
        if (teams.isEmpty)
          Text(
            store.leads
                ? 'Mit Gruppen gelten Termine nur für die, die sie betreffen.'
                : 'Es gibt noch keine Gruppen.',
            style: TextStyle(color: context.skin.textMuted),
          )
        else ...[
          Text(
            'In welchen bist du?',
            style: TextStyle(color: context.skin.textMuted),
          ),
          const SizedBox(height: 8),
          Choices(
            values: teams.keys,
            selected: mine.contains,
            label: (id) => teams[id]!,
            keyOf: (id) => Key('my-team-$id'),
            onTap: (id) => attempt(
              context,
              () => store.setTeams([
                for (final other in mine)
                  if (other != id && teams.containsKey(other)) other,
                if (!mine.contains(id)) id,
              ]),
            ),
          ),
          if (store.leads)
            Align(
              alignment: Alignment.centerLeft,
              child: PopupMenuButton<String>(
                key: const Key('team-drop'),
                tooltip: 'Gruppe entfernen',
                onSelected: (id) => _dropTeam(id, teams[id]!),
                itemBuilder: (_) => [
                  for (final id in teams.keys)
                    PopupMenuItem(value: id, child: Text(teams[id]!)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Gruppe entfernen',
                    style: TextStyle(
                      color: context.skin.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
        const Heading('Mitglieder'),
        if (teams.isNotEmpty) ...[
          Choices(
            values: teams.keys,
            selected: (id) => id == team,
            label: (id) => 'Nur ${teams[id]!}',
            keyOf: (id) => Key('only-team-$id'),
            onTap: (id) => setState(() => _team = id == team ? null : id),
          ),
          const SizedBox(height: 8),
        ],
        CircleMembers(
          store: store,
          leadLabel: 'Aufsicht',
          note: note,
          shown: (member) =>
              team == null || store.teamsOf(member.user.id).contains(team),
          more: [
            if (store.leads) (Icons.badge_outlined, 'Amt eintragen', _role),
          ],
        ),
        if (store.leads) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('circle-invite'),
            onPressed: () => inviteToCircle(context, store),
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('Jemanden einladen'),
          ),
        ],
        const SizedBox(height: 28),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('circle-new'),
              onPressed: () async {
                final name = await askCircleName(context, clubWords);
                if (name != null && context.mounted) {
                  await attempt(context, () => store.found(name));
                }
              },
              child: Text(clubWords.newOne),
            ),
            TextButton(
              key: const Key('circle-leave'),
              onPressed: () => leaveCircle(context, store),
              child: Text('${store.circle!.name} verlassen'),
            ),
          ],
        ),
      ],
    );
  }
}
