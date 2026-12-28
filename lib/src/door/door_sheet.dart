import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meeting_time.dart';
import '../meeting/meetings.dart';
import '../plugin/kit/kit.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../together/together.dart' show tryCore;
import 'doors.dart';

/// Fragt, wem und wie lange, und öffnet die eigene Tür.
Future<void> showDoorSheet(BuildContext context) =>
    openSheet<void>(context, const _DoorSheet());

class _DoorSheet extends ConsumerStatefulWidget {
  const _DoorSheet();

  @override
  ConsumerState<_DoorSheet> createState() => _DoorSheetState();
}

class _DoorSheetState extends ConsumerState<_DoorSheet> {
  static const _durations = [30, 60, 120, 240];

  late final _users = {
    ...?ref.read(ownDoorProvider)?.users ??
        ref.read(settingsProvider).doorCircles.firstOrNull?.users,
  };
  late final _note = EmojiTextController(text: ref.read(ownDoorProvider)?.note);
  int _minutes = 60;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  DateTime get _until =>
      ref.read(clockProvider)().add(Duration(minutes: _minutes));

  /// Der Kreis, der genau die Gewählten enthält.
  DoorCircle? _circleOf(List<DoorCircle> circles) => circles
      .where(
        (c) => c.users.length == _users.length && _users.containsAll(c.users),
      )
      .firstOrNull;

  Future<void> _saveCircle() async {
    final name = await askText(
      context,
      title: 'Kreis sichern',
      label: 'Name',
      hint: 'Familie',
      note: 'Der Kreis bleibt auf diesem Gerät, niemand sonst erfährt davon.',
      action: 'Sichern',
      maxLength: 30,
      lines: 1,
    );
    if (name == null || !mounted) return;
    final settings = ref.read(settingsProvider);
    await ref
        .read(settingsProvider.notifier)
        .change(
          settings.copyWith(
            doorCircles: [
              for (final circle in settings.doorCircles)
                if (circle.name != name) circle,
              DoorCircle(name, _users.toList()),
            ],
          ),
        );
  }

  Future<void> _removeCircle(DoorCircle circle) async {
    final sure = await confirm(
      context,
      title: 'Kreis „${circle.name}“ entfernen?',
      text: 'Die Menschen darin bleiben in deinen Chats.',
      action: 'Entfernen',
    );
    if (!sure || !mounted) return;
    final settings = ref.read(settingsProvider);
    await ref
        .read(settingsProvider.notifier)
        .change(
          settings.copyWith(
            doorCircles: [
              for (final c in settings.doorCircles)
                if (c.name != circle.name) c,
            ],
          ),
        );
  }

  Future<void> _open(List<DoorPerson> people) async {
    setState(() => _busy = true);
    final chosen = [
      for (final person in people)
        if (_users.contains(person.userId)) person.userId,
    ];
    var unreached = const <String>[];
    final done = await tryCore(context, () async {
      unreached = await ref
          .read(coreProvider)
          .openDoor(chosen, _until, _note.text.trim());
    });
    if (!mounted) return;
    if (!done) return setState(() => _busy = false);
    if (unreached.isNotEmpty) {
      final names = [
        for (final person in people)
          if (unreached.contains(person.userId)) person.name,
      ];
      showNote(context, 'Nicht erreichbar: ${names.join(', ')}');
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final people = ref.watch(doorPeopleProvider);
    final circles = ref.watch(settingsProvider.select((s) => s.doorCircles));
    final own = ref.watch(ownDoorProvider);
    final circle = _circleOf(circles);
    final chosen = people.where((p) => _users.contains(p.userId)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          own == null ? 'Tür öffnen' : 'Deine Tür',
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Die Gewählten sehen, dass du gern reden würdest, und können dich mit '
          'einem Tipp anrufen. Danach schließt sich die Tür von selbst.',
          style: TextStyle(color: skin.textMuted, height: 1.35),
        ),
        if (people.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Notice(
              text: 'Dafür brauchst du mindestens einen Chat zu zweit.',
            ),
          )
        else ...[
          const Heading('Für wen'),
          if (circles.isNotEmpty) ...[
            Choices<DoorCircle>(
              values: circles,
              selected: (c) => c == circle,
              label: (c) => c.name,
              icon: (_) => Icons.group_outlined,
              keyOf: (c) => Key('door-circle-${c.name}'),
              onTap: (c) => setState(
                () => _users
                  ..clear()
                  ..addAll(c.users),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Choices<DoorPerson>(
            values: people,
            selected: (p) => _users.contains(p.userId),
            label: (p) => p.name,
            keyOf: (p) => Key('door-person-${p.userId}'),
            onTap: (p) => setState(() {
              if (!_users.remove(p.userId)) _users.add(p.userId);
            }),
          ),
          if (circle != null)
            TextButton(
              key: const Key('door-remove-circle'),
              onPressed: () => _removeCircle(circle),
              child: Text('Kreis „${circle.name}“ entfernen'),
            )
          else if (chosen > 1)
            TextButton(
              key: const Key('door-save-circle'),
              onPressed: _saveCircle,
              child: const Text('Als Kreis sichern'),
            ),
          const Heading('Wie lange'),
          Choices<int>(
            values: _durations,
            selected: (m) => m == _minutes,
            label: minutesLabel,
            keyOf: (m) => Key('door-minutes-$m'),
            onTap: (m) => setState(() => _minutes = m),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const Key('door-note'),
            controller: _note,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Dazu (freiwillig)',
              hintText: 'Beim Kochen',
              counterText: '',
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FilledButton(
                key: const Key('door-open'),
                onPressed: chosen == 0 || _busy ? null : () => _open(people),
                child: Text(
                  own == null
                      ? 'Bis ${timeOf(_until)} Uhr öffnen'
                      : 'Bis ${timeOf(_until)} Uhr offen lassen',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
