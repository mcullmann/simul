import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'chat_providers.dart';

/// Ein Dialog mit einem Eingabefeld, der [onSubmit] ausführt und Fehler anzeigt.
class _InputDialog extends StatefulWidget {
  const _InputDialog({
    required this.title,
    required this.label,
    required this.action,
    required this.onSubmit,
    this.hint,
    this.explanation,
    this.initial = '',
    this.obscure = false,
  });

  final String title;
  final String label;
  final String action;
  final String? hint;
  final String? explanation;
  final String initial;
  final bool obscure;
  final Future<Object?> Function(String value) onSubmit;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final value = _controller.text.trim();
    if (_busy || value.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.onSubmit(value);
      if (mounted) Navigator.of(context).pop(result ?? true);
    } on CoreException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.explanation != null) ...[
              Text(widget.explanation!),
              const SizedBox(height: 16),
            ],
            TextField(
              key: const Key('dialog-input'),
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              obscureText: widget.obscure,
              decoration: InputDecoration(
                labelText: widget.label,
                hintText: widget.hint,
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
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
          key: const Key('dialog-submit'),
          onPressed: _busy ? null : _submit,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Fragt vor etwas, das sich nicht rückgängig machen lässt.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(text),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('dialog-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: context.skin.danger,
            foregroundColor: readableOn(context.skin.danger),
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Fragt nach einer Eingabe und reicht sie an [onSubmit]. Liefert dessen
/// Ergebnis, oder `null` bei Abbruch.
Future<String?> showInputDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
  required Future<String?> Function(String value) onSubmit,
  String? hint,
  String? explanation,
  String initial = '',
}) async {
  final result = await showDialog<Object>(
    context: context,
    builder: (_) => _InputDialog(
      title: title,
      label: label,
      action: action,
      hint: hint,
      explanation: explanation,
      initial: initial,
      onSubmit: onSubmit,
    ),
  );
  return result is String ? result : null;
}

/// Fragt nach einer Matrix-ID und liefert die Raum-ID des Direktchats.
Future<String?> showNewChatDialog(BuildContext context, WidgetRef ref) =>
    showInputDialog(
      context,
      title: 'Neuer Chat',
      label: 'Matrix-ID',
      hint: '@name:server.de',
      action: 'Chat starten',
      onSubmit: ref.read(coreProvider).startDirectChat,
    );

/// Fragt nach dem Sicherheitsschlüssel des Kontos.
Future<void> showRecoveryDialog(
  BuildContext context,
  WidgetRef ref, {
  String? area,
}) async {
  await showDialog<Object>(
    context: context,
    builder: (_) => _InputDialog(
      title: 'Sicherheitsschlüssel eingeben',
      label: 'Sicherheitsschlüssel',
      explanation:
          'Mit dem Sicherheitsschlüssel deines Kontos kann dieses Gerät '
          'ältere verschlüsselte Nachrichten lesen und gilt als verifiziert. '
          'Der Schlüssel wird nicht gespeichert.',
      obscure: true,
      action: 'Bestätigen',
      onSubmit: (value) async {
        await ref.read(coreProvider).recover(value, area: area);
        ref.invalidate(accountRecoveryProvider(area));
        return null;
      },
    ),
  );
}
