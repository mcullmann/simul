import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/dialogs.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'community_providers.dart';

/// Fragt nach einem Namen, legt eine Community an und öffnet sie.
Future<void> createCommunity(BuildContext context, WidgetRef ref) async {
  final core = ref.read(coreProvider);
  final selection = ref.read(selectedCommunityProvider.notifier);
  final id = await showInputDialog(
    context,
    title: 'Neue Community',
    label: 'Name',
    explanation:
        'Eine Community bündelt Kanäle, zum Beispiel für einen Verein. '
        'Beitreten kann nur, wen du einlädst.',
    action: 'Anlegen',
    onSubmit: core.createCommunity,
  );
  if (id != null) selection.select(id);
}

/// Legt einen Kanal in [group] an und liefert seine Raum-ID.
Future<String?> createChannel(
  BuildContext context,
  WidgetRef ref,
  CommunityInfo community, {
  String? groupId,
  String? groupName,
}) => showInputDialog(
  context,
  title: groupName == null ? 'Neuer Kanal' : 'Neuer Kanal in „$groupName“',
  label: 'Name',
  explanation:
      'Alle in „${community.name}“ können den Kanal sehen und beitreten. '
      'Nachrichten sind Ende-zu-Ende-verschlüsselt.',
  action: 'Anlegen',
  onSubmit: (name) => ref
      .read(coreProvider)
      .createChannel(community.id, groupId ?? community.id, name),
);

/// Legt einen Sprachkanal in [groupId] an und liefert seine Raum-ID.
Future<String?> createVoiceChannel(
  BuildContext context,
  WidgetRef ref,
  CommunityInfo community, {
  String? groupId,
  String? groupName,
}) => showInputDialog(
  context,
  title: groupName == null
      ? 'Neuer Sprachkanal'
      : 'Neuer Sprachkanal in „$groupName“',
  label: 'Name',
  explanation:
      'Ein Raum zum Reden, zum Beispiel beim Spielen. Alle in '
      '„${community.name}“ sehen, wer darin ist, und kommen mit einem Klick '
      'dazu, ohne dass es klingelt. Gespräche sind Ende-zu-Ende-verschlüsselt.',
  action: 'Anlegen',
  onSubmit: (name) => ref
      .read(coreProvider)
      .createVoiceChannel(community.id, groupId ?? community.id, name),
);

/// Legt ein Forum in [groupId] an und liefert seine Raum-ID.
Future<String?> createForum(
  BuildContext context,
  CommunityInfo community, {
  String? groupId,
  String? groupName,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ForumDialog(
    community: community,
    groupId: groupId ?? community.id,
    groupName: groupName,
  ),
);

class _ForumDialog extends ConsumerStatefulWidget {
  const _ForumDialog({
    required this.community,
    required this.groupId,
    required this.groupName,
  });

  final CommunityInfo community;
  final String groupId;
  final String? groupName;

  @override
  ConsumerState<_ForumDialog> createState() => _ForumDialogState();
}

class _ForumDialogState extends ConsumerState<_ForumDialog> {
  final _name = TextEditingController();
  bool _encrypted = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (_busy || name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(coreProvider)
          .createForum(
            widget.community.id,
            widget.groupId,
            name,
            encrypted: _encrypted,
          );
      if (mounted) Navigator.of(context).pop(id);
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.groupName == null
          ? 'Neues Forum'
          : 'Neues Forum in „${widget.groupName}“',
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Im Forum stehen Beiträge mit Titel, über die alle abstimmen und '
              'die sie kommentieren. Beitreten kann, wer in '
              '„${widget.community.name}“ ist.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('forum-name'),
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Name', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('forum-encrypted'),
              contentPadding: EdgeInsets.zero,
              value: _encrypted,
              onChanged: (value) => setState(() => _encrypted = value),
              title: const Text('Verschlüsselt'),
              subtitle: Text(
                _encrypted
                    ? 'Nur Mitglieder können lesen. Wer später beitritt, sieht '
                          'ältere Beiträge nicht.'
                    : 'Wer später beitritt, sieht auch ältere Beiträge. Der '
                          'Server kann alles mitlesen.',
              ),
            ),
            Text(
              'Verschlüsselung lässt sich später nicht mehr abschalten.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('forum-submit'),
        onPressed: _busy ? null : _submit,
        child: const Text('Anlegen'),
      ),
    ],
  );
}

Future<void> createCategory(
  BuildContext context,
  WidgetRef ref,
  CommunityInfo community,
) => showInputDialog(
  context,
  title: 'Neue Kategorie',
  label: 'Name',
  explanation: 'Eine Kategorie fasst Kanäle unter einer Überschrift zusammen.',
  action: 'Anlegen',
  onSubmit: (name) => ref.read(coreProvider).createCategory(community.id, name),
);

Future<void> inviteToCommunity(
  BuildContext context,
  WidgetRef ref,
  CommunityInfo community,
) => showInputDialog(
  context,
  title: 'In „${community.name}“ einladen',
  label: 'Matrix-ID',
  hint: '@name:server.de',
  action: 'Einladen',
  onSubmit: (userId) async {
    await ref.read(coreProvider).invite(community.id, userId);
    return null;
  },
);

/// Fragt nach und verlässt dann die Community mit allen Kanälen.
Future<void> leaveCommunity(
  BuildContext context,
  WidgetRef ref,
  CommunityInfo community,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final core = ref.read(coreProvider);
  final confirmed = await showConfirmDialog(
    context,
    title: '„${community.name}“ verlassen?',
    text:
        'Du verlässt auch alle Kanäle der Community. Zurück kommst du nur mit '
        'einer neuen Einladung. Direktchats bleiben.',
    action: 'Verlassen',
  );
  if (!confirmed) return;
  try {
    await core.leaveCommunity(community.id);
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
