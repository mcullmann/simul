import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'parts.dart';

/// Breite der senkrechten Leiste samt Trennlinie.
const communityColumnWidth = 69.0;

/// Senkrechte Leiste am Rand, wie die Serverleiste bei Discord.
Widget buildColumnCommunityBar(BuildContext context, CommunityBarData data) {
  final skin = context.skin;
  final bar = Material(
    color: Color.alphaBlend(skin.text.withValues(alpha: 0.04), skin.surface),
    child: SafeArea(
      child: SizedBox(
        width: communityColumnWidth - 1,
        child: ListView(
          padding: EdgeInsets.symmetric(vertical: 12 * skin.gap),
          children: [
            _ColumnItem(item: data.home, side: data.side),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Divider(height: 1, color: skin.divider),
            ),
            for (final item in data.communities)
              _ColumnItem(item: item, side: data.side),
            Center(child: _AddButton(onTap: data.onAdd)),
          ],
        ),
      ),
    ),
  );
  final divider = VerticalDivider(width: 1, color: skin.divider);
  final child = Expanded(child: data.child);
  return Row(
    children: data.side == ListSide.left
        ? [bar, divider, child]
        : [child, divider, bar],
  );
}

/// Waagerechte Leiste über der Liste, spart Breite.
Widget buildTabsCommunityBar(BuildContext context, CommunityBarData data) {
  final skin = context.skin;
  return Material(
    color: skin.surface,
    child: Column(
      children: [
        SafeArea(
          bottom: false,
          child: SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              children: [
                for (final item in [data.home, ...data.communities])
                  _TabItem(item: item),
                _AddButton(onTap: data.onAdd, size: 40),
              ],
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: data.child,
          ),
        ),
      ],
    ),
  );
}

Key _itemKey(CommunityBarItem item) => Key('community-${item.id ?? 'home'}');

/// Für Vorlesehilfen: Name und was dort los ist.
String _spoken(CommunityBarItem item) => [
  item.name,
  if (item.isInvite) 'Einladung',
  if (item.unread > 0) '${item.unread} ungelesen',
  if (item.hasCall) 'Anruf läuft',
].join(', ');

class _ColumnItem extends StatelessWidget {
  const _ColumnItem({required this.item, required this.side});

  final CommunityBarItem item;
  final ListSide side;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Tooltip(
      message: item.name,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: item.selected,
        label: _spoken(item),
        excludeSemantics: true,
        child: InkWell(
          key: _itemKey(item),
          onTap: item.onTap,
          child: SizedBox(
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: side == ListSide.left
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 4,
                    height: item.selected ? 32 : 0,
                    decoration: BoxDecoration(
                      color: skin.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                _Mark(item: item, size: 44),
                Positioned(right: 8, bottom: 2, child: _Status(item: item)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.item});

  final CommunityBarItem item;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.controlRadius);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: item.selected,
        label: _spoken(item),
        excludeSemantics: true,
        child: Material(
          color: item.selected
              ? skin.accent.withValues(alpha: 0.14)
              : skin.surfaceRaised,
          borderRadius: radius,
          child: InkWell(
            key: _itemKey(item),
            borderRadius: radius,
            onTap: item.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  _Mark(item: item, size: 24),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: EmojiText(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: item.selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _Status(item: item),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Zeichen für die Chats, sonst der Anfangsbuchstabe der Community.
class _Mark extends StatelessWidget {
  const _Mark({required this.item, required this.size});

  final CommunityBarItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (item.id != null) return NameAvatar(name: item.name, size: size);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: item.selected ? skin.accent : skin.background,
        borderRadius: BorderRadius.circular(
          skin.roundAvatars ? size / 2 : size * 0.28,
        ),
      ),
      child: Icon(
        Icons.forum_rounded,
        size: size * 0.5,
        color: item.selected ? skin.onAccent : skin.text,
      ),
    );
  }
}

/// Zahl der ungelesenen Nachrichten, sonst Einladung oder laufender Anruf.
class _Status extends StatelessWidget {
  const _Status({required this.item});

  final CommunityBarItem item;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (item.unread > 0) return CountBadge(count: item.unread);
    final icon = item.isInvite
        ? Icons.mark_email_unread
        : item.hasCall
        ? Icons.phone_in_talk
        : null;
    if (icon == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: skin.accent, shape: BoxShape.circle),
      child: Icon(icon, size: 12, color: skin.onAccent),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap, this.size = 48});

  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: IconButton(
      key: const Key('community-add'),
      tooltip: 'Community anlegen',
      onPressed: onTap,
      icon: Icon(Icons.add, color: context.skin.textMuted),
    ),
  );
}
