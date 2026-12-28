import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../letter/letter_card.dart';
import '../letter/letters.dart';
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../watch/watch.dart';
import '../watch/watch_card.dart';
import 'together.dart';

/// Eine gemeinsame Karte im Verlauf: Programm, Brief oder Vorführung.
class TogetherPart extends StatelessWidget {
  const TogetherPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.nameOf,
  });

  final String roomId;
  final MessageInfo message;
  final String Function(String userId) nameOf;

  @override
  Widget build(BuildContext context) {
    final card = message.together!;
    if (isLetter(card.kind) && card.opensMs != null) {
      return LetterPart(roomId: roomId, message: message, nameOf: nameOf);
    }
    if (card.kind == watchKind) {
      return WatchPart(roomId: roomId, message: message, nameOf: nameOf);
    }
    if (programFor(card.kind) case final program?) {
      return ProgramPart(roomId: roomId, message: message, program: program);
    }
    return ChatPanel(
      icon: Icons.extension_outlined,
      title: card.title,
      children: [
        Text(
          'Diese Karte kennt deine Fassung von Simul noch nicht.',
          style: TextStyle(color: context.skin.textMuted),
        ),
      ],
    );
  }
}
