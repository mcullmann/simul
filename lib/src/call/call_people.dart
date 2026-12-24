import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'call_controller.dart';

/// Emojis, die im Anruf mit einem Klick bereitliegen.
const callReactions = ['👍', '👏', '❤️', '😂', '😮', '🎉'];

/// Der Name, unter dem jemand im Anruf erscheint.
String callName(List<MemberInfo> members, String userId, {bool own = false}) {
  final member = members.where((m) => m.userId == userId).firstOrNull;
  if (own || (member?.isOwn ?? false)) return 'Du';
  return member?.name ?? userId.split(':').first.replaceFirst('@', '');
}

Future<void> showCallPeople(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _PeopleDialog(roomId: roomId),
    );

/// Wer im Anruf ist, was bei wem an ist und wer sich in welcher Reihenfolge
/// gemeldet hat.
class _PeopleDialog extends ConsumerWidget {
  const _PeopleDialog({required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(callProvider);
    final members = ref.watch(membersProvider(roomId)).value ?? const [];
    final own = ref.watch(sessionProvider).value?.userId;
    final hands = session?.hands ?? const <String>[];
    // Wer sich gemeldet hat, steht oben, in der Reihenfolge der Meldungen.
    final everyone = session == null
        ? const <String>[]
        : [?own, ...session.others];
    final users = [
      ...hands.where(everyone.contains),
      ...everyone.where((id) => !hands.contains(id)),
    ];
    return AlertDialog(
      title: Text('Im Anruf (${users.length})'),
      content: SizedBox(
        width: 380,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final id in users)
              _PersonRow(
                key: Key('call-person-$id'),
                name: callName(members, id, own: id == own),
                hand: hands.indexOf(id) + 1,
                muted: id == own
                    ? session!.muted
                    : session!.people[id]?.muted ?? true,
                speaking: session.people[id]?.speaking ?? false,
                camera: session.videos.any((v) => v.userId == id && !v.screen),
                sharing: session.videos.any((v) => v.userId == id && v.screen),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.name,
    required this.hand,
    required this.muted,
    required this.speaking,
    required this.camera,
    required this.sharing,
  });

  final String name;

  /// Der wievielte Platz auf der Redeliste, 0 ohne Meldung.
  final int hand;
  final bool muted;
  final bool speaking;
  final bool camera;
  final bool sharing;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    Widget icon(IconData icon, String label, {bool on = true}) => Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Tooltip(
        message: label,
        child: Icon(icon, size: 20, color: on ? skin.text : skin.textMuted),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                width: 2,
                color: speaking ? skin.accent : Colors.transparent,
              ),
            ),
            child: NameAvatar(name: name, size: 32),
          ),
          const SizedBox(width: 10),
          Expanded(child: EmojiText(name, overflow: TextOverflow.ellipsis)),
          if (hand > 0)
            Tooltip(
              message: 'Meldet sich',
              child: EmojiText('🖐️ $hand', key: const Key('call-hand-place')),
            ),
          if (sharing)
            icon(Icons.screen_share_outlined, 'Teilt den Bildschirm'),
          if (camera) icon(Icons.videocam_outlined, 'Kamera an'),
          icon(
            muted ? Icons.mic_off_outlined : Icons.mic_none,
            muted ? 'Mikrofon aus' : 'Mikrofon an',
            on: !muted,
          ),
        ],
      ),
    );
  }
}

/// Auswahl einer Reaktion, die alle im Anruf kurz sehen.
class CallReactButton extends ConsumerWidget {
  const CallReactButton({super.key, required this.enabled, this.color});

  final bool enabled;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.read(callProvider.notifier);
    return MenuAnchor(
      builder: (context, menu, _) => IconButton(
        key: const Key('call-react'),
        tooltip: 'Reagieren',
        color: color,
        onPressed: enabled
            ? () => menu.isOpen ? menu.close() : menu.open()
            : null,
        icon: const Icon(Icons.add_reaction_outlined),
      ),
      menuChildren: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final emoji in callReactions)
              // Das Menü bleibt offen: Beifall kommt selten allein.
              InkWell(
                key: Key('call-react-$emoji'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => calls.react(emoji),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: EmojiText(emoji, style: const TextStyle(fontSize: 22)),
                ),
              ),
            Builder(
              builder: (menuContext) => IconButton(
                key: const Key('call-react-more'),
                tooltip: 'Mehr Emojis',
                onPressed: () {
                  MenuController.maybeOf(menuContext)?.close();
                  showEmojiPicker(context, onPick: calls.react);
                },
                icon: const Icon(Icons.add),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Reaktionen und Meldungen, die kurz über der Seite erscheinen.
class CallSignalsOverlay extends ConsumerWidget {
  const CallSignalsOverlay({super.key, required this.session});

  final CallSession session;

  /// Mehr auf einmal kann niemand lesen.
  static const _shown = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members =
        ref.watch(membersProvider(session.roomId)).value ?? const [];
    final own = ref.watch(sessionProvider).value?.userId;
    final signals = session.signals;
    // Das Material liefert die Schrift; über der Seite gibt es sonst keine.
    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final signal in signals.skip(
              (signals.length - _shown).clamp(0, signals.length),
            ))
              _SignalPill(
                key: ValueKey(signal.id),
                emoji: signal.emoji,
                text: signal.hand
                    ? '${callName(members, signal.userId)} meldet sich'
                    : callName(
                        members,
                        signal.userId,
                        own: signal.userId == own,
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SignalPill extends StatelessWidget {
  const _SignalPill({super.key, required this.emoji, required this.text});

  final String emoji;
  final String text;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutBack,
    builder: (context, t, child) => Opacity(
      opacity: t.clamp(0, 1),
      child: Transform.scale(
        scale: 0.6 + 0.4 * t,
        alignment: Alignment.centerLeft,
        child: child,
      ),
    ),
    child: Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmojiText(emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 8),
          EmojiText(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    ),
  );
}
