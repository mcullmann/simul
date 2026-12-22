import 'package:material_ui/material_ui.dart';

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
        if (data.unread > 0)
          _Badge(count: data.unread)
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
    size: size,
    fallbackIcon: data.isDirect ? Icons.person : Icons.group,
  );
}

class _Name extends StatelessWidget {
  const _Name({required this.data, this.fontSize = 15});

  final ChatTileData data;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text(
    data.name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: context.skin.text,
      fontSize: fontSize,
      fontWeight: data.unread > 0 ? FontWeight.w700 : FontWeight.w500,
    ),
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
            child: Text(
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

class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: skin.accent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: skin.onAccent,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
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
              color: data.unread > 0 ? skin.accent : skin.textMuted,
              fontSize: 12,
            ),
          ),
        if (data.unread > 0) ...[
          const SizedBox(height: 4),
          _Badge(count: data.unread),
        ],
      ],
    );
  }
}
