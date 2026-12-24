import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/login_form.dart';
import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../core/messenger_core.dart';
import '../people/own_profile_dialog.dart';
import 'api.dart';
import 'area_accounts.dart';

/// Unter welchem Konto man in einem Bereich auftritt.
Future<void> showAreaAccount(BuildContext context, SimulPlugin plugin) =>
    showDialog<void>(
      context: context,
      builder: (_) => _AreaAccountDialog(plugin: plugin),
    );

class _AreaAccountDialog extends ConsumerStatefulWidget {
  const _AreaAccountDialog({required this.plugin});

  final SimulPlugin plugin;

  @override
  ConsumerState<_AreaAccountDialog> createState() => _AreaAccountDialogState();
}

class _AreaAccountDialogState extends ConsumerState<_AreaAccountDialog> {
  bool _busy = false;
  String? _error;

  String get _area => widget.plugin.id;

  Future<void> _logout() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konto dieses Bereichs abmelden?'),
        content: const Text(
          'Seine Gespräche verschwinden von diesem Gerät. Verschlüsselte '
          'Nachrichten kannst du später nur mit dem Sicherheitsschlüssel '
          'dieses Kontos wieder lesen. Danach trittst du hier mit deinem '
          'privaten Konto auf.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('area-logout-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Abmelden'),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await logoutArea(ref, _area);
    } on CoreException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final session = ref.watch(sessionProvider).value;
    final main = session?.userId ?? '';
    final own = ref.watch(ownAccountAreasProvider).contains(_area);
    return AlertDialog(
      title: Text('Konto für ${widget.plugin.name}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (own)
                ..._ownAccount(skin)
              else ...[
                Text(
                  'Andere sehen hier $main, dieselbe Adresse wie in deinen '
                  'privaten Chats. Mit einem eigenen Konto erfährt niemand in '
                  'diesem Bereich deine private Adresse.',
                ),
                const SizedBox(height: 8),
                Text(
                  'Das zweite Konto legst du vorher bei einem Homeserver '
                  'an. Was du hier schon begonnen hast, bleibt beim privaten '
                  'Konto und ruht, solange das eigene angemeldet ist.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                LoginForm(
                  homeserver: session?.homeserver ?? '',
                  onSubmit: ref.read(areaAccountProvider(_area).notifier).login,
                ),
              ],
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error, style: TextStyle(color: skin.danger)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig'),
        ),
      ],
    );
  }

  List<Widget> _ownAccount(SkinTokens skin) {
    final account = ref.watch(areaSessionProvider(_area));
    final session = account.value;
    final needsKey =
        session != null &&
        ref.watch(accountRecoveryProvider(_area)).value ==
            RecoveryStatus.needsKey;
    return [
      if (session != null) ...[
        const Text('Andere sehen hier'),
        const SizedBox(height: 4),
        SelectableText(
          session.userId,
          key: const Key('area-address'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ] else if (account.hasError) ...[
        Text(
          'Das Konto lässt sich nicht öffnen: ${account.error}',
          style: TextStyle(color: skin.danger),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('area-account-retry'),
          onPressed: _busy
              ? null
              : () => ref.invalidate(areaAccountProvider(_area)),
          child: const Text('Noch einmal versuchen'),
        ),
      ] else
        const Text('Das Konto startet, solange der Bereich eingeschaltet ist.'),
      const SizedBox(height: 16),
      if (session != null)
        OutlinedButton(
          key: const Key('area-profile'),
          onPressed: _busy
              ? null
              : () => showOwnProfileDialog(context, area: _area),
          child: const Text('Name, Bild und Blockierte'),
        ),
      if (needsKey) ...[
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('area-recovery'),
          onPressed: _busy
              ? null
              : () => showRecoveryDialog(context, ref, area: _area),
          child: const Text('Sicherheitsschlüssel eingeben'),
        ),
      ],
      const SizedBox(height: 8),
      TextButton(
        key: const Key('area-logout'),
        onPressed: _busy ? null : _logout,
        child: const Text('Dieses Konto abmelden'),
      ),
    ];
  }
}
