import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'parts.dart';

/// Eine Zeile mit Raute, wie bei Discord.
Widget buildHashChannelTile(BuildContext context, ChannelTileData data) {
  final skin = context.skin;
  final active = data.selected || data.unread > 0;
  return _Surface(
    data: data,
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 9 * skin.gap),
    child: Row(
      children: [
        Icon(
          data.isForum ? Icons.forum_outlined : Icons.tag,
          size: 18,
          color: skin.textMuted.withValues(alpha: data.joined ? 1 : 0.6),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: EmojiText(
            data.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? skin.text : skin.textMuted,
              fontSize: 15,
              fontWeight: data.unread > 0 ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        _Trailing(data: data),
      ],
    ),
  );
}

/// Zwei Zeilen: Name, darunter die letzte Nachricht.
Widget buildDetailChannelTile(BuildContext context, ChannelTileData data) {
  final skin = context.skin;
  return _Surface(
    data: data,
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8 * skin.gap),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: skin.surfaceRaised,
            borderRadius: BorderRadius.circular(skin.roundAvatars ? 19 : 10),
          ),
          child: Icon(
            data.isForum ? Icons.forum_outlined : Icons.tag,
            size: 20,
            color: skin.textMuted,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EmojiText(
                data.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: data.joined ? skin.text : skin.textMuted,
                  fontSize: 15,
                  fontWeight: data.unread > 0
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
              EmojiText(
                data.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _Trailing(data: data),
      ],
    ),
  );
}

/// Antippbare Fläche eines Eintrags mit dem Pflicht-Schlüssel.
class _Surface extends StatelessWidget {
  const _Surface({
    required this.data,
    required this.padding,
    required this.child,
  });

  final ChannelTileData data;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.cardRadius);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: data.selected
            ? skin.accent.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: radius,
        child: MenuArea(
          onMenu: data.onMenu,
          child: InkWell(
            key: Key('channel-${data.id}'),
            borderRadius: radius,
            onTap: data.busy ? null : data.onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Anruf-Zeichen, Zahl der ungelesenen Nachrichten oder „Beitreten“.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.data});

  final ChannelTileData data;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (data.busy) {
      return const SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (!data.joined) {
      return Text(
        'Beitreten',
        key: Key('channel-join-${data.id}'),
        style: TextStyle(
          color: skin.accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (data.hasCall)
          Icon(
            Icons.phone_in_talk,
            key: Key('channel-call-${data.id}'),
            size: 16,
            color: skin.accent,
          ),
        if (data.muted)
          Icon(
            Icons.notifications_off_outlined,
            key: Key('channel-muted-${data.id}'),
            size: 15,
            color: skin.textMuted,
            semanticLabel: 'Stummgeschaltet',
          ),
        if (data.unread > 0) ...[
          const SizedBox(width: 6),
          CountBadge(count: data.unread, quiet: data.muted),
        ],
      ],
    );
  }
}
