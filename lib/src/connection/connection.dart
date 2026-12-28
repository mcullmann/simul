import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emergency/emergency.dart';
import '../skin/skin.dart';

/// Wie es um die Verbindung des privaten Kontos zum Server steht.
final connectionProvider = StreamProvider<Connection>((ref) {
  final signedIn = ref.watch(sessionProvider.select((s) => s.value != null));
  if (!signedIn) return Stream.value(Connection.connecting);
  return ref.watch(coreProvider).watchConnection();
});

/// Was davon zu zeigen ist. Fällt der Server aus und der Notfall-Betrieb
/// springt ein, sagt dessen eigener Hinweis schon Bescheid.
final connectionTroubleProvider = Provider<Connection?>((ref) {
  final now = ref.watch(connectionProvider).value;
  return switch (now) {
    Connection.signedOut => now,
    Connection.offline when !ref.watch(serverDownProvider) => now,
    _ => null,
  };
});

/// Steht im Chat über dem Eingabefeld, solange nichts hinausgeht.
class ConnectionLine extends ConsumerWidget {
  const ConnectionLine({super.key, required this.side});

  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trouble = ref.watch(connectionTroubleProvider);
    if (trouble == null) return const SizedBox.shrink();
    final skin = context.skin;
    return Padding(
      key: const Key('connection-line'),
      padding: EdgeInsets.fromLTRB(side + 4, 2, side, 4),
      child: Row(
        spacing: 6,
        children: [
          Icon(Icons.cloud_off_outlined, size: 15, color: skin.textMuted),
          Expanded(
            child: Text(
              trouble == Connection.signedOut
                  ? 'Dieses Gerät ist abgemeldet. Nachrichten gehen erst nach '
                        'einer neuen Anmeldung hinaus.'
                  : 'Keine Verbindung. Nachrichten gehen hinaus, sobald sie '
                        'wieder da ist.',
              style: TextStyle(color: skin.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
