import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../plugin/kit/kit.dart';
import '../plugin/host.dart' show readMap;
import '../skin/skin.dart';
import '../together/together.dart';
import 'watch.dart';
import 'watch_page.dart';

/// Eine Vorführung im Verlauf: was läuft, wer da ist, und der Weg hinein.
class WatchPart extends ConsumerWidget {
  const WatchPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.nameOf,
  });

  final String roomId;
  final MessageInfo message;
  final String Function(String userId) nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final info = message.together!;
    final eventId = message.eventId;
    final card = eventId == null ? null : (roomId: roomId, eventId: eventId);
    final data = readMap(info.data);
    final moves = card == null ? null : ref.watch(movesProvider(card)).value;
    final state = WatchState.read(data, programMoves(moves));
    final video = state.items.any((i) => i.video);
    final names = state.here.keys.map(nameOf);
    final muted = TextStyle(color: skin.textMuted, height: 1.35);
    return ChatPanel(
      icon: video ? Icons.live_tv_outlined : Icons.headphones_outlined,
      title: info.title,
      children: [
        if (state.items.length > 1)
          Text('${state.items.length} Stücke', style: muted),
        if (state.items.any((i) => i.eventId == null))
          Text('Jeder braucht die Datei auf dem eigenen Gerät.', style: muted),
        EmojiText(
          names.isEmpty ? 'Gerade ist niemand da' : 'Da: ${names.join(', ')}',
          key: Key('watch-here-${message.id}'),
          style: TextStyle(color: skin.text),
        ),
        FilledButton(
          key: Key('watch-open-${message.id}'),
          onPressed: card == null || state.items.isEmpty
              ? null
              : () => openPage<void>(
                  context,
                  WatchPage(card: card, title: info.title, data: data),
                ),
          child: Text(video ? 'Mitschauen' : 'Mithören'),
        ),
      ],
    );
  }
}
