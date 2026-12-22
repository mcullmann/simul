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
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('„${community.name}“ verlassen?'),
      content: const Text(
        'Du verlässt auch alle Kanäle der Community. Zurück kommst du nur mit '
        'einer neuen Einladung. Direktchats bleiben.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('confirm-leave'),
          style: FilledButton.styleFrom(
            backgroundColor: context.skin.danger,
            foregroundColor: readableOn(context.skin.danger),
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Verlassen'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await core.leaveCommunity(community.id);
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
