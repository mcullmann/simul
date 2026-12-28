import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'money.dart';
import 'payment_providers.dart';
import 'qr_view.dart';

/// Zeigt, wie sich eine Anfrage bezahlen lässt. Bezahlt wird in der
/// Banking-App oder beim Anbieter, nie in Simul.
Future<void> showPayDialog(
  BuildContext context, {
  required String roomId,
  required MessageInfo message,
}) => showDialog<void>(
  context: context,
  builder: (_) => _PayDialog(roomId: roomId, message: message),
);

class _PayDialog extends ConsumerStatefulWidget {
  const _PayDialog({required this.roomId, required this.message});

  final String roomId;
  final MessageInfo message;

  @override
  ConsumerState<_PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends ConsumerState<_PayDialog> {
  PayeeTrust? _trust;

  /// Der Nutzer hat bei geänderter Bankverbindung nachgefragt.
  bool _checked = false;
  bool _busy = false;
  String? _note;

  PaymentInfo get _payment => widget.message.payment!;
  String get _name => widget.message.senderName ?? widget.message.sender;

  @override
  void initState() {
    super.initState();
    _loadTrust();
  }

  Future<void> _loadTrust() async {
    // Lässt sich nichts nachsehen, gilt der Empfänger als neu.
    var trust = PayeeTrust.new_;
    try {
      trust = await ref
          .read(coreProvider)
          .payeeTrust(widget.roomId, widget.message.eventId!);
    } on CoreException {
      // Bleibt beim Hinweis für neue Empfänger.
    }
    if (mounted) setState(() => _trust = trust);
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) setState(() => _note = '$label kopiert');
  }

  Future<void> _open(PaymentLinkInfo link) async {
    final opened = await ref.read(linkOpenerProvider)(link.url);
    if (!mounted) return;
    setState(
      () => _note = opened
          ? '${link.provider} wird im Browser geöffnet'
          : 'Link kopiert. Füge ihn im Browser ein.',
    );
  }

  Future<void> _save(String code) async {
    final target = await ref
        .read(fileServiceProvider)
        .pickSaveTarget('Zahlung.png');
    if (target == null) return;
    var note = 'Gespeichert: $target';
    try {
      await File(target).writeAsBytes(await qrPng(code));
    } on FileSystemException {
      note = 'Die Datei kann nicht gespeichert werden';
    }
    if (mounted) setState(() => _note = note);
  }

  Future<void> _markPaid() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(coreProvider)
          .markPaid(widget.roomId, widget.message.eventId!);
      if (mounted) Navigator.pop(context);
    } on CoreException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final trust = _trust;
    final blocked = trust == PayeeTrust.changed && !_checked;
    return AlertDialog(
      title: Text('${euros(_payment.cents)} an $_name'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (trust == PayeeTrust.changed)
                _Banner(
                  key: const Key('payee-changed'),
                  color: skin.danger,
                  icon: Icons.warning_amber,
                  text:
                      'Achtung: $_name hat eine andere Bankverbindung als bei '
                      'deiner letzten Zahlung. Frag am besten kurz persönlich '
                      'oder am Telefon nach, bevor du zahlst.',
                )
              else if (trust == PayeeTrust.new_)
                _Banner(
                  key: const Key('payee-new'),
                  color: skin.textMuted,
                  icon: Icons.info_outline,
                  text:
                      'Deine erste Zahlung an $_name über Simul. Prüfe in der '
                      'Banking-App, ob der Name stimmt.',
                ),
              if (blocked)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('payee-checked'),
                    onPressed: () => setState(() => _checked = true),
                    child: const Text('Ich habe nachgefragt'),
                  ),
                )
              else if (trust != null)
                ..._ways(skin),
              if (_note case final note?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(note, style: TextStyle(color: skin.accent)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('pay-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
        if (!blocked)
          FilledButton(
            key: const Key('mark-paid'),
            onPressed: _busy || trust == null ? null : _markPaid,
            child: const Text('Ich habe bezahlt'),
          ),
      ],
    );
  }

  List<Widget> _ways(SkinTokens skin) {
    final transfer = _payment.transfer;
    final code = transfer?.code;
    return [
      if (code != null) ...[
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: QrView(key: const Key('payment-qr'), data: code),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Mit der Banking-App scannen („GiroCode“ oder „QR-Überweisung“) und '
          'dort freigeben.',
          textAlign: TextAlign.center,
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        Center(
          child: TextButton.icon(
            key: const Key('save-qr'),
            onPressed: () => _save(code),
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('Als Bild speichern'),
          ),
        ),
      ],
      if (transfer != null) ...[
        for (final (id, label, value, copied) in [
          ('name', 'Empfänger', transfer.name, transfer.name),
          ('iban', 'IBAN', transfer.iban, transfer.iban.replaceAll(' ', '')),
          (
            'amount',
            'Betrag',
            euros(_payment.cents),
            euros(_payment.cents).replaceAll(RegExp(r'[ €.]'), ''),
          ),
          if (_payment.purpose.isNotEmpty)
            ('purpose', 'Zweck', _payment.purpose, _payment.purpose),
        ])
          _CopyRow(
            key: Key('copy-$id'),
            label: label,
            value: value,
            onCopy: () => _copy(label, copied),
          ),
      ],
      for (final link in _payment.links)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('open-${link.provider}'),
                  onPressed: () => _open(link),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text('Mit ${link.provider} bezahlen'),
                ),
              ),
              IconButton(
                tooltip: 'Link kopieren',
                onPressed: () => _copy('Link', link.url),
                icon: const Icon(Icons.copy_outlined, size: 18),
              ),
            ],
          ),
        ),
    ];
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(context.skin.controlRadius),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: context.skin.text, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({
    super.key,
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onCopy,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ),
          Expanded(child: Text(value)),
          Icon(Icons.copy_outlined, size: 16, color: context.skin.textMuted),
        ],
      ),
    ),
  );
}
