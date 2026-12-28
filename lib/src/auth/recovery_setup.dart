import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../chat/rich_text.dart' show monospace;
import '../core/messenger_core.dart';
import '../devices/clipboard_sync.dart';
import '../skin/skin.dart';
import 'session_controller.dart';

/// Ob der Hinweis auf den fehlenden Sicherheitsschlüssel weggeschoben ist. Nach
/// dem nächsten Start kommt er wieder.
final recoveryLaterProvider = NotifierProvider<RecoveryLater, bool>(
  RecoveryLater.new,
);

class RecoveryLater extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(sessionProvider);
    return false;
  }

  void set() => state = true;
}

/// Richtet den Sicherheitsschlüssel ein und zeigt ihn genau einmal.
Future<void> showRecoverySetup(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const _RecoverySetup(),
);

class _RecoverySetup extends ConsumerStatefulWidget {
  const _RecoverySetup();

  @override
  ConsumerState<_RecoverySetup> createState() => _RecoverySetupState();
}

class _RecoverySetupState extends ConsumerState<_RecoverySetup> {
  /// Bleibt nur im Speicher, solange das Fenster offen ist.
  String? _key;
  bool _busy = false;
  bool _kept = false;
  String? _note;
  String? _error;

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await ref.read(coreProvider).setUpRecovery();
      if (mounted) setState(() => _key = key);
      ref.invalidate(recoveryStatusProvider);
    } on CoreException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Der Schlüssel geht nicht an andere Geräte, auch wenn die Zwischenablage
  /// sonst abgeglichen wird.
  Future<void> _copy(String key) async {
    final done = await ref.read(clipboardSyncProvider).copyPrivate(key);
    if (!mounted) return;
    setState(
      () => _note = done
          ? 'Kopiert. Füge ihn gleich im Passwort-Manager ein.'
          : 'Kopieren hat nicht geklappt. Schreib ihn bitte ab.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final key = _key;
    final muted = TextStyle(color: skin.textMuted, fontSize: 13);
    return PopScope(
      // Ein Druck auf „Zurück“ soll den Schlüssel nicht verschwinden lassen.
      canPop: !_busy && key == null,
      child: AlertDialog(
        title: Text(
          key == null
              ? 'Sicherheitsschlüssel einrichten'
              : 'Dein Sicherheitsschlüssel',
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (key == null) ...[
                  const Text(
                    'Deine Nachrichten sind verschlüsselt, nur deine Geräte '
                    'können sie lesen. Geht dieses Gerät verloren oder meldest '
                    'du dich ab, brauchst du den Sicherheitsschlüssel, um '
                    'ältere Nachrichten wieder zu lesen.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Simul zeigt ihn genau einmal und speichert ihn nicht. '
                    'Halte einen Passwort-Manager oder Papier bereit.',
                    style: muted,
                  ),
                ] else ...[
                  const Text(
                    'Bewahre ihn sicher auf. Wer ihn und dein Passwort kennt, '
                    'kann deine Nachrichten lesen.',
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: skin.surfaceRaised,
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                    ),
                    child: SelectableText(
                      key,
                      key: const Key('new-recovery-key'),
                      style: monospace(
                        TextStyle(color: skin.text, fontSize: 16, height: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    key: const Key('copy-recovery-key'),
                    onPressed: () => _copy(key),
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('Kopieren'),
                  ),
                  if (_note case final note?) Text(note, style: muted),
                  CheckboxListTile(
                    key: const Key('recovery-kept'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Ich habe ihn sicher aufbewahrt'),
                    value: _kept,
                    onChanged: (value) =>
                        setState(() => _kept = value ?? false),
                  ),
                ],
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      key: const Key('recovery-error'),
                      style: TextStyle(color: skin.danger),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (key == null)
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
          FilledButton(
            key: const Key('recovery-next'),
            onPressed: _busy
                ? null
                : key == null
                ? _create
                : _kept
                ? () => Navigator.pop(context)
                : null,
            child: Text(
              _busy
                  ? 'Wird erstellt'
                  : key == null
                  ? 'Schlüssel erstellen'
                  : 'Fertig',
            ),
          ),
        ],
      ),
    );
  }
}
