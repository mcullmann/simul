import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'money.dart';
import 'profile_dialog.dart';

/// Bittet jemanden im Chat um Geld. Fehlen die eigenen Angaben, fragt der
/// Client sie zuerst ab.
Future<void> showRequestDialog(
  BuildContext context,
  WidgetRef ref,
  String roomId, {
  String? to,
  int? cents,
  bool inLedger = false,
}) async {
  final PaymentProfileInfo profile;
  try {
    profile = await ref.read(coreProvider).paymentProfile();
  } on CoreException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
    return;
  }
  if (!context.mounted) return;
  if (profile.iban.isEmpty && profile.links.isEmpty) {
    if (!await showPaymentProfileDialog(context) || !context.mounted) return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _AmountDialog(
      roomId: roomId,
      expense: false,
      to: to,
      cents: cents,
      inLedger: inLedger,
    ),
  );
}

/// Trägt eine Ausgabe in die Gruppenkasse ein.
Future<void> showExpenseDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _AmountDialog(roomId: roomId, expense: true),
    );

class _AmountDialog extends ConsumerStatefulWidget {
  const _AmountDialog({
    required this.roomId,
    required this.expense,
    this.to,
    this.cents,
    this.inLedger = false,
  });

  final String roomId;
  final bool expense;
  final String? to;
  final int? cents;
  final bool inLedger;

  @override
  ConsumerState<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends ConsumerState<_AmountDialog> {
  late final _amount = TextEditingController(
    text: widget.cents == null
        ? ''
        : euros(widget.cents!).replaceAll(RegExp(r'[ €]'), ''),
  );
  late final _purpose = TextEditingController(
    text: widget.inLedger ? 'Gruppenkasse' : '',
  );
  late String? _to = widget.to;

  /// Wer bei einer Ausgabe nicht mitzahlt.
  final _without = <String>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _purpose.dispose();
    super.dispose();
  }

  Future<void> _submit(List<MemberInfo> members) async {
    if (_busy) return;
    final cents = parseEuros(_amount.text);
    final others = members.where((m) => !m.isOwn).toList();
    final to = _to ?? (others.length == 1 ? others.first.userId : null);
    final users = [
      for (final m in members)
        if (!_without.contains(m.userId)) m.userId,
    ];
    final error = switch (null) {
      _ when cents == null => 'Gib einen Betrag ein, zum Beispiel 12,50',
      _ when widget.expense && users.isEmpty => 'Wähle aus, wer mitzahlt',
      _ when !widget.expense && to == null => 'Wähle aus, wer zahlen soll',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final core = ref.read(coreProvider);
    final purpose = _purpose.text.trim();
    try {
      if (widget.expense) {
        await core.addExpense(widget.roomId, cents!, purpose, users);
      } else {
        await core.requestPayment(
          widget.roomId,
          to!,
          cents!,
          purpose,
          inLedger: widget.inLedger,
        );
      }
      if (mounted) Navigator.pop(context);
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
    final loaded = ref.watch(membersProvider(widget.roomId));
    final members = loaded.value ?? const <MemberInfo>[];
    final others = members.where((m) => !m.isOwn).toList();
    return AlertDialog(
      title: Text(widget.expense ? 'Ausgabe eintragen' : 'Geld anfordern'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.expense)
                Text(
                  'Was hast du für alle bezahlt? Der Betrag wird gleich '
                  'aufgeteilt.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('amount-input'),
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
                decoration: const InputDecoration(
                  labelText: 'Betrag',
                  hintText: '0,00',
                  suffixText: '€',
                ),
                onSubmitted: (_) => _submit(members),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('purpose-input'),
                controller: _purpose,
                maxLength: 140,
                decoration: const InputDecoration(
                  labelText: 'Wofür?',
                  counterText: '',
                ),
                onSubmitted: (_) => _submit(members),
              ),
              if (loaded.isLoading) const LinearProgressIndicator(),
              if (loaded.hasError)
                Text(
                  'Die Mitglieder lassen sich nicht laden',
                  style: TextStyle(color: skin.danger),
                ),
              if (widget.expense)
                for (final m in members)
                  CheckboxListTile(
                    key: Key('share-${m.userId}'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(m.isOwn ? '${m.name} (du)' : m.name),
                    value: !_without.contains(m.userId),
                    onChanged: (on) => setState(
                      () => on!
                          ? _without.remove(m.userId)
                          : _without.add(m.userId),
                    ),
                  )
              else if (others.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in others)
                        ChoiceChip(
                          key: Key('to-${m.userId}'),
                          label: Text(m.name),
                          selected: _to == m.userId,
                          onSelected: (_) => setState(() => _to = m.userId),
                        ),
                    ],
                  ),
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
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('amount-submit'),
          onPressed: _busy || loaded.isLoading ? null : () => _submit(members),
          child: Text(widget.expense ? 'Eintragen' : 'Anfordern'),
        ),
      ],
    );
  }
}
