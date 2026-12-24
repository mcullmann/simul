import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'chat_providers.dart';

/// Fragt, in welche Chats die Nachricht soll, und schickt sie dorthin.
Future<void> showForwardDialog(
  BuildContext context, {
  required String roomId,
  required MessageInfo message,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final count = await showDialog<int>(
    context: context,
    builder: (_) => _ForwardDialog(roomId: roomId, eventId: message.eventId!),
  );
  if (count == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        count == 1 ? 'Weitergeleitet' : 'In $count Chats weitergeleitet',
      ),
    ),
  );
}

class _ForwardDialog extends ConsumerStatefulWidget {
  const _ForwardDialog({required this.roomId, required this.eventId});

  final String roomId;
  final String eventId;

  @override
  ConsumerState<_ForwardDialog> createState() => _ForwardDialogState();
}

class _ForwardDialogState extends ConsumerState<_ForwardDialog> {
  String _filter = '';
  final _targets = <String>{};
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final core = ref.read(coreProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    final count = _targets.length;
    try {
      // Was geklappt hat, fällt aus der Auswahl: Ein neuer Versuch schickt
      // nichts doppelt.
      for (final target in _targets.toList()) {
        await core.forward(widget.roomId, widget.eventId, target);
        _targets.remove(target);
      }
    } on CoreException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(count);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final all = ref.watch(roomsProvider).value ?? const <RoomInfo>[];
    final encrypted =
        all
            .where((r) => r.id == roomOf(widget.roomId))
            .firstOrNull
            ?.isEncrypted ??
        true;
    final rooms = [
      for (final r in all)
        if (!r.isInvite && r.name.toLowerCase().contains(_filter)) r,
    ];
    return AlertDialog(
      title: const Text('Weiterleiten'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('forward-search'),
              autofocus: true,
              onChanged: (value) =>
                  setState(() => _filter = value.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'Suchen',
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 20),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: rooms.length,
                itemBuilder: (context, index) {
                  final room = rooms[index];
                  return CheckboxListTile(
                    key: Key('forward-${room.id}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    secondary: NameAvatar(
                      name: room.name,
                      picture: room.picture,
                      size: 34,
                      fallbackIcon: room.isDirect ? Icons.person : Icons.group,
                    ),
                    title: EmojiText(
                      room.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // Was hier geschützt war, wäre es dort nicht mehr.
                    subtitle: encrypted && !room.isEncrypted
                        ? Text(
                            'Nicht verschlüsselt: Der Server kann mitlesen',
                            style: TextStyle(color: skin.danger, fontSize: 12),
                          )
                        : null,
                    value: _targets.contains(room.id),
                    onChanged: _busy
                        ? null
                        : (on) => setState(
                            () => on ?? false
                                ? _targets.add(room.id)
                                : _targets.remove(room.id),
                          ),
                  );
                },
              ),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error, style: TextStyle(color: skin.danger)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('forward-submit'),
          onPressed: _busy || _targets.isEmpty ? null : _submit,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}
