import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../settings/settings.dart';

/// Text, den andere eigene Geräte schicken, durchgezählt: Kommt derselbe Text
/// zweimal, zählt er auch zweimal. Nur wenn die Funktion hier
/// eingeschaltet ist, nimmt der Kern etwas an.
final clipboardItemsProvider = StreamProvider<(int, ClipboardItemInfo)>((
  ref,
) async* {
  final session = ref.watch(sessionProvider).value;
  final enabled = ref.watch(settingsProvider.select((s) => s.shareClipboard));
  if (session == null) return;
  final core = ref.watch(coreProvider);
  try {
    await core.acceptClipboard(enabled);
  } on CoreException {
    // Zwischendurch abgemeldet: Dann gibt es nichts anzunehmen.
    return;
  }
  if (!enabled) return;
  var count = 0;
  await for (final item in core.watchClipboard()) {
    yield (count++, item);
  }
});

/// Schickt den Text der Zwischenablage an die anderen eigenen Geräte und sagt,
/// wo er angekommen ist.
Future<void> sendClipboard(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final core = ref.read(coreProvider);
  void show(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  final data = await Clipboard.getData(Clipboard.kTextPlain);
  show('Zwischenablage wird gesendet …');
  try {
    final reached = await core.shareClipboard(data?.text ?? '');
    show(
      reached.isEmpty
          ? 'Kein Gerät hat geantwortet. Ist Simul dort offen und die '
                'Zwischenablage eingeschaltet?'
          : 'Zwischenablage übertragen an ${reached.join(', ')}',
    );
  } on CoreException catch (e) {
    show(e.message);
  }
}

/// Legt eintreffenden Text in die Zwischenablage und meldet es.
class ClipboardHost extends ConsumerWidget {
  const ClipboardHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(clipboardItemsProvider, (_, next) {
      if (next.isLoading || !next.hasValue) return;
      final (_, item) = next.requireValue;
      unawaited(Clipboard.setData(ClipboardData(text: item.text)));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Zwischenablage von ${item.deviceName} übernommen'),
          ),
        );
    });
    return child;
  }
}
