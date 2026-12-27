import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../core/messenger_core.dart';
import '../plugin/area_accounts.dart';

/// Fragt nach und meldet ab. Ohne Sicherheitsschlüssel gehen dabei Nachrichten
/// verloren, das soll niemand erst hinterher merken.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final safe =
      ref.read(recoveryStatusProvider).value == RecoveryStatus.complete;
  final confirmed = await showConfirmDialog(
    context,
    title: 'Abmelden?',
    text: safe
        ? 'Simul entfernt alles, was auf diesem Gerät liegt. Um ältere '
              'Nachrichten danach wieder zu lesen, brauchst du den '
              'Sicherheitsschlüssel.'
        : 'Simul entfernt alles, was auf diesem Gerät liegt, auch die '
              'Schlüssel zu deinen Nachrichten. Ohne Sicherheitsschlüssel '
              'kannst du ältere Nachrichten danach nicht mehr lesen.',
    action: 'Abmelden',
  );
  if (confirmed && context.mounted) await logoutEverywhere(ref);
}
