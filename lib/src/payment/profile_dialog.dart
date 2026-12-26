import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'payment_providers.dart';

/// Fragt die eigenen Angaben zum Empfangen ab. `true`: gespeichert.
Future<bool> showPaymentProfileDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _ProfileDialog(),
    ) ??
    false;

class _ProfileDialog extends ConsumerStatefulWidget {
  const _ProfileDialog();

  @override
  ConsumerState<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends ConsumerState<_ProfileDialog> {
  final _name = TextEditingController();
  final _iban = TextEditingController();
  final _paypal = TextEditingController();
  final _wero = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _iban, _paypal, _wero]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await ref.read(coreProvider).paymentProfile();
      if (!mounted) return;
      _name.text = profile.name;
      _iban.text = profile.iban;
      for (final link in profile.links) {
        (link.contains('weropay') ? _wero : _paypal).text = link;
      }
    } on CoreException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .setPaymentProfile(
            PaymentProfileInfo(
              name: _name.text,
              iban: _iban.text,
              links: [
                for (final c in [_paypal, _wero])
                  if (c.text.trim().isNotEmpty) c.text.trim(),
              ],
            ),
          );
      ref.invalidate(paymentProfileProvider);
      if (mounted) Navigator.pop(context, true);
    } on CoreException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    Widget field(
      String key,
      TextEditingController controller,
      String label, [
      String? hint,
    ]) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        key: Key(key),
        controller: controller,
        // Beim Speichern bleibt das Feld offen, sonst ginge nach einem
        // Tippfehler der Fokus verloren.
        enabled: !_loading,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );

    return AlertDialog(
      title: const Text('Womit willst du Geld bekommen?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Fülle nur aus, was du nutzen willst. Die Angaben bleiben '
                'verschlüsselt auf diesem Gerät und gehen nur an Leute, die du '
                'um Geld bittest. In Gruppen können alle im Chat sie lesen.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              field('profile-name', _name, 'Kontoinhaber'),
              field('profile-iban', _iban, 'IBAN', 'DE00 0000 …'),
              field(
                'profile-paypal',
                _paypal,
                'PayPal.Me-Link',
                'paypal.me/deinname',
              ),
              field(
                'profile-wero',
                _wero,
                'Wero-Link',
                'https://share.weropay.eu/…',
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error, style: TextStyle(color: skin.danger)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('profile-save'),
          onPressed: _loading || _busy ? null : _save,
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
