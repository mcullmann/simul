import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'forum_logic.dart';

/// Pfeil hoch, Stand, Pfeil runter. Ein zweiter Tipp nimmt die Stimme zurück.
class VoteButtons extends StatelessWidget {
  const VoteButtons({
    super.key,
    required this.id,
    required this.votes,
    required this.onVote,
    this.small = false,
  });

  /// Kennung der Nachricht, für die Schlüssel.
  final String id;
  final Votes votes;

  /// Fehlt, solange die Nachricht noch nicht gesendet ist.
  final void Function(VoteKind vote)? onVote;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final up = votes.mine == VoteKind.up;
    final down = votes.mine == VoteKind.down;
    final color = up
        ? skin.accent
        : down
        ? skin.danger
        : skin.text;

    Widget arrow(VoteKind kind, IconData icon, String label, bool chosen) =>
        IconButton(
          key: Key('vote-${kind.name}-$id'),
          tooltip: chosen ? 'Stimme zurücknehmen' : label,
          isSelected: chosen,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(
            width: small ? 30 : 36,
            height: small ? 28 : 34,
          ),
          onPressed: switch (onVote) {
            final onVote? => () => onVote(chosen ? VoteKind.none : kind),
            null => null,
          },
          icon: Icon(
            icon,
            size: small ? 18 : 21,
            color: chosen ? color : skin.textMuted,
          ),
        );

    return Tooltip(
      message: '${votes.up} dafür, ${votes.down} dagegen',
      child: Container(
        decoration: BoxDecoration(
          color: small
              ? null
              : votes.mine == VoteKind.none
              ? skin.text.withValues(alpha: 0.06)
              : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrow(VoteKind.up, Icons.arrow_upward_rounded, 'Dafür', up),
            Text(
              shortCount(votes.score),
              key: Key('score-$id'),
              style: TextStyle(
                color: color,
                fontSize: small ? 12 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            arrow(VoteKind.down, Icons.arrow_downward_rounded, 'Dagegen', down),
          ],
        ),
      ),
    );
  }
}
