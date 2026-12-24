import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meeting_time.dart';
import '../plugin/kit/kit.dart' show showNote;
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../together/together.dart' show tryCore;
import 'door_sheet.dart';
import 'doors.dart';

/// Wer gerade gern redet, und die eigene Tür. Ein Tipp auf den Hörer ruft an.
/// Ist keine Tür offen, nimmt es keinen Platz, außer mit [offer].
class DoorLines extends ConsumerWidget {
  const DoorLines({
    super.key,
    this.padding = EdgeInsets.zero,
    this.offer = false,
  });

  final EdgeInsets padding;

  /// Bietet an, die eigene Tür zu öffnen.
  final bool offer;

  Future<void> _call(BuildContext context, WidgetRef ref, String roomId) async {
    try {
      await ref.read(callProvider.notifier).start(roomId);
    } on CallException catch (error) {
      if (context.mounted) showNote(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final doors = ref.watch(openDoorsProvider);
    final own = ref.watch(ownDoorProvider);
    if (doors.isEmpty && own == null && !offer) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        children: [
          for (final door in doors)
            _Line(
              key: Key('door-${door.person.userId}'),
              leading: NameAvatar(
                name: door.person.name,
                picture: door.person.picture,
                size: 32,
              ),
              title: '${door.person.name} redet gerade gern',
              detail: [
                if (door.note.isNotEmpty) door.note,
                'bis ${timeOf(door.until)} Uhr',
              ].join(', '),
              action: IconButton(
                key: Key('door-call-${door.person.userId}'),
                tooltip: '${door.person.name} anrufen',
                color: skin.accent,
                onPressed: () => _call(context, ref, door.person.roomId),
                icon: const Icon(Icons.call_outlined),
              ),
            ),
          if (own != null)
            _Line(
              key: const Key('door-own'),
              leading: _symbol(skin),
              title: 'Deine Tür ist offen',
              detail: [
                own.users.length == 1
                    ? 'Für eine Person'
                    : 'Für ${own.users.length} Personen',
                'bis ${timeOf(doorEnd(own))} Uhr',
              ].join(' '),
              onTap: () => showDoorSheet(context),
              action: TextButton(
                key: const Key('door-close'),
                onPressed: () =>
                    tryCore(context, ref.read(coreProvider).closeDoor),
                child: const Text('Schließen'),
              ),
            )
          else if (offer)
            _Line(
              key: const Key('door-offer'),
              leading: _symbol(skin),
              title: 'Tür öffnen',
              detail: 'Zeig ausgewählten Menschen, dass du gerade gern redest.',
              onTap: () => showDoorSheet(context),
            ),
        ],
      ),
    );
  }

  Widget _symbol(SkinTokens skin) => SizedBox.square(
    dimension: 32,
    child: Icon(Icons.meeting_room_outlined, size: 22, color: skin.accent),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.leading,
    required this.title,
    required this.detail,
    this.action,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String detail;
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(skin.controlRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    EmojiText(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: skin.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}
