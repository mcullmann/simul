import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'invite_code.dart';
import 'note.dart';
import 'store.dart';

/// Wer in einer Nachbarschaft ist, wer die Aufsicht hat und wie andere
/// dazukommen.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.store, required this.boardId});

  final NeighborStore store;
  final String boardId;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  late final _members = _store.host.members(widget.boardId);

  NeighborStore get _store => widget.store;

  static final _id = RegExp(r'^@[^\s:]+:[^\s:]+(:\d+)?$');

  Future<void> _invite(PluginBoard board) async {
    final user = await askText(
      context,
      title: 'Zu ${board.name} einladen',
      action: 'Einladen',
      label: 'Matrix-ID',
      hint: '@name:server.de',
      maxLength: 255,
      lines: 1,
      valid: _id.hasMatch,
    );
    if (user == null || !mounted) return;
    await attempt(context, () async {
      try {
        await _store.host.inviteToBoard(board.id, user);
      } on ExcludedException {
        if (!mounted) return;
        final sure = await confirm(
          context,
          title: 'Wieder hereinlassen?',
          text: '$user wurde hier ausgeschlossen.',
          action: 'Trotzdem einladen',
        );
        if (!sure) return;
        await _store.host.inviteToBoard(board.id, user, pardon: true);
      }
      if (mounted) showNote(context, 'Eingeladen: $user');
    });
  }

  Future<void> _exclude(PluginMember member) async {
    final name = shortName(member.user);
    final sure = await confirm(
      context,
      title: '$name ausschließen?',
      text:
          'Die Person liest ab jetzt nicht mehr mit. Was sie schon gelesen hat, '
          'bleibt auf ihrem Gerät.',
      action: 'Ausschließen',
    );
    if (!sure || !mounted) return;
    await attempt(
      context,
      () => _store.host.excludeFromBoard(widget.boardId, member.user.id),
    );
  }

  Future<void> _setLead(PluginMember member) async {
    final name = shortName(member.user);
    if (!member.moderates) {
      final sure = await confirm(
        context,
        title: '$name die Aufsicht geben?',
        text:
            '$name kann dann Einträge entfernen, Leute hereinlassen und '
            'ausschließen.',
        action: 'Aufsicht geben',
      );
      if (!sure || !mounted) return;
    }
    await attempt(
      context,
      () => _store.host.setModerator(
        widget.boardId,
        member.user.id,
        !member.moderates,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final board = _store.board(widget.boardId);
      if (board == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.holiday_village_outlined,
            text: 'Hier bist du nicht mehr dabei',
          ),
        );
      }
      final closed = board.access == BoardAccess.closed;
      final about = {
        if (closed)
          for (final entry in _store.residents(board.id))
            entry.sender.id: entry.value,
      };
      final mine = about[_store.host.me.id];
      return Scaffold(
        appBar: AppBar(title: Text(board.name)),
        body: PageList(
          children: [
            Heading('Wer ist dabei', hint: _whoEnters(board)),
            StreamBuilder(
              stream: _members,
              builder: (context, snapshot) => Column(
                children: [
                  for (final member in snapshot.data ?? const <PluginMember>[])
                    _tile(board, member, about[member.user.id]),
                ],
              ),
            ),
            if (closed) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('resident-edit'),
                onPressed: () => openPage<bool>(
                  context,
                  _EditResident(_store, board, mine ?? const Resident()),
                ),
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: Text(
                  mine == null ? 'Etwas über dich sagen' : 'Deine Angaben',
                ),
              ),
            ],
            const Heading('Nachbarn dazuholen'),
            if (board.canModerate) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('people-invite'),
                  onPressed: () => _invite(board),
                  icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                  label: const Text('Einladen'),
                ),
              ),
              const SizedBox(height: 10),
            ],
            _Join(store: _store, board: board),
          ],
        ),
      );
    },
  );

  static String _whoEnters(PluginBoard board) => switch (board.access) {
    BoardAccess.closed => 'Hinein kommt nur, wer eingeladen ist.',
    BoardAccess.onRequest => 'Wer hinein will, fragt an.',
    BoardAccess.sealed ||
    BoardAccess.open => 'Jeder kann ohne Prüfung beitreten und mitlesen.',
  };

  Widget _tile(PluginBoard board, PluginMember member, Resident? about) =>
      ListTile(
        key: Key('member-${member.user.id}'),
        contentPadding: EdgeInsets.zero,
        leading: _store.host.avatar(member.user, size: 40),
        title: Text(member.isOwn ? 'Du' : shortName(member.user)),
        subtitle: switch ([
          if (member.invited) 'Eingeladen',
          if (member.moderates) 'Aufsicht',
          if (about != null && about.where.isNotEmpty) about.where,
          if (about != null && about.helps.isNotEmpty)
            'hilft bei ${about.helps}',
        ]) {
          [] => null,
          final parts => Text(parts.join(' · ')),
        },
        trailing: !board.canModerate || member.isOwn
            ? null
            : PopupMenuButton<VoidCallback>(
                key: Key('member-menu-${member.user.id}'),
                tooltip: 'Mehr',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (!member.invited)
                    PopupMenuItem(
                      value: () => _setLead(member),
                      child: MenuLine(
                        member.moderates
                            ? Icons.remove_moderator_outlined
                            : Icons.add_moderator_outlined,
                        member.moderates ? 'Aufsicht nehmen' : 'Aufsicht geben',
                      ),
                    ),
                  PopupMenuItem(
                    value: () => _exclude(member),
                    child: const MenuLine(
                      Icons.person_off_outlined,
                      'Ausschließen',
                    ),
                  ),
                ],
              ),
      );
}

