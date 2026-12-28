import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../meeting/day_row.dart';
import '../meeting/meeting_time.dart';
import '../meeting/meetings.dart';
import '../skin/skin.dart';

/// Alle Texte, die auf ihre Zeit warten, der nächste zuerst.
final scheduledProvider = FutureProvider<List<ScheduledInfo>>((ref) async {
  if (ref.watch(sessionProvider).value == null) return const [];
  return ref.watch(coreProvider).scheduledTexts();
});

/// Schickt vorgemerkte Texte ab, solange Simul läuft. Was in der Zwischenzeit
/// fällig war, geht nach dem Start hinaus.
final scheduledSenderProvider = Provider<void>((ref) {
  if (ref.watch(sessionProvider).value == null) return;
  final core = ref.watch(coreProvider);
  var busy = false;

  Future<void> send() async {
    final next = ref.read(scheduledProvider).value?.firstOrNull;
    final now = ref.read(clockProvider)().millisecondsSinceEpoch;
    if (busy || next == null || next.atMs.toInt() > now) return;
    busy = true;
    try {
      final sent = await core.sendScheduled(BigInt.from(now));
      if (sent > 0 && ref.mounted) ref.invalidate(scheduledProvider);
    } on CoreException {
      // Beim nächsten Mal wieder.
    } finally {
      busy = false;
    }
  }

  final timer = Timer.periodic(const Duration(seconds: 10), (_) => send());
  ref.onDispose(timer.cancel);
  ref.listen(scheduledProvider, (_, _) => send());
});

/// Über dem Eingabefeld: was in diesem Chat noch wartet.
class ScheduledBar extends ConsumerWidget {
  const ScheduledBar({super.key, required this.chat, required this.side});

  final String chat;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final waiting = [
      for (final s in ref.watch(scheduledProvider).value ?? const [])
        if (s.chat == chat) s,
    ];
    if (waiting.isEmpty) return const SizedBox.shrink();
    final now = ref.read(clockProvider)();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('scheduled-bar'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _WaitingDialog(chat: chat),
          ),
          icon: const Icon(Icons.schedule_send_outlined, size: 16),
          label: Text(
            waiting.length == 1
                ? 'Geht hinaus: ${_when(waiting.single, now)}'
                : '${waiting.length} Nachrichten warten',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.accent, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

String _when(ScheduledInfo s, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(s.atMs.toInt());
  final today = DateUtils.isSameDay(at, now);
  return '${today ? 'heute' : longDay(at, now)}, ${timeOf(at)} Uhr';
}

class _WaitingDialog extends ConsumerWidget {
  const _WaitingDialog({required this.chat});

  final String chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final now = ref.read(clockProvider)();
    final waiting = [
      for (final s in ref.watch(scheduledProvider).value ?? const [])
        if (s.chat == chat) s,
    ];
    return AlertDialog(
      title: const Text('Vorgemerkt'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (waiting.isEmpty)
                Text('Nichts mehr', style: TextStyle(color: skin.textMuted)),
              for (final s in waiting)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: EmojiText(
                    s.textBody,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: skin.text),
                  ),
                  subtitle: Text(
                    _when(s, now),
                    style: TextStyle(color: skin.textMuted),
                  ),
                  trailing: IconButton(
                    key: Key('scheduled-remove-${s.id}'),
                    tooltip: 'Nicht senden',
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await ref.read(coreProvider).cancelScheduled(s.id);
                      } on CoreException catch (e) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(e.message)),
                        );
                      }
                      ref.invalidate(scheduledProvider);
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}

/// Fragt, wann eine Nachricht hinausgehen soll.
Future<DateTime?> showSendLaterDialog(BuildContext context) =>
    showDialog<DateTime>(
      context: context,
      builder: (_) => const _SendLaterDialog(),
    );

class _SendLaterDialog extends ConsumerStatefulWidget {
  const _SendLaterDialog();

  @override
  ConsumerState<_SendLaterDialog> createState() => _SendLaterDialogState();
}

class _SendLaterDialogState extends ConsumerState<_SendLaterDialog> {
  late final DateTime _now = ref.read(clockProvider)();
  late DateTime _day = DateTime(_now.year, _now.month, _now.day + 1);
  final _time = TextEditingController(text: '08:00');
  String? _error;

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  void _submit() {
    final time = parseTime(_time.text);
    final at = time == null
        ? null
        : DateTime(_day.year, _day.month, _day.day, time.hour, time.minute);
    if (at == null || !at.isAfter(ref.read(clockProvider)())) {
      setState(
        () => _error = at == null
            ? 'Die Uhrzeit bitte wie 9:30 schreiben'
            : 'Die Zeit ist schon vorbei',
      );
      return;
    }
    Navigator.of(context).pop(at);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final evening = DateTime(_now.year, _now.month, _now.day, 19);
    return AlertDialog(
      title: const Text('Später senden'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (key, label, at) in [
                    ('hour', 'In einer Stunde', _now.add(_hour)),
                    if (evening.isAfter(_now))
                      ('evening', 'Heute um 19 Uhr', evening),
                  ])
                    ActionChip(
                      key: Key('later-$key'),
                      label: Text(label),
                      onPressed: () => Navigator.of(context).pop(at),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DayRow(
                name: 'later',
                day: _day,
                now: _now,
                onChanged: (day) => setState(() => _day = day),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('later-time'),
                controller: _time,
                keyboardType: TextInputType.datetime,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Uhrzeit',
                  suffixText: 'Uhr',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Die Nachricht wartet auf diesem Gerät. Läuft Simul zu der '
                'Zeit nicht, geht sie beim nächsten Start hinaus.',
                style: TextStyle(color: skin.textMuted, fontSize: 12),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error, style: TextStyle(color: skin.danger)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('later-submit'),
          onPressed: _submit,
          child: const Text('Vormerken'),
        ),
      ],
    );
  }
}

const _hour = Duration(hours: 1);
