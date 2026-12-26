import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../settings/settings.dart';

/// Der Status eines Kontos. Server melden Änderungen meist nicht von selbst,
/// deshalb fragt Simul alle fünf Minuten nach, solange er zu sehen ist.
final statusProvider = FutureProvider.autoDispose.family<StatusInfo?, String>((
  ref,
  userId,
) async {
  if (ref.watch(sessionProvider).value == null) return null;
  // Beim Rollen durch die Chatliste soll nicht jedes Mal neu gefragt werden.
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 5), () {
    link.close();
    ref.invalidateSelf();
  });
  ref.onDispose(timer.cancel);
  try {
    return await ref.watch(coreProvider).status(userId);
  } on CoreException {
    return null;
  }
});

String statusLine(StatusInfo status) =>
    [status.emoji, status.text].where((s) => s.isNotEmpty).join(' ');

/// Setzt den eigenen Status. Mit [until] nimmt Simul ihn dann wieder weg.
Future<void> changeStatus(
  WidgetRef ref, {
  required String emoji,
  required String text,
  DateTime? until,
}) async {
  await ref.read(coreProvider).setStatus(emoji, text);
  final settings = ref.read(settingsProvider.notifier);
  await settings.change(
    ref
        .read(settingsProvider)
        .copyWith(
          statusUntil: () => until?.millisecondsSinceEpoch,
          timedStatus: statusLine(StatusInfo(emoji: emoji, text: text)),
        ),
  );
  final own = ref.read(sessionProvider).value?.userId;
  if (own != null) ref.invalidate(statusProvider(own));
}

/// Entfernt den eigenen Status, wenn seine Zeit um ist. War Simul da nicht
/// offen, geschieht das beim nächsten Start. Einen Status, den man inzwischen
/// woanders gesetzt hat, lässt Simul stehen.
final statusExpiryProvider = Provider<void>((ref) {
  final own = ref.watch(sessionProvider).value?.userId;
  final until = ref.watch(settingsProvider.select((s) => s.statusUntil));
  if (own == null || until == null) return;
  final core = ref.watch(coreProvider);
  Timer? timer;
  ref.onDispose(() => timer?.cancel());

  Future<void> remove() async {
    try {
      final now = await core.status(own);
      if (!ref.mounted) return;
      if (now != null &&
          statusLine(now) == ref.read(settingsProvider).timedStatus) {
        await core.setStatus('', '');
      }
    } on CoreException {
      // Vermutlich keine Verbindung: später noch einmal.
      if (ref.mounted) timer = Timer(const Duration(minutes: 1), remove);
      return;
    }
    if (!ref.mounted) return;
    ref.invalidate(statusProvider(own));
    await ref
        .read(settingsProvider.notifier)
        .change(ref.read(settingsProvider).copyWith(statusUntil: () => null));
  }

  final left = DateTime.fromMillisecondsSinceEpoch(until)
      .difference(DateTime.now());
  timer = Timer(left.isNegative ? Duration.zero : left, remove);
});
