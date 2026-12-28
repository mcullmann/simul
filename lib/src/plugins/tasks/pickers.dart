import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'remote.dart';
import 'rule.dart';
import 'store.dart';
import 'task.dart';

/// Ein gewählter Zeitpunkt. Ohne [day]: kein Tag.
class When {
  const When(this.day, [this.minutes]);

  final DateTime? day;
  final int? minutes;
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, size: 22, color: selected ? context.skin.accent : null),
    title: Text(label),
    trailing: hint == null
        ? selected
              ? Icon(Icons.check, size: 20, color: context.skin.accent)
              : null
        : Text(hint!, style: TextStyle(color: context.skin.textMuted)),
    selected: selected,
    onTap: onTap,
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        color: context.skin.text,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Fragt nach Tag und Uhrzeit. `null`: abgebrochen.
Future<When?> pickWhen(
  BuildContext context, {
  required TaskStore store,
  required Task task,
}) => openSheet<When>(context, _WhenSheet(store: store, task: task));

class _WhenSheet extends StatelessWidget {
  const _WhenSheet({required this.store, required this.task});

  final TaskStore store;
  final Task task;

  @override
  Widget build(BuildContext context) {
    final now = store.now;
    final today = dayOf(now);
    final saturday = addDays(today, (6 - today.weekday) % 7);
    final monday = addDays(today, 8 - today.weekday);
    void choose(DateTime? day, [int? minutes]) =>
        Navigator.pop(context, When(day, minutes));
    final quick = [
      (Icons.today_outlined, 'Heute', today),
      (Icons.event_outlined, 'Morgen', addDays(today, 1)),
      if (saturday.isAfter(addDays(today, 1)))
        (Icons.weekend_outlined, 'Wochenende', saturday),
      if (monday.isAfter(addDays(today, 1)))
        (Icons.next_week_outlined, 'Nächste Woche', monday),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SheetTitle('Wann?'),
        for (final (icon, label, day) in quick)
          _Line(
            key: Key('when-$label'),
            icon: icon,
            label: label,
            hint: showDay(day, now: now),
            onTap: () => choose(day, task.minutes),
          ),
        _Line(
          key: const Key('when-day'),
          icon: Icons.calendar_month_outlined,
          label: 'Tag wählen',
          onTap: () async {
            final day = await pickDay(context, now: now, initial: task.day);
            if (day != null && context.mounted) choose(day, task.minutes);
          },
        ),
        _Line(
          key: const Key('when-time'),
          icon: Icons.schedule_outlined,
          label: task.minutes == null
              ? 'Uhrzeit wählen'
              : 'Uhrzeit ändern (${showMinutes(task.minutes!)})',
          onTap: () async {
            final minutes = await pickTime(context, initial: task.minutes);
            if (minutes != null && context.mounted) {
              choose(task.day ?? today, minutes);
            }
          },
        ),
        if (task.minutes != null)
          _Line(
            key: const Key('when-allday'),
            icon: Icons.timer_off_outlined,
            label: 'Ohne Uhrzeit',
            onTap: () => choose(task.day),
          ),
        if (task.day != null)
          _Line(
            key: const Key('when-none'),
            icon: Icons.event_busy_outlined,
            label: 'Kein Tag',
            onTap: () => choose(null),
          ),
      ],
    );
  }
}

/// Fragt nach einer Liste, in die geschrieben werden darf.
Future<TaskList?> pickList(
  BuildContext context, {
  required TaskStore store,
  Task? task,
  TaskList? selected,
}) => openSheet<TaskList>(
  context,
  Builder(
    builder: (context) {
      final current = selected ?? task?.list;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SheetTitle('Welche Liste?'),
          for (final list in store.lists)
            if (list.canWrite)
              Padding(
                padding: EdgeInsets.only(left: 16.0 * list.depth),
                child: _Line(
                  key: Key('pick-${list.name}'),
                  icon: listIcon(list),
                  label: list.name,
                  hint: list.isRemote
                      ? store.remoteOf(list)?.name
                      : list.origin == Origin.shared
                      ? 'geteilt'
                      : null,
                  selected: list.id == current?.id,
                  onTap: () => Navigator.pop(context, list),
                ),
              ),
        ],
      );
    },
  ),
);

