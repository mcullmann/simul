import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';

/// Wer im Raum ist, das eigene Konto zuerst.
final membersProvider = FutureProvider.autoDispose
    .family<List<MemberInfo>, String>((ref, roomId) {
      ref.watch(sessionProvider);
      return ref.watch(coreProvider).roomMembers(roomId);
    });

/// Die Gruppenkasse eines Raums. Liest neu, sobald im Verlauf ein Eintrag
/// dazukommt oder verschwindet.
final ledgerProvider = FutureProvider.autoDispose.family<LedgerInfo, String>((
  ref,
  roomId,
) {
  ref.watch(
    messagesProvider(roomId).select(
      (messages) => messages.value
          ?.where((m) => m.eventId != null && (m.payment?.inLedger ?? false))
          .length,
    ),
  );
  return ref.watch(coreProvider).ledger(roomId);
});

/// Die eigenen Angaben zum Empfangen.
final paymentProfileProvider = FutureProvider.autoDispose<PaymentProfileInfo>((
  ref,
) {
  ref.watch(sessionProvider);
  return ref.watch(coreProvider).paymentProfile();
});

/// Öffnet einen Zahlungslink. Liefert `false`, wenn das hier nicht geht und
/// der Link stattdessen in der Zwischenablage liegt.
typedef LinkOpener = Future<bool> Function(String url);

final linkOpenerProvider = Provider<LinkOpener>((ref) => openPaymentLink);

/// Die Adressen kommen geprüft aus dem Kern (nur PayPal und Wero).
Future<bool> openPaymentLink(String url) async {
  final command = switch (Platform.operatingSystem) {
    'linux' => ('xdg-open', [url]),
    'macos' => ('open', [url]),
    'windows' => ('rundll32', ['url.dll,FileProtocolHandler', url]),
    _ => null,
  };
  if (command != null) {
    try {
      final result = await Process.run(command.$1, command.$2);
      if (result.exitCode == 0) return true;
    } on ProcessException {
      // Kein Programm zum Öffnen: Der Link kommt in die Zwischenablage.
    }
  }
  await Clipboard.setData(ClipboardData(text: url));
  return false;
}
