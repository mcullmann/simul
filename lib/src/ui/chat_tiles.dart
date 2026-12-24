import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'parts.dart';

/// Zwei Zeilen mit Profilbild: Name, darunter die letzte Nachricht.
Widget buildStandardChatTile(BuildContext context, ChatTileData data) {
  final skin = context.skin;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: _Surface(
      data: data,
      color: data.selected
          ? skin.accent.withValues(alpha: 0.12)
          : Colors.transparent,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10 * skin.gap),
      child: Row(
        children: [
          _Avatar(data: data, size: 44),
          const SizedBox(width: 12),
          Expanded(child: _TwoLines(data: data)),
          const SizedBox(width: 8),
          _Trailing(data: data),
        ],
      ),
    ),
  );
}

/// Eine Zeile mit kleinem Profilbild, für lange Listen.
Widget buildCompactChatTile(BuildContext context, ChatTileData data) {
  final skin = context.skin;
  return _Surface(
    data: data,
    color: data.selected
        ? skin.accent.withValues(alpha: 0.14)
        : Colors.transparent,
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7 * skin.gap),
    child: Row(
      children: [
        _Avatar(data: data, size: 26),
        const SizedBox(width: 10),
        Expanded(child: _Name(data: data, fontSize: 14)),
        _StateMark(data: data),
        if (data.hasCall) ...[_CallMark(data: data), const SizedBox(width: 6)],
        _Marks(data: data),
        if (_hasBadge(data))
          _Unread(data: data)
        else if (data.when case final time?)
          Text(time, style: TextStyle(color: skin.textMuted, fontSize: 11)),
      ],
    ),
  );
}

/// Jeder Chat als eigene Karte mit Rand.
Widget buildCardChatTile(BuildContext context, ChatTileData data) {
  final skin = context.skin;
  return Padding(
    padding: EdgeInsets.symmetric(vertical: 4 * skin.gap, horizontal: 4),
    child: _Surface(
      data: data,
      color: data.selected
          ? skin.accent.withValues(alpha: 0.12)
          : skin.background,
      border: Border.all(
        color: data.selected ? skin.accent : skin.divider,
        width: data.selected ? 1.5 : 1,
      ),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 14 * skin.gap),
      child: Row(
        children: [
          _Avatar(data: data, size: 48),
          const SizedBox(width: 14),
          Expanded(child: _TwoLines(data: data)),
          const SizedBox(width: 8),
          _Trailing(data: data),
        ],
      ),
    ),
  );
}

/// Antippbare Fläche eines Eintrags mit dem Pflicht-Schlüssel.
class _Surface extends StatelessWidget {
  const _Surface({
    required this.data,
    required this.color,
    required this.padding,
    required this.child,
    this.border,
  });

  final ChatTileData data;
  final Color color;
  final EdgeInsets padding;
  final Widget child;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.skin.cardRadius);
    return Material(
      color: color,
      borderRadius: radius,
      child: MenuArea(
        onMenu: data.onMenu,
        child: InkWell(
          key: Key('room-${data.id}'),
          borderRadius: radius,
          onTap: data.onTap,
          child: Ink(
            decoration: BoxDecoration(border: border, borderRadius: radius),
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.data, required this.size});

  final ChatTileData data;
  final double size;

  @override
  Widget build(BuildContext context) => NameAvatar(
    name: data.name,
    picture: data.picture,
    size: size,
    fallbackIcon: data.isDirect ? Icons.person : Icons.group,
  );
}

class _Name extends StatelessWidget {
  const _Name({required this.data, this.fontSize = 15});

  final ChatTileData data;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: EmojiText(
          data.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.skin.text,
            fontSize: fontSize,
            fontWeight: _hasBadge(data) ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
      if (data.status case final status?)
        Padding(
          padding: const EdgeInsets.only(left: 5),
          child: Tooltip(
            message: status.text,
            child: EmojiText(
              // Ohne Emoji steht ein Zeichen dafür, dass es einen Status gibt.
              status.emoji.isEmpty ? '💬' : status.emoji,
              key: Key('room-status-${data.id}'),
              style: TextStyle(fontSize: fontSize - 2),
            ),
          ),
        ),
    ],
  );
}

class _TwoLines extends StatelessWidget {
  const _TwoLines({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Name(data: data),
      const SizedBox(height: 2),
      Row(
        children: [
          _StateMark(data: data),
          Expanded(
            child: EmojiText(
              data.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: data.unread > 0
                    ? context.skin.text
                    : context.skin.textMuted,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Uhr oder Warnzeichen, solange die letzte eigene Nachricht nicht raus ist.
class _StateMark extends StatelessWidget {
  const _StateMark({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (icon, color, label) = switch (data.state) {
      TileState.none => (null, null, null),
      TileState.sending => (Icons.schedule, skin.textMuted, 'Wird gesendet'),
      TileState.failed => (Icons.error_outline, skin.danger, 'Nicht gesendet'),
    };
    if (icon == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Icon(
        icon,
        key: data.state == TileState.failed
            ? Key('room-failed-${data.id}')
            : null,
        size: 14,
        color: color,
        semanticLabel: label,
      ),
    );
  }
}

class _CallMark extends StatelessWidget {
  const _CallMark({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.phone_in_talk,
    key: Key('room-call-${data.id}'),
    size: 16,
    color: context.skin.accent,
  );
}

/// Rechte Spalte: Anruf-Zeichen, Zeit, Zahl der ungelesenen Nachrichten.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (data.hasCall) _CallMark(data: data),
        if (data.when case final time?)
          Text(
            time,
            style: TextStyle(
              color: _hasBadge(data) && !data.muted
                  ? skin.accent
                  : skin.textMuted,
              fontSize: 12,
            ),
          ),
        if (_hasBadge(data) || data.muted || data.favourite) ...[
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Marks(data: data),
              if (_hasBadge(data)) _Unread(data: data),
            ],
          ),
        ],
      ],
    );
  }
}

bool _hasBadge(ChatTileData data) => data.unread > 0 || data.markedUnread;

/// Zahl der ungelesenen Nachrichten, bei einem nur vorgemerkten Chat ein Punkt.
class _Unread extends StatelessWidget {
  const _Unread({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) {
    if (data.unread > 0) {
      return CountBadge(count: data.unread, quiet: data.muted);
    }
    return Semantics(
      label: 'Als ungelesen vorgemerkt',
      child: Container(
        key: Key('room-unread-${data.id}'),
        width: 12,
        height: 12,
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: context.skin.accent,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Zeichen für stumm und Favorit.
class _Marks extends StatelessWidget {
  const _Marks({required this.data});

  final ChatTileData data;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (show, name, icon, label) in [
        (
          data.muted,
          'muted',
          Icons.notifications_off_outlined,
          'Stummgeschaltet',
        ),
        (data.favourite, 'favourite', Icons.star_rounded, 'Favorit'),
      ])
        if (show)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(
              icon,
              key: Key('room-$name-${data.id}'),
              size: 15,
              color: context.skin.textMuted,
              semanticLabel: label,
            ),
          ),
    ],
  );
}
