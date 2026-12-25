import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';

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

/// Öffnet einen Link im Browser. Liefert `false`, wenn das hier nicht geht und
/// der Link stattdessen in der Zwischenablage liegt.
typedef LinkOpener = Future<bool> Function(String url);

final linkOpenerProvider = Provider<LinkOpener>((ref) => openLink);

/// Die Adressen kommen geprüft aus dem Kern: nur PayPal und Wero, in Foren
/// alles, was mit http oder https beginnt.
Future<bool> openLink(String url) async {
  final command = switch (Platform.operatingSystem) {
    'linux' => ('xdg-open', [url]),
    'macos' => ('open', [url]),
    'windows' => ('rundll32', ['url.dll,FileProtocolHandler', url]),
    _ => null,
  };
  if (command == null) {
    try {
      final uri = Uri.parse(url);
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } on PlatformException {
      // Kein Browser da: Der Link kommt in die Zwischenablage.
    }
  } else {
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
