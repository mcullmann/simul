import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'meeting_time.dart';
import 'meetings.dart';

/// Fragt nach Titel und Zeit und stellt die Besprechung in den Chat.
Future<void> showMeetingDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _MeetingDialog(roomId: roomId),
    );

const _lengths = [15, 30, 45, 60, 90, 120, 180, 240];

/// Liest „9“, „9:30“, „09.30“ oder „930“. `null`: keine Uhrzeit.
({int hour, int minute})? parseTime(String text) {
  final match = RegExp(r'^\s*(\d{1,2})(?:[:.]?(\d{2}))?\s*(?:Uhr)?\s*$')
      .firstMatch(text);
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  return hour < 24 && minute < 60 ? (hour: hour, minute: minute) : null;
}

class _MeetingDialog extends ConsumerStatefulWidget {
  const _MeetingDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_MeetingDialog> createState() => _MeetingDialogState();
}

class _MeetingDialogState extends ConsumerState<_MeetingDialog> {
  final _title = EmojiTextController();
  final _note = EmojiTextController();
  late final TextEditingController _time;
  late DateTime _day;
  int _minutes = 30;
  Repeat _repeat = Repeat.never;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Vorschlag: die nächste volle Stunde.
    final now = ref.read(clockProvider)();
    final next = DateTime(now.year, now.month, now.day, now.hour + 1);
    _day = DateTime(next.year, next.month, next.day);
    _time = TextEditingController(text: timeOf(next));
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _time.dispose();
    super.dispose();
  }

  void _moveDay(int days) =>
      setState(() => _day = DateTime(_day.year, _day.month, _day.day + days));

  Future<void> _submit() async {
    final time = parseTime(_time.text);
    final now = ref.read(clockProvider)();
    final start = time == null
        ? null
        : DateTime(_day.year, _day.month, _day.day, time.hour, time.minute);
    final problem = _title.text.trim().isEmpty
        ? 'Der Titel fehlt'
        : start == null
        ? 'Die Uhrzeit bitte wie 9:30 schreiben'
        : !start.isAfter(now)
        ? 'Der Beginn liegt in der Vergangenheit'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final meeting = MeetingInfo(
      title: _title.text.trim(),
      startMs: BigInt.from(start!.millisecondsSinceEpoch),
      minutes: _minutes,
      repeat: _repeat,
      note: _note.text.trim(),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .planMeeting(widget.roomId, meeting, fallbackWhen(meeting));
      if (mounted) Navigator.of(context).pop();
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    return AlertDialog(
      title: const Text('Besprechung planen'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('meeting-title'),
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Titel'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  IconButton(
                    key: const Key('meeting-day-back'),
                    tooltip: 'Tag früher',
                    onPressed: _day.isAfter(today) ? () => _moveDay(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      longDay(_day, now),
                      key: const Key('meeting-day'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    key: const Key('meeting-day-next'),
                    tooltip: 'Tag später',
                    onPressed: () => _moveDay(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    key: const Key('meeting-week-next'),
                    tooltip: 'Woche später',
                    onPressed: () => _moveDay(7),
                    icon: const Icon(Icons.keyboard_double_arrow_right),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('meeting-time'),
                      controller: _time,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Beginn',
                        suffixText: 'Uhr',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: const Key('meeting-minutes'),
                      initialValue: _minutes,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Dauer'),
                      items: [
                        for (final m in _lengths)
                          DropdownMenuItem(
                            value: m,
                            child: Text(
                              minutesLabel(m),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _minutes = value ?? _minutes),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Repeat>(
                key: const Key('meeting-repeat'),
                initialValue: _repeat,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Wiederholung'),
                items: [
                  for (final r in Repeat.values)
                    DropdownMenuItem(value: r, child: Text(repeatLabel(r))),
                ],
                onChanged: (value) =>
                    setState(() => _repeat = value ?? _repeat),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('meeting-note'),
                controller: _note,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Worum es geht (freiwillig)',
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: TextStyle(color: context.skin.danger),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('meeting-submit'),
          onPressed: _busy ? null : _submit,
          child: const Text('Einladen'),
        ),
      ],
    );
  }
}
