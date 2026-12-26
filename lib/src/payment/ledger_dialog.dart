import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/area_accounts.dart';
import '../auth/session_controller.dart';
import '../chat/format.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'amount_dialog.dart';
import 'money.dart';
import 'payment_providers.dart';

/// Zeigt die Gruppenkasse eines Chats.
Future<void> showLedgerDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _LedgerDialog(roomId: roomId),
    );

class _LedgerDialog extends ConsumerStatefulWidget {
  const _LedgerDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_LedgerDialog> createState() => _LedgerDialogState();
}

class _LedgerDialogState extends ConsumerState<_LedgerDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _settled(LedgerTransferInfo transfer, String name) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Geld bekommen?'),
        content: Text(
          'Trägt ein, dass $name dir ${euros(transfer.cents)} gegeben hat.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('settle-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ja, bekommen'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .settleDebt(widget.roomId, transfer.from, transfer.cents);
    } on CoreException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ledger = ref.watch(ledgerProvider(widget.roomId));
    return AlertDialog(
      title: const Text('Gruppenkasse'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: switch (ledger) {
            AsyncValue(:final value?) => _content(skin, value),
            AsyncValue(:final error?) => Text(
              '$error',
              style: TextStyle(color: skin.danger),
            ),
            _ => const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(),
                SizedBox(height: 12),
                Text(
                  'Der Verlauf wird durchgesehen. Beim ersten Mal kann das in '
                  'langen Chats etwas dauern.',
                ),
              ],
            ),
          },
        ),
      ),
      actions: [
        TextButton(
          key: const Key('ledger-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
        FilledButton.icon(
          key: const Key('add-expense'),
          onPressed: ledger.hasValue
              ? () => showExpenseDialog(context, widget.roomId)
              : null,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Ausgabe eintragen'),
        ),
      ],
    );
  }

  Widget _content(SkinTokens skin, LedgerInfo ledger) {
    final me = ref.watch(ownIdProvider(widget.roomId));
    final names = {
      for (final p in ledger.people) p.userId: p.name,
      for (final m
          in ref.watch(membersProvider(widget.roomId)).value ??
              const <MemberInfo>[])
        m.userId: m.name,
    };
    String name(String? id) => id == me ? 'Du' : names[id] ?? id ?? '';

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: skin.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error case final error?)
          Text(error, style: TextStyle(color: skin.danger)),
        if (ledger.unreadable > 0)
          Text(
            key: const Key('ledger-incomplete'),
            'Vorsicht: ${ledger.unreadable} Nachrichten sind auf diesem Gerät '
            'nicht lesbar. Der Stand kann unvollständig sein.',
            style: TextStyle(color: skin.danger, fontSize: 13),
          ),
        if (ledger.entries.isEmpty)
          Text(
            'Noch leer. Trag ein, was du für alle bezahlt hast. Simul rechnet '
            'aus, wer wem etwas schuldet.',
            style: TextStyle(color: skin.textMuted),
          )
        else ...[
          for (final person in ledger.people)
            Padding(
              key: Key('person-${person.userId}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  NameAvatar(name: person.name, size: 30),
                  const SizedBox(width: 10),
                  Expanded(child: Text(name(person.userId))),
                  Text(
                    person.cents > 0
                        ? '+${euros(person.cents.toInt())}'
                        : euros(person.cents.toInt()),
                    style: TextStyle(
                      color: switch (person.cents) {
                        > 0 => skin.accent,
                        < 0 => skin.danger,
                        _ => skin.textMuted,
                      },
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          heading('AUSGLEICH'),
          if (ledger.transfers.isEmpty)
            const Text('Alles ausgeglichen')
          else
            for (final t in ledger.transfers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.from == me
                          ? 'Du schuldest ${name(t.to)} ${euros(t.cents)}'
                          : t.to == me
                          ? '${name(t.from)} schuldet dir ${euros(t.cents)}'
                          : '${name(t.from)} schuldet ${name(t.to)} '
                                '${euros(t.cents)}',
                    ),
                    if (t.to == me)
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            key: Key('ask-${t.from}'),
                            onPressed: _busy
                                ? null
                                : () => showRequestDialog(
                                    context,
                                    ref,
                                    widget.roomId,
                                    to: t.from,
                                    cents: t.cents,
                                    inLedger: true,
                                  ),
                            child: const Text('Anfordern'),
                          ),
                          TextButton(
                            key: Key('settled-${t.from}'),
                            onPressed: _busy
                                ? null
                                : () => _settled(t, name(t.from)),
                            child: const Text('Schon bekommen'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          heading('EINTRÄGE'),
          for (final e in ledger.entries)
            InkWell(
              key: Key('entry-${e.eventId}'),
              onTap: () {
                Navigator.pop(context);
                context.go(
                  '/room/${Uri.encodeComponent(widget.roomId)}'
                  '?event=${Uri.encodeQueryComponent(e.eventId)}',
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.kind == PaymentKind.expense
                                ? (e.purpose.isEmpty ? 'Ausgabe' : e.purpose)
                                : 'Zahlung von ${name(e.peer)}',
                          ),
                          Text(
                            '${name(e.sender)} · ${dayLabel(e.timestampMs)}'
                            '${e.kind == PaymentKind.expense ? ' · geteilt durch ${e.shares.length}' : ''}',
                            style: TextStyle(
                              color: skin.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(euros(e.cents)),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
