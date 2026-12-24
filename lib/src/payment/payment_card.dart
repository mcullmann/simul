import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import 'money.dart';

/// Eine Zahlung im Verlauf: Anfrage, Bestätigung oder Ausgabe.
class PaymentPart extends ConsumerWidget {
  const PaymentPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.foreground,
    required this.onPay,
    required this.onConfirm,
    required this.onLedger,
  });

  final String roomId;
  final MessageInfo message;
  final Color foreground;
  final VoidCallback onPay;
  final VoidCallback onConfirm;
  final VoidCallback onLedger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payment = message.payment!;
    final muted = foreground.withValues(alpha: 0.75);
    final me = ref.watch(sessionProvider).value?.userId;
    final members = ref.watch(membersProvider(roomId)).value ?? const [];
    final group = members.length > 2;
    String name(String? userId) => userId == me
        ? 'dich'
        : members.where((m) => m.userId == userId).firstOrNull?.name ??
              userId ??
              '';
    final amount = euros(payment.cents);

    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, style: TextStyle(color: foreground)),
          ),
        ],
      ),
    );

    switch (payment.kind) {
      case PaymentKind.paid:
        return line(Icons.check, '$amount als bezahlt gemeldet');
      case PaymentKind.received:
        return line(
          Icons.done_all,
          group && payment.peer != me
              ? '$amount von ${name(payment.peer)} erhalten'
              : '$amount erhalten',
        );
      case PaymentKind.request || PaymentKind.expense:
        break;
    }

    final request = payment.kind == PaymentKind.request;
    final open = payment.state != PaymentState.received;
    final payer = request && payment.peer == me && !message.isOwn;
    final button = switch (payment) {
      _ when message.eventId == null => null,
      _ when !request => (
        const Key('open-ledger-card'),
        'Gruppenkasse öffnen',
        onLedger,
      ),
      _ when payer && payment.state == PaymentState.open => (
        const Key('pay-button'),
        'Bezahlen',
        onPay,
      ),
      _ when message.isOwn && open => (
        const Key('confirm-payment'),
        'Geld ist da',
        onConfirm,
      ),
      _ => null,
    };
    final title = !request
        ? 'Für die Gruppe ausgelegt'
        : payer
        ? 'Bittet dich um'
        : group || message.isOwn
        ? 'Anfrage an ${name(payment.peer)}'
        : 'Zahlungsanfrage';

    return Padding(
      key: Key('payment-${message.id}'),
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                request ? Icons.payments_outlined : Icons.savings_outlined,
                size: 16,
                color: muted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            amount,
            style: TextStyle(
              color: foreground,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (payment.purpose.isNotEmpty)
            Text(
              payment.purpose,
              style: TextStyle(color: foreground, fontSize: 15),
            ),
          if (!request)
            Text(
              'Geteilt durch ${payment.shares.length}',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          if (request && payment.state != PaymentState.open)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: line(
                payment.state == PaymentState.paid
                    ? Icons.check
                    : Icons.done_all,
                payment.state == PaymentState.paid
                    ? 'Als bezahlt gemeldet'
                    : 'Erhalten',
              ),
            ),
          if (button != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                key: button.$1,
                style: OutlinedButton.styleFrom(
                  foregroundColor: foreground,
                  side: BorderSide(color: foreground.withValues(alpha: 0.5)),
                ),
                onPressed: button.$3,
                child: Text(button.$2),
              ),
            ),
        ],
      ),
    );
  }
}
