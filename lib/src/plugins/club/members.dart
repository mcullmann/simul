import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'desk.dart';
import 'desk_pages.dart';
import 'home.dart';
import 'store.dart';
import 'team_page.dart';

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
      await attempt(context, () => _store.saveTeam(Team(name)));
    }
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

  Future<void> _assign(PluginMember member) =>
      openSheet<void>(context, AssignSheet(store: _store, user: member.user));

  /// Was die Aufsicht über jemanden führt, zum Weitergeben an die Person.
  Future<void> _record(PluginMember member) async {
    await Clipboard.setData(
      ClipboardData(text: DeskStore.of(_store.host).record(member.user)),
    );
    if (mounted) {
      showNote(context, 'Anwesenheit und Beiträge kopiert');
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
        for (final id in store.teamsOf(user.id))
          if (teams[id] case final name?)
            store.team(id)!.leads.contains(user.id) ? '$name (Leitung)' : name,
        for (final kid in store.kidsOf(user.id))
          [
            'Kind ${kid.name}',
            if (store.teamNames(kid.teams) case final names
                when names.isNotEmpty)
              '($names)',
          ].join(' '),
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
          for (final id in teams.keys)
            if (store.leads || store.team(id)!.leads.isNotEmpty)
              ListTile(
                key: Key('team-$id'),
                contentPadding: EdgeInsets.zero,
                title: Text(teams[id]!),
                subtitle: Text(switch ([
                  for (final user in store.team(id)!.leads)
                    if (store.member(user) case final member?)
                      shortName(member.user),
                ]) {
                  [] => 'Ohne eigene Leitung',
                  final names => 'Leitung: ${names.join(', ')}',
                }),
                trailing: store.leads ? const Icon(Icons.chevron_right) : null,
                onTap: !store.leads
                    ? null
                    : () => openPage<void>(
                        context,
                        TeamPage(store: store, id: id),
                      ),
              ),
        ],
        KidsPanel(store: store),
        if (store.leads) ...[
          const Heading('Nur für die Aufsicht'),
          ListTile(
            key: const Key('desk'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.fact_check_outlined,
              color: context.skin.accent,
            ),
            title: const Text('Anwesenheit und Beiträge'),
            subtitle: const Text('Lesen kann das nur, wer die Aufsicht hat'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage<void>(
              context,
              DeskPage(store: DeskStore.of(store.host)),
            ),
          ),
        ],
        const Heading('Mitglieder'),
        if (teams.isNotEmpty) ...[
          Text(
            'Gruppen bestimmen, wem etwas gezeigt und gemeldet wird. Lesen '
            'können alle Mitglieder alles.',
            style: TextStyle(color: context.skin.textMuted),
          ),
          const SizedBox(height: 8),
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
              team == null ||
              store.teamsOf(member.user.id).contains(team) ||
              store.kidsOf(member.user.id).any((k) => k.teams.contains(team)),
          more: [
            if (store.leads) ...[
              (Icons.badge_outlined, 'Amt eintragen', _role),
              if (teams.isNotEmpty)
                (Icons.groups_outlined, 'Gruppen zuordnen', _assign),
              if (DeskStore.of(store.host).circle != null)
                (Icons.assignment_ind_outlined, 'Auskunft kopieren', _record),
            ],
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
