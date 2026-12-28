import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'chat_providers.dart';

/// Sagt, wer gerade schreibt. Nimmt nur dann Platz ein.
class TypingLine extends ConsumerWidget {
  const TypingLine({super.key, required this.roomId, required this.side});

  final String roomId;

  /// Rand links und rechts.
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(membersProvider(roomId)).value ?? const [];
    final names = [
      for (final id in ref.watch(typingProvider(roomId)).value ?? const [])
        members.where((m) => m.userId == id).firstOrNull?.name ?? id,
    ];
    final text = switch (names) {
      [] => null,
      [final one] => '$one schreibt …',
      [final one, final two] => '$one und $two schreiben …',
      _ => 'Mehrere schreiben …',
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 120),
      alignment: Alignment.topCenter,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Container(
              key: const Key('typing'),
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(side + 4, 2, side, 2),
              child: EmojiText(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.skin.textMuted,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
    );
  }
}
