import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'store.dart';

/// Lässt jemanden wählen und lädt in Tafel und Gespräch ein.
Future<void> inviteToCircle(BuildContext context, CircleStore store) async {
  PluginUser? user;
  await attempt(context, () async {
    user = await store.host.pickPerson(
      context,
      title: 'Jemanden einladen',
      note:
          'Wer dabei ist, sieht alles in ${store.circle!.name}, auch was schon '
          'dasteht.',
      without: {for (final member in store.members) member.user.id},
    );
  });
  final id = user?.id;
  if (id == null || !context.mounted) return;
  await attemptInvite(
    context,
    id,
    ({required pardon}) => store.invite(id, pardon: pardon),
    from: store.circle!.name,
  );
}

/// Wer dazugehört, mit allem, was man an der Mitgliedschaft ändern kann.
class CircleMembers extends StatelessWidget {
  const CircleMembers({
    super.key,
    required this.store,
    this.leadLabel = 'Verwaltet mit',
    this.note,
    this.shown,
    this.more = const [],
  });

  final CircleStore store;

  /// Zeigt nur einen Teil der Mitglieder.
  final bool Function(PluginMember member)? shown;

  /// Weitere Einträge im Menü einer Person, auch der eigenen.
  final List<(IconData, String, void Function(PluginMember member))> more;

  /// Steht bei allen mit Aufsicht.
  final String leadLabel;

  /// Eine Angabe zu einer Person, etwa ihre Aufgabe.
  final String? Function(PluginUser user)? note;

  Future<void> _setLead(BuildContext context, PluginMember member) async {
    final gives = !member.moderates;
    if (gives && !await confirmDiscard(context, store, member.user)) return;
    if (!context.mounted) return;
    await attempt(context, () => store.setLead(member.user.id, gives));
  }

  Future<void> _exclude(BuildContext context, PluginMember member) async {
    final name = shortName(member.user);
    final sure = await confirm(
      context,
      title: '$name ausschließen?',
      text:
          'Die Person liest ab jetzt nicht mehr mit und kann nicht '
          'zurückkommen. Was sie schon gelesen hat, bleibt auf ihrem Gerät.',
      action: 'Ausschließen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => store.exclude(member.user.id));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final member in store.members)
        if (shown?.call(member) ?? true) _tile(context, member),
    ],
  );