IconData listIcon(TaskList list) => list.isInbox
    ? Icons.inbox_outlined
    : switch (list.origin) {
        Origin.own => Icons.checklist_outlined,
        Origin.shared => Icons.group_outlined,
        Origin.vikunja => Icons.dns_outlined,
      };

/// Fragt nach, bevor eine Aufgabe für andere lesbar wird.
Future<bool> confirmMove(
  BuildContext context,
  Task task,
  TaskList target,
) async {
  final leaves = task.list.isRemote && task.list.place != target.place;
  if (leaves && !target.isRemote) {
    return confirm(
      context,
      title: 'Nach ${target.name} verschieben?',
      text:
          'Titel, Notiz, Termin, Priorität, Schlagwörter und Schritte kommen mit. '
          'Gestaltung und Bilder der Notiz, Kommentare, Anhänge und Zuständige '
          'bleiben zurück. Das Original liegt danach im Papierkorb von Vikunja.'
          '${target.origin == Origin.shared ? ' Alle in dieser Liste können die '
                    'Aufgabe dann lesen und ändern.' : ''}',
      action: 'Verschieben',
    );
  }
  if (task.list.place == target.place || target.origin == Origin.own) {
    return true;
  }
  return confirm(
    context,
    title: 'Nach ${target.name} verschieben?',
    text: target.isRemote
        ? 'Dort ist die Aufgabe nicht Ende-zu-Ende verschlüsselt. Lesen können '
              'sie der Betreiber dieser Vikunja und alle, die das Projekt sehen.'
        : 'Alle in dieser Liste können die Aufgabe dann lesen und ändern.',
    action: 'Verschieben',
  );
}

/// Eine gewählte Wiederholung. Ohne [rule]: keine.
class Repeats {
  const Repeats(this.rule);

  final Rule? rule;
}

/// Fragt nach der Wiederholung. Bei Vikunja steht nur zur Wahl, was sie kennt.
Future<Repeats?> pickRule(
  BuildContext context, {
  required Task task,
  required DateTime now,
}) => openSheet<Repeats>(context, _RuleSheet(task: task, now: now));

class _RuleSheet extends StatefulWidget {
  const _RuleSheet({required this.task, required this.now});

  final Task task;
  final DateTime now;

