import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'parts.dart';

/// Sprechblasen: eigene Nachrichten rechts in der Akzentfarbe, fremde links.
Widget buildBubbleFrame(BuildContext context, MessageFrameData data) {
  final skin = context.skin;
  final own = data.own;
  final foreground = data.bare
      ? skin.text
      : own
      ? skin.onBubbleOwn
      : skin.onBubbleOther;
  final big = Radius.circular(skin.bubbleRadius);
  final small = Radius.circular(skin.bubbleRadius.clamp(0, 6));
  final radius = BorderRadius.only(
    topLeft: !own && data.joinsPrevious ? small : big,
    bottomLeft: !own && data.joinsNext ? small : big,
    topRight: own && data.joinsPrevious ? small : big,
    bottomRight: own && data.joinsNext ? small : big,
  );
  final bubble = GestureDetector(
    behavior: HitTestBehavior.opaque,
    onLongPressStart: (d) => data.onMenu(d.globalPosition),
    onSecondaryTapUp: (d) => data.onMenu(d.globalPosition),
    child: Container(
      key: Key('bubble-${data.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: data.bare
            ? null
            : own
            ? skin.bubbleOwn
            : skin.bubbleOther,
        borderRadius: radius,
      ),
      child: data.content(
        foreground: foreground,
        padding: EdgeInsets.fromLTRB(12, 8 * skin.gap, 12, 7 * skin.gap),
        header: data.showSender
            ? _SenderName(
                name: data.senderName,
                color: own ? foreground : skin.accent,
              )
            : null,
      ),
    ),
  );
  return Padding(
    padding: EdgeInsets.only(top: (data.joinsPrevious ? 2 : 8) * skin.gap),
    child: Column(
      crossAxisAlignment: own
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: own
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (data.showAvatar)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: data.joinsNext
                    ? const SizedBox(width: 28)
                    : NameAvatar(
                        name: data.senderName,
                        picture: data.senderPicture,
                        size: 28,
                      ),
              ),
            if (own) data.actions,
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: bubble,
              ),
            ),
            if (!own) data.actions,
          ],
        ),
        if (data.reactions.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 4, left: data.showAvatar ? 36 : 0),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: own ? WrapAlignment.end : WrapAlignment.start,
              children: data.reactions,
            ),
          ),
      ],
    ),
  );
}

/// Flache Zeilen wie in einem Arbeits-Chat: alles linksbündig, Profilbild
/// und Name am Anfang jedes Blocks, kein farbiger Hintergrund.
Widget buildFlatFrame(BuildContext context, MessageFrameData data) {
  final skin = context.skin;
  const avatar = 34.0;
  final first = !data.joinsPrevious;
  return Padding(
    padding: EdgeInsets.only(top: (first ? 10 : 0) * skin.gap),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) => data.onMenu(d.globalPosition),
      onSecondaryTapUp: (d) => data.onMenu(d.globalPosition),
      child: Row(
        key: Key('bubble-${data.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 10),
            child: first
                ? NameAvatar(
                    name: data.senderName,
                    picture: data.senderPicture,
                    size: avatar,
                  )
                : const SizedBox(width: avatar),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                data.content(
                  foreground: skin.text,
                  padding: EdgeInsets.symmetric(vertical: 2 * skin.gap),
                  header: first
                      ? _SenderName(
                          name: data.senderName,
                          color: data.own
                              ? skin.accent
                              : skin.nameOther ?? skin.text,
                        )
                      : null,
                ),
                if (data.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: data.reactions,
                    ),
                  ),
              ],
            ),
          ),
          data.actions,
        ],
      ),
    ),
  );
}

class _SenderName extends StatelessWidget {
  const _SenderName({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: EmojiText(
      name,
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
}