  Widget _tile(BuildContext context, PluginMember member) {
    final own = member.isOwn;
    return ListTile(
      key: Key('member-${member.user.id}'),
      contentPadding: EdgeInsets.zero,
      leading: store.host.avatar(member.user, size: 40),
      title: Text(member.isOwn ? 'Du' : shortName(member.user)),
      subtitle: switch ([
        if (member.invited) 'Eingeladen',
        ?note?.call(member.user),
        if (member.moderates) leadLabel,
      ]) {
        [] => null,
        final parts => Text(parts.join(' · ')),
      },
      trailing: !store.leads || own && more.isEmpty
          ? null
          : PopupMenuButton<VoidCallback>(
              key: Key('member-menu-${member.user.id}'),
              tooltip: 'Mehr',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final (icon, label, action) in more)
                  PopupMenuItem(
                    value: () => action(member),
                    child: MenuLine(icon, label),
                  ),
                if (!own && !member.invited)
                  PopupMenuItem(
                    value: () => _setLead(context, member),
                    child: MenuLine(
                      member.moderates
                          ? Icons.remove_moderator_outlined
                          : Icons.add_moderator_outlined,
                      member.moderates ? 'Aufsicht nehmen' : 'Aufsicht geben',
                    ),
                  ),
                if (!own)
                  PopupMenuItem(
                    value: () => _exclude(context, member),
                    child: const MenuLine(
                      Icons.person_off_outlined,
                      'Ausschließen',
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Fragt nach, bevor beim Übertragen verschwindet, was von [user] nicht gilt.
Future<bool> confirmDiscard(
  BuildContext context,
  CircleStore store,
  PluginUser user,
) async {
  final count = store.rejected(user.id).length;
  if (count == 0) return true;
  final name = shortName(user);
  return confirm(
    context,
    title: count == 1
        ? 'Ein Eintrag von $name wird entfernt'
        : '$count Einträge von $name werden entfernt',
    text:
        '$name durfte das nicht einstellen, deshalb galt es bisher nicht. '
        'Bliebe es stehen, würde es jetzt gültig. Entferntes lässt sich '
        'nicht zurückholen.',
    action: 'Entfernen und übertragen',
  );
}

/// Den Kreis verlassen, mit Rückfrage. `true`: verlassen.
Future<bool> leaveCircle(BuildContext context, CircleStore store) async {
  final sure = await confirm(
    context,
    title: '${store.circle!.name} verlassen?',
    text:
        'Du verlässt auch das Gespräch und kommst nur mit einer neuen '
        'Einladung zurück. Was du eingetragen hast, bleibt für die anderen '
        'stehen. In den Einstellungen des Bereichs kannst du es vorher '
        'entfernen.',
    action: 'Verlassen',
  );
  if (!sure || !context.mounted) return false;
  return attempt(context, store.leave);
}

/// Name des Kreises oben auf der Startseite, zum Wechseln, wenn es mehrere gibt.
class CircleBar extends StatelessWidget {
  const CircleBar({
    super.key,
    required this.store,
    required this.icon,
    required this.onMembers,
  });

  final CircleStore store;
  final IconData icon;
  final VoidCallback onMembers;

  @override
  Widget build(BuildContext context) {
    final circle = store.circle!;
    final names = [
      for (final member in store.members)
        if (!member.isOwn && !member.invited) shortName(member.user),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (store.boards.length > 1) ...[
          Choices(
            values: store.boards,
            selected: (board) => board.id == circle.id,
            label: (board) => board.name,
            keyOf: (board) => Key('circle-${board.id}'),
            onTap: (board) => store.choose(board.id),
          ),
          const SizedBox(height: 6),
        ],
        ListTile(
          key: const Key('circle-bar'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: context.skin.accent),
          title: Text(
            circle.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            store.invitations.isNotEmpty
                ? 'Du hast eine Einladung'
                : names.isEmpty
                ? 'Noch bist du allein. Lade jemanden ein.'
                : names.length <= 4
                ? names.join(', ')
                : '${circle.members} Mitglieder',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onMembers,
        ),
      ],
    );
  }
}

/// Der Anfang: einen Kreis anlegen oder eine Einladung annehmen.
class CircleFounding extends StatefulWidget {
  const CircleFounding({super.key, required this.store, required this.words});

  final CircleStore store;
  final BoardWords words;

  @override
  State<CircleFounding> createState() => _CircleFoundingState();
}

class _CircleFoundingState extends State<CircleFounding> {
  bool _busy = false;

  Future<void> _found() async {
    final name = await askCircleName(context, widget.words);
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    await attempt(context, () => widget.store.found(name));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final skin = context.skin;
      return PageList(
        children: [
          const SizedBox(height: 12),
          Text(
            widget.words.headline,
            style: TextStyle(
              color: skin.text,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.words.intro,
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 18),
          for (final board in widget.store.invitations)
            InvitationPanel(store: widget.store, board: board),
          FilledButton(
            key: const Key('circle-found'),
            onPressed: _busy ? null : _found,
            child: Text(widget.words.newOne),
          ),
          const SizedBox(height: 14),
          Text(
            'Lädt dich jemand ein, steht die Einladung hier.',
            style: TextStyle(color: skin.textMuted),
          ),
        ],
      );
    },
  );
}

Future<String?> askCircleName(BuildContext context, BoardWords words) =>
    askText(
      context,
      title: words.newOne,
      action: 'Anlegen',
      label: 'Name',
      hint: words.nameHint,
      note: 'Den Namen kann der Server lesen, alles andere nicht.',
      maxLength: 60,
      lines: 1,
    );

/// Eine Einladung in einen Kreis.
class InvitationPanel extends StatelessWidget {
  const InvitationPanel({super.key, required this.store, required this.board});

  final CircleStore store;
  final PluginBoard board;

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Einladung: ${board.name}',
    hint: board.about.isEmpty ? null : board.about,
    child: Wrap(
      spacing: 8,
      children: [
        FilledButton(
          key: Key('circle-accept-${board.id}'),
          onPressed: () => attempt(context, () async {
            await store.host.joinBoard(board);
            store.choose(board.id);
          }),
          child: const Text('Beitreten'),
        ),
        TextButton(
          onPressed: () =>
              attempt(context, () => store.host.leaveBoard(board.id)),
          child: const Text('Ablehnen'),
        ),
      ],
    ),
  );
}

/// Mitglieder, Einladen, weitere Kreise und Verlassen.
class CircleMembersPage extends StatelessWidget {
  const CircleMembersPage({
    super.key,
    required this.store,
    required this.words,
    this.leadLabel = 'Verwaltet mit',
  });

  final CircleStore store;
  final BoardWords words;
  final String leadLabel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final circle = store.circle;
      if (circle == null) return const Scaffold();
      return Scaffold(
        appBar: AppBar(title: Text(circle.name)),
        body: PageList(
          children: [
            const Heading('Wer dabei ist'),
            CircleMembers(store: store, leadLabel: leadLabel),
            const SizedBox(height: 12),
            if (store.leads)
              FilledButton.icon(
                key: const Key('circle-invite'),
                onPressed: () => inviteToCircle(context, store),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Jemanden einladen'),
              )
            else
              Text(
                'Einladen kann, wer die Aufsicht hat.',
                style: TextStyle(color: context.skin.textMuted),
              ),
            const SizedBox(height: 28),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('circle-new'),
                  onPressed: () async {
                    final name = await askCircleName(context, words);
                    if (name == null || !context.mounted) return;
                    if (await attempt(context, () => store.found(name)) &&
                        context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  child: Text(words.newOne),
                ),
                TextButton(
                  key: const Key('circle-leave'),
                  onPressed: () async {
                    if (await leaveCircle(context, store) && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  child: Text('${circle.name} verlassen'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