  @override
  State<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<_RuleSheet> {
  late final DateTime _day = widget.task.day ?? dayOf(widget.now);
  late int _every = widget.task.rule?.every ?? 2;
  late Unit _unit = widget.task.rule?.unit ?? Unit.day;
  late bool _afterDone = widget.task.rule?.afterDone ?? false;
  bool _own = false;

  bool _fits(Rule rule) =>
      !widget.task.list.isRemote || vikunjaRepeat(rule, _day) != null;

  @override
  Widget build(BuildContext context) {
    final current = widget.task.rule;
    final weekday = _day.weekday;
    final nth = (_day.day - 1) ~/ 7 + 1;
    final options = [
      const Rule(Unit.day),
      const Rule(Unit.week, weekdays: {1, 2, 3, 4, 5}),
      Rule(Unit.week, weekdays: {weekday}),
      Rule(Unit.week, every: 2, weekdays: {weekday}),
      Rule(Unit.month, monthDay: _day.day),
      Rule(Unit.month, nth: nth > 4 ? -1 : nth, weekdays: {weekday}),
      const Rule(Unit.year).anchored(_day),
    ].where(_fits);
    final own = Rule(
      _unit,
      every: _every,
      afterDone: _afterDone,
    ).anchored(_day);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SheetTitle('Wie oft?'),
        if (!_own) ...[
          _Line(
            key: const Key('rule-none'),
            icon: Icons.looks_one_outlined,
            label: 'Einmal',
            selected: current == null,
            onTap: () => Navigator.pop(context, const Repeats(null)),
          ),
          for (final rule in options)
            _Line(
              key: Key('rule-${rule.label}'),
              icon: Icons.repeat,
              label: rule.label,
              selected: rule == current,
              onTap: () => Navigator.pop(context, Repeats(rule)),
            ),
          _Line(
            key: const Key('rule-own'),
            icon: Icons.tune,
            label: 'Eigener Abstand',
            onTap: () => setState(() => _own = true),
          ),
        ] else ...[
          Row(
            spacing: 4,
            children: [
              IconButton(
                key: const Key('every-less'),
                tooltip: 'Weniger',
                onPressed: _every > 1 ? () => setState(() => _every--) : null,
                icon: const Icon(Icons.remove),
              ),
              Text('Alle $_every', key: const Key('every')),
              IconButton(
                key: const Key('every-more'),
                tooltip: 'Mehr',
                onPressed: _every < 99 ? () => setState(() => _every++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Choices(
            values: [
              for (final unit in Unit.values)
                if (_fits(Rule(unit, every: _every, afterDone: _afterDone)) ||
                    unit == _unit)
                  unit,
            ],
            selected: (unit) => unit == _unit,
            label: (unit) => _every == 1 ? unit.one : unit.many,
            keyOf: (unit) => Key('unit-${unit.name}'),
            onTap: (unit) => setState(() => _unit = unit),
          ),
          SwitchListTile(
            key: const Key('after-done'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Ab dem Erledigen zählen'),
            subtitle: const Text('Sonst gilt der feste Plan'),
            value: _afterDone,
            onChanged: (value) => setState(() => _afterDone = value),
          ),
          if (!_fits(own))
            const Notice(text: 'Diesen Abstand kennt Vikunja nicht.'),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('rule-ok'),
              onPressed: _fits(own)
                  ? () => Navigator.pop(context, Repeats(own))
                  : null,
              child: Text(own.label),
            ),
          ),
        ],
      ],
    );
  }
}

const _reminders = [0, 10, 30, 60, 2 * 60, 24 * 60, 7 * 24 * 60];

String remindLabel(int before, {required bool timed}) {
  final span = switch (before) {
    0 => null,
    < 60 => '$before Minuten',
    60 => '1 Stunde',
    < 1440 when before % 60 == 0 => '${before ~/ 60} Stunden',
    1440 => '1 Tag',
    10080 => '1 Woche',
    _ when before % (24 * 60) == 0 => '${before ~/ (24 * 60)} Tage',
    _ => '$before Minuten',
  };
  if (timed) return span == null ? 'Zur Uhrzeit' : '$span vorher';
  return span == null ? 'Am Tag um 9:00' : '$span vorher um 9:00';
}

/// Fragt nach der Erinnerung in Minuten vorher, -1 heißt keine.
Future<int?> pickReminder(BuildContext context, Task task) => openSheet<int>(
  context,
  Builder(
    builder: (context) {
      final timed = task.minutes != null;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SheetTitle('Wann erinnern?'),
          _Line(
            key: const Key('remind-none'),
            icon: Icons.notifications_off_outlined,
            label: 'Nicht erinnern',
            selected: task.remind == null,
            onTap: () => Navigator.pop(context, -1),
          ),
          for (final before in _reminders)
            if (timed || before == 0 || before >= 24 * 60)
              _Line(
                key: Key('remind-$before'),
                icon: Icons.notifications_outlined,
                label: remindLabel(before, timed: timed),
                selected: task.remind == before,
                onTap: () => Navigator.pop(context, before),
              ),
          const SizedBox(height: 6),
          Text(
            'Simul erinnert, solange es läuft, auch im Hintergrund. Ist es ganz '
            'beendet, kommt die Erinnerung beim nächsten Öffnen, höchstens zwölf '
            'Stunden später.',
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
        ],
      );
    },
  ),
);
