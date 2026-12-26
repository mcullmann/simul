import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import 'meeting_time.dart';
import 'meetings.dart';

/// Zu- und Absagen. Sie sind Reaktionen, damit auch andere Clients sie sehen.
enum MeetingAnswer {
  yes('✅', 'Komme'),
  maybe('🤔', 'Vielleicht'),
  no('❌', 'Komme nicht');

  const MeetingAnswer(this.key, this.label);

  final String key;
  final String label;

  static final keys = {for (final a in values) a.key};
}

/// Trägt die eigene Antwort ein oder, wenn sie schon da steht, wieder aus.
Future<void> answerMeeting(
  MessengerCore core,
  String chat,
  MessageInfo message,
  MeetingAnswer answer,
) async {
  // Eine Antwort ersetzt die andere.
  for (final reaction in message.reactions) {
    if (reaction.mine &&
        reaction.key != answer.key &&
        MeetingAnswer.keys.contains(reaction.key)) {
      await core.toggleReaction(chat, message.eventId!, reaction.key);
    }
  }
  await core.toggleReaction(chat, message.eventId!, answer.key);
}

/// Eine Besprechung im Verlauf: Zeit, Antworten und der Knopf zum Beitreten.
class MeetingPart extends ConsumerWidget {
  const MeetingPart({
    super.key,
    required this.message,
    required this.foreground,
    required this.names,
    required this.onAnswer,
    required this.onJoin,
  });

  final MessageInfo message;
  final Color foreground;

  /// Macht aus Matrix-IDs eine lesbare Aufzählung.
  final String Function(List<String> userIds) names;
  final void Function(MeetingAnswer answer) onAnswer;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meeting = message.meeting!;
    final now = ref.watch(nowProvider);
    final muted = foreground.withValues(alpha: 0.75);
    final next = nextStart(meeting, now);
    final start =
        next ?? DateTime.fromMillisecondsSinceEpoch(meeting.startMs.toInt());
    final end = start.add(Duration(minutes: meeting.minutes));
    final inCall = ref.watch(callProvider) != null;
    final answers = {for (final r in message.reactions) r.key: r};

    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: 6),
          Expanded(
            child: EmojiText(
              text,
              style: TextStyle(color: foreground, fontSize: 14),
            ),
          ),
        ],
      ),
    );

    Widget answer(MeetingAnswer answer) {
      final given = answers[answer.key];
      final mine = given?.mine ?? false;
      final count = given?.count.toInt() ?? 0;
      final button = OutlinedButton(
        key: Key('meeting-${answer.name}-${message.id}'),
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: mine ? foreground.withValues(alpha: 0.2) : null,
          side: BorderSide(color: mine ? foreground : muted),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: message.eventId == null || next == null
            ? null
            : () => onAnswer(answer),
        child: Text(count == 0 ? answer.label : '${answer.label} · $count'),
      );
      return given == null
          ? button
          : Tooltip(message: names(given.senders), child: button);
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        key: Key('meeting-${message.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.event_outlined, size: 16, color: muted),
              const SizedBox(width: 6),
              Text(
                next == null ? 'Besprechung · vorbei' : 'Besprechung',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 4),
          EmojiText(
            meeting.title,
            style: TextStyle(
              color: foreground,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          line(
            Icons.schedule,
            '${longDay(start, now)}, ${timeOf(start)} bis ${timeOf(end)} Uhr',
          ),
          if (meeting.repeat != Repeat.never)
            line(Icons.repeat, repeatLabel(meeting.repeat)),
          if (meeting.note.isNotEmpty) line(Icons.notes, meeting.note),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in MeetingAnswer.values) answer(a),
              if (isMeetingOpen(meeting, now))
                FilledButton.icon(
                  key: Key('meeting-join-${message.id}'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: inCall ? null : onJoin,
                  icon: const Icon(Icons.call, size: 18),
                  label: const Text('Beitreten'),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
