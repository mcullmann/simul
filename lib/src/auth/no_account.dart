import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../payment/payment_providers.dart' show linkOpenerProvider;
import '../skin/skin.dart';

const registerLink = 'https://account.matrix.org/register';

/// Erklärt, woher ein Konto kommt.
Future<void> showNoAccountDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _NoAccount());

class _NoAccount extends ConsumerStatefulWidget {
  const _NoAccount();

  @override
  ConsumerState<_NoAccount> createState() => _NoAccountState();
}

class _NoAccountState extends ConsumerState<_NoAccount> {
  bool _copied = false;

  Future<void> _open() async {
    final opened = await ref.read(linkOpenerProvider)(registerLink);
    if (mounted) setState(() => _copied = !opened);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Noch kein Konto?'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Simul nutzt Matrix, ein offenes Netz aus vielen Servern. Dein '
              'Konto liegt bei einem davon, schreiben kannst du mit allen.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Ein Konto bei matrix.org legst du im Browser an. Wähle dort '
              'einen Benutzernamen und ein Passwort, denn damit meldest du '
              'dich hier an.',
            ),
            const SizedBox(height: 12),
            Text(
              _copied
                  ? 'Der Browser ließ sich nicht öffnen. Der Link liegt in '
                        'der Zwischenablage.'
                  : 'Konten ohne Passwort, etwa über Google oder Apple, '
                        'gehen in Simul noch nicht.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Schließen'),
      ),
      FilledButton(
        key: const Key('register-link'),
        onPressed: _open,
        child: const Text('Zu matrix.org'),
      ),
    ],
  );
}