/// Wie andere dazukommen. Der Code gewährt nie Zutritt, er führt nur zur
/// Anfrage.
class _Join extends StatelessWidget {
  const _Join({required this.store, required this.board});

  final NeighborStore store;
  final PluginBoard board;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final address = board.address;
    if (board.access != BoardAccess.onRequest || address == null) {
      return Text(
        board.access == BoardAccess.closed
            ? 'Du brauchst ihre Matrix-ID. Sie steht bei ihnen in Simul auf der '
                  'ersten Seite des Bereichs Nachbarschaft.'
            : 'Stell die Nachbarschaft auf der Seite davor auf Anfrage um. Dann '
                  'gibt es hier einen Code für den Hausflur.',
        style: TextStyle(color: skin.textMuted, height: 1.4),
      );
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: InviteCode(data: address)),
          const SizedBox(height: 12),
          SelectableText(address, style: TextStyle(color: skin.text)),
          const SizedBox(height: 6),
          Text(
            'Wer das in Simul unter „Nachbarschaften finden“ eingibt, kann '
            'anfragen. Hinein kommt nur, wen die Aufsicht hereinlässt.',
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('invite-poster'),
                onPressed: () => attempt(context, () async {
                  final path = await store.host.saveFile(
                    'aushang.svg',
                    utf8.encode(invitePoster(address)),
                  );
                  if (path != null && context.mounted) {
                    showNote(context, 'Gespeichert, zum Ausdrucken bereit');
                  }
                }),
                child: const Text('Aushang für den Hausflur'),
              ),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: address));
                  if (context.mounted) showNote(context, 'Kopiert');
                },
                child: const Text('Adresse kopieren'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditResident extends StatefulWidget {
  const _EditResident(this.store, this.board, this.old);

  final NeighborStore store;
  final PluginBoard board;
  final Resident old;

  @override
  State<_EditResident> createState() => _EditResidentState();
}

class _EditResidentState extends State<_EditResident> {
  late final _where = TextEditingController(text: widget.old.where);
  late final _helps = TextEditingController(text: widget.old.helps);

  @override
  void dispose() {
    _where.dispose();
    _helps.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Über dich',
    action: 'Speichern',
    onSave: (context) => attempt(
      context,
      () => widget.store.setResident(
        widget.board.id,
        Resident(where: _where.text.trim(), helps: _helps.text.trim()),
      ),
    ),
    children: [
      Notice(
        icon: Icons.lock_outline,
        text:
            'Beides ist freiwillig. Es lesen nur die ${widget.board.members} '
            'Mitglieder von ${widget.board.name}. Leere Felder entfernen die '
            'Angabe wieder.',
      ),
      FormText(
        key: const Key('resident-where'),
        controller: _where,
        label: 'Wo wohnst du?',
        hint: '2. Stock links',
        maxLength: Resident.maxWhere,
      ),
      FormText(
        key: const Key('resident-helps'),
        controller: _helps,
        label: 'Womit kannst du helfen?',
        hint: 'Computer, Blumen gießen',
        maxLength: Resident.maxHelps,
        lines: 2,
      ),
    ],
  );
}
