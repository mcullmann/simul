import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meeting_time.dart';
import '../meeting/meetings.dart';
import '../plugin/host.dart' show CardPicture, localName, privateArea;
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../together/together.dart';
import 'letters.dart';

/// Was die Leseseite über einen Brief wissen muss.
class LetterView {
  const LetterView({
    required this.card,
    required this.kind,
    required this.title,
    required this.sender,
    required this.sent,
    required this.opens,
  });

  final CardRef card;
  final String kind;
  final String title;
  final String sender;
  final DateTime sent;
  final DateTime opens;
}

/// Ein geöffneter Brief oder alles, was in einer Zeitkapsel lag.
class LetterPage extends ConsumerWidget {
  const LetterPage(this.letter, {super.key});

  final LetterView letter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final now = ref.watch(nowProvider);
    final capsule = letter.kind == capsuleKind;
    final card = ref.watch(cardProvider(letter.card)).value;
    final members = {
      for (final m
          in ref.watch(membersProvider(letter.card.roomId)).value ??
              const <MemberInfo>[])
        m.userId: m.name,
    };
    String nameOf(String user) => members[user] ?? localName(user);
    final moves = !capsule
        ? const <MoveInfo>[]
        : ref.watch(capsuleProvider(letter.card)).value?.moves ??
              const <MoveInfo>[];
    final texts = [
      (letter.sender, letter.sent, LetterText.parse(card?.data)),
      for (final move in moves)
        (move.sender, timeFrom(move.atMs), LetterText.parse(move.data)),
    ].where((t) => !t.$3.isEmpty).toList();
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(
        title: EmojiText(
          capsule ? letter.title : 'Brief von ${nameOf(letter.sender)}',
        ),
      ),
      body: PageList(
        children: [
          if (capsule)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                'Geschlossen am ${longDay(letter.sent, now)}, '
                'offen seit ${longDay(letter.opens, now)}',
                style: TextStyle(color: skin.textMuted),
              ),
            ),
          if (card != null && texts.isEmpty)
            Text(
              'Hier hat niemand etwas hineingelegt.',
              style: TextStyle(color: skin.textMuted),
            ),
          for (final (sender, written, text) in texts)
            Panel(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    capsule
                        ? '${nameOf(sender)}, ${longDay(written, now)}'
                        : 'Geschrieben am ${longDay(written, now)}',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                  if (text.text.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SelectionArea(
                      child: EmojiText(
                        text.text,
                        style: TextStyle(
                          color: skin.text,
                          fontSize: 17,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                  for (final picture in text.pictures)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: _Picture(picture),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.picture);

  final CardImageInfo picture;

  @override
  Widget build(BuildContext context) {
    final (width, height) = (picture.width, picture.height);
    final ratio = width == null || height == null
        ? 4 / 3
        : (width / height).clamp(.5, 3.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(context.skin.controlRadius),
      child: AspectRatio(
        aspectRatio: ratio,
        child: CardPicture(area: privateArea, source: picture.source),
      ),
    );
  }
}
