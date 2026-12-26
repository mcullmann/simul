import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../vanish/vanish.dart';
import 'people.dart';
import 'pictures.dart';

/// Zeigt Bild, Name und Mitglieder eines Chats und was man daran ändern darf.
Future<void> showRoomDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _RoomDialog(roomId: roomId),
    );

class _RoomDialog extends ConsumerStatefulWidget {
  const _RoomDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_RoomDialog> createState() => _RoomDialogState();
}

class _RoomDialogState extends ConsumerState<_RoomDialog> {
  bool _busy = false;
  String? _error;

  MessengerCore get _core => ref.read(coreProvider);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await action();
    } on CoreException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    ref.invalidate(peopleProvider(widget.roomId));
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _rename(String name) => showInputDialog(
    context,
    title: 'Name ändern',
    label: 'Name',
    initial: name,
    action: 'Speichern',
    onSubmit: (value) async {
      await _core.renameRoom(widget.roomId, value);
      return null;
    },
  );

  Future<void> _invite() async {
    await showInputDialog(
      context,
      title: 'Einladen',
      label: 'Matrix-ID',
      hint: '@name:server.de',
      action: 'Einladen',
      onSubmit: (userId) async {
        await _core.invite(widget.roomId, userId);
        return null;
      },
    );
    if (mounted) ref.invalidate(peopleProvider(widget.roomId));
  }

  Future<void> _message(PersonInfo person) => _run(() async {
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context);
    final id = await _core.startDirectChat(person.userId);
    navigator.pop();
    router.go('/room/${Uri.encodeComponent(id)}');
  });

  Future<void> _remove(PersonInfo person, {required bool ban}) async {
    final confirmed = await showConfirmDialog(
      context,
      title: ban
          ? '${person.name} sperren?'
          : person.presence == Presence.invited
          ? 'Einladung an ${person.name} zurückziehen?'
          : '${person.name} entfernen?',
      text: ban
          ? '${person.name} fliegt heraus und kann nicht wieder eingeladen '
                'werden, bis jemand die Sperre aufhebt.'
          : '${person.name} kann später wieder eingeladen werden.',
      action: ban ? 'Sperren' : 'Entfernen',
    );
    if (!confirmed) return;
    await _run(
      () => ban
          ? _core.banMember(widget.roomId, person.userId)
          : _core.removeMember(widget.roomId, person.userId),
    );
  }

  Future<void> _setRole(PersonInfo person, Role role) async {
    // Gleichgestellte kann man später nicht mehr zurückstufen.
    if (role == Role.admin) {
      final confirmed = await showConfirmDialog(
        context,
        title: '${person.name} zum Admin machen?',
        text:
            'Admins dürfen alles. Du kannst ${person.name} diese Rolle dann '
            'möglicherweise nicht mehr nehmen.',
        action: 'Zum Admin machen',
      );
      if (!confirmed) return;
    }
    await _run(() => _core.setRole(widget.roomId, person.userId, role));
  }

  Future<void> _openMenu(PersonInfo person, Offset position) async {
    PopupMenuItem<VoidCallback> item(
      String key,
      IconData icon,
      String label,
      VoidCallback action,
    ) => PopupMenuItem(
      key: Key('person-$key'),
      value: action,
      child: MenuLine(icon, label),
    );
    final action = await showMenu<VoidCallback>(
      context: context,
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
      position: menuPosition(context, position),
      items: [
        PopupMenuItem(
          enabled: false,
          child: Text(
            person.userId,
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
        ),
        if (!person.isOwn) ...[
          if (person.presence != Presence.banned)
            item(
              'message',
              Icons.chat_bubble_outline,
              'Nachricht schreiben',
              () => _message(person),
            ),
          for (final role in person.roles)
            if (role != person.role)
              item(
                'role-${role.name}',
                Icons.shield_outlined,
                'Zu „${roleLabel(role)}“ machen',
                () => _setRole(person, role),
              ),
          if (person.canRemove)
            item(
              'remove',
              Icons.person_remove_outlined,
              person.presence == Presence.invited
                  ? 'Einladung zurückziehen'
                  : 'Entfernen',
              () => _remove(person, ban: false),
            ),
          if (person.canBan)
            item(
              'ban',
              Icons.block,
              'Aus der Gruppe sperren',
              () => _remove(person, ban: true),
            ),
          if (person.canUnban)
            item(
              'unban',
              Icons.lock_open_outlined,
              'Sperre aufheben',
              () => _run(() => _core.unbanMember(widget.roomId, person.userId)),
            ),
          item(
            'block',
            person.isBlocked
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            person.isBlocked ? 'Nicht mehr blockieren' : 'Für mich blockieren',
            () => _run(
              () => toggleBlocked(
                context,
                ref,
                person.userId,
                person.name,
                blocked: person.isBlocked,
                area: ref.read(roomProvider(widget.roomId))?.area?.area,
              ),
            ),
          ),
        ],
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final room = ref.watch(roomProvider(widget.roomId));
    final loaded = ref.watch(peopleProvider(widget.roomId));
    final info = loaded.value;
    // In einem Chat zu zweit kommen Name und Bild vom anderen.
    final direct = room?.isDirect ?? false;
    final edit = !_busy && !direct && info != null;

    return AlertDialog(
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (room != null)
              Row(
                children: [
                  NameAvatar(
                    name: room.name,
                    picture: room.picture,
                    size: 64,
                    fallbackIcon: direct ? Icons.person : Icons.group,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EmojiText(
                          room.name,
                          key: const Key('room-dialog-name'),
                          style: TextStyle(
                            color: skin.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          room.isEncrypted
                              ? 'Ende-zu-Ende-verschlüsselt'
                              : 'Nicht verschlüsselt',
                          style: TextStyle(color: skin.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            if (edit && (info.canRename || info.canSetPicture)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                children: [
                  if (info.canRename)
                    TextButton(
                      key: const Key('room-rename'),
                      onPressed: () => _rename(room?.name ?? ''),
                      child: const Text('Name ändern'),
                    ),
                  if (info.canSetPicture)
                    TextButton(
                      key: const Key('room-picture'),
                      onPressed: () => _run(
                        () => pickPicture(
                          ref,
                          (path) => _core.setRoomPicture(widget.roomId, path),
                        ),
                      ),
                      child: const Text('Bild ändern'),
                    ),
                  if (info.canSetPicture && room?.picture != null)
                    TextButton(
                      key: const Key('room-picture-remove'),
                      onPressed: () =>
                          _run(() => _core.setRoomPicture(widget.roomId, null)),
                      child: const Text('Bild entfernen'),
                    ),
                ],
              ),
            ],
            if (room != null &&
                !room.isForum &&
                room.area == null &&
                ((info?.canSetVanishing ?? false) || room.vanishMs != null))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('room-vanish'),
                  onPressed: _busy || !(info?.canSetVanishing ?? false)
                      ? null
                      : () => showVanishDialog(
                          context,
                          room.id,
                          room.vanishMs?.toInt(),
                        ),
                  icon: const Icon(Icons.timer_outlined, size: 18),
                  label: Text(switch (room.vanishMs) {
                    final ms? =>
                      'Nachrichten verschwinden ${vanishAfter(ms.toInt())}',
                    null => 'Nachrichten verschwinden: aus',
                  }),
                ),
              ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  key: const Key('room-dialog-error'),
                  style: TextStyle(color: skin.danger),
                ),
              ),
            const SizedBox(height: 12),
            Flexible(
              child: switch (loaded) {
                AsyncValue(value: final info?) => _list(info),
                AsyncError(:final error) => Text('$error'),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ],
        ),
      ),
      actions: [
        if (room != null)
          TextButton(
            key: const Key('room-leave'),
            style: TextButton.styleFrom(foregroundColor: skin.danger),
            onPressed: _busy
                ? null
                : () async {
                    final navigator = Navigator.of(context);
                    if (await leaveRoom(context, ref, room)) navigator.pop();
                  },
            child: const Text('Verlassen'),
          ),
        FilledButton(
          key: const Key('room-dialog-done'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }

  Widget _list(PeopleInfo info) {
    List<PersonInfo> where(Presence presence) => [
      for (final p in info.people)
        if (p.presence == presence) p,
    ];
    final joined = where(Presence.joined);
    final invited = where(Presence.invited);
    final banned = where(Presence.banned);
    final rows = <Object>[
      joined.length == 1 ? '1 MITGLIED' : '${joined.length} MITGLIEDER',
      if (info.canInvite) const _InviteRow(),
      ...joined,
      if (invited.isNotEmpty) ...['EINGELADEN', ...invited],
      if (banned.isNotEmpty) ...['GESPERRT', ...banned],
    ];
    return ListView.builder(
      shrinkWrap: true,
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final PersonInfo person => _PersonRow(
          key: Key('person-${person.userId}'),
          person: person,
          onMenu: _busy ? null : (position) => _openMenu(person, position),
        ),
        final String title => Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            title,
            style: TextStyle(
              color: context.skin.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
        _ => ListTile(
          key: const Key('room-invite'),
          contentPadding: EdgeInsets.zero,
          leading: const SizedBox(
            width: 36,
            child: Icon(Icons.person_add_alt_1_outlined),
          ),
          title: const Text('Jemanden einladen'),
          onTap: _busy ? null : _invite,
        ),
      },
    );
  }
}

class _InviteRow {
  const _InviteRow();
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.person, required this.onMenu});

  final PersonInfo person;
  final void Function(Offset position)? onMenu;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final notes = [
      if (person.role != Role.member) roleLabel(person.role),
      if (person.isBlocked) 'von dir blockiert',
    ];
    return Builder(
      builder: (context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: NameAvatar(
          name: person.name,
          picture: person.picture,
          size: 36,
        ),
        title: EmojiText(
          person.isOwn ? '${person.name} (du)' : person.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: notes.isEmpty
            ? null
            : Text(
                notes.join(' · '),
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
        trailing: person.isOwn ? null : const Icon(Icons.more_vert, size: 20),
        onTap: person.isOwn || onMenu == null
            ? null
            : () {
                final box = context.findRenderObject()! as RenderBox;
                onMenu!(box.localToGlobal(box.size.bottomRight(Offset.zero)));
              },
      ),
    );
  }
}
