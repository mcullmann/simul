import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';

/// Erwähnt alle im Raum.
const everyone = MemberInfo(userId: '@room', name: 'Alle', isOwn: false);

/// Was hinter einem `@` an der Schreibmarke steht.
typedef MentionQuery = ({int start, String text});

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Der angefangene Name an der Schreibmarke, falls dort einer steht.
MentionQuery? mentionQuery(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final before = value.text.substring(0, selection.start);
  final at = before.lastIndexOf('@');
  if (at < 0) return null;
  // In „a@b.de“ beginnt keine Erwähnung.
  if (at > 0 && _letter.hasMatch(before[at - 1])) return null;
  final text = before.substring(at + 1);
  if (text.contains('\n') || text.startsWith(' ')) return null;
  return (start: at, text: text);
}

/// Wer zu [query] passt: am Anfang des Namens, eines Namensteils oder der
/// Matrix-ID.
List<MemberInfo> matchMembers(
  List<MemberInfo> members,
  String query, {
  int limit = 6,
}) {
  final wanted = query.toLowerCase();
  bool matches(MemberInfo m) {
    final name = m.name.toLowerCase();
    return name.startsWith(wanted) ||
        name.contains(' $wanted') ||
        m.userId.toLowerCase().startsWith('@$wanted');
  }

  return [
    for (final m in [...members, everyone])
      if (!m.isOwn && matches(m)) m,
  ].take(limit).toList();
}

/// Alle, die [text] erwähnen könnte. Welche es sind, entscheidet der Kern.
/// Heißen mehrere gleich, zählt nur, wer aus der Liste gewählt wurde.
List<MentionInfo> mentionsFor(
  String text,
  List<MemberInfo> members,
  Map<String, String> picked, {
  required bool group,
}) {
  if (!text.contains('@')) return const [];
  final byName = <String, List<String>>{};
  for (final m in [...members, if (group) everyone]) {
    if (!m.isOwn) byName.putIfAbsent(m.name, () => []).add(m.userId);
  }
  return [
    for (final MapEntry(key: name, value: ids) in byName.entries)
      if (picked[name] ?? (ids.length == 1 ? ids.single : null) case final id?)
        MentionInfo(userId: id, name: name),
  ];
}

/// Vorschläge über dem Eingabefeld.
class MentionList extends StatelessWidget {
  const MentionList({
    super.key,
    required this.members,
    required this.selected,
    required this.onPick,
  });

  final List<MemberInfo> members;
  final int selected;
  final void Function(MemberInfo member) onPick;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      key: const Key('mention-list'),
      color: skin.surfaceRaised,
      borderRadius: BorderRadius.circular(skin.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, member) in members.indexed)
            InkWell(
              key: Key('mention-${member.userId}'),
              // Das Eingabefeld soll den Fokus behalten.
              canRequestFocus: false,
              onTap: () => onPick(member),
              child: Container(
                color: i == selected
                    ? skin.accent.withValues(alpha: 0.14)
                    : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    if (member == everyone)
                      Icon(Icons.campaign_outlined, color: skin.accent)
                    else
                      NameAvatar(name: member.name, size: 24),
                    const SizedBox(width: 10),
                    EmojiText(
                      member.name,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        member == everyone
                            ? 'benachrichtigt den ganzen Raum'
                            : member.userId,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.textMuted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
