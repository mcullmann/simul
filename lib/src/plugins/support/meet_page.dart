import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'group_page.dart';
import 'meet.dart';
import 'post_page.dart';
import 'store.dart';

/// Die nächsten Treffen einer Gruppe.
List<Widget> meetList(
  BuildContext context,
  SupportStore store,
  PluginBoard group,
) {
  // Von einer Reihe reichen die nächsten drei.
  final shown = <String, int>{};
  final all = [
    for (final when in store.nextMeets(group.id))
      if ((shown[when.meet.id] = (shown[when.meet.id] ?? 0) + 1) <= 3) when,
  ];
  // Eine Reihe kommt als Ganzes in den Kalender, das steht nur einmal da.
  final first = <String, MeetDay>{};
  for (final when in all) {
    if (!when.meet.value.isOff(when.day)) {
      first.putIfAbsent(when.meet.id, () => when);
    }
  }
  return [
    for (final when in all)
      _MeetTile(
        key: Key('meet-${when.meet.key}-${dayCode(when.day)}'),
        store: store,
        when: when,
        savable: store.host.canSaveFile && first[when.meet.id] == when,
      ),
    if (all.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: EmptyHint(
          icon: Icons.event_outlined,
          text: store.mayLead(group, store.host.me.id)
              ? 'Wann trefft ihr euch, vor Ort oder per Video?'
              : 'Gerade ist kein Treffen geplant',
        ),
      ),
  ];
}

class _MeetTile extends StatelessWidget {
  const _MeetTile({
    super.key,
    required this.store,
    required this.when,
    required this.savable,
  });

  final SupportStore store;
  final MeetDay when;

  /// Ob es hier in den Kalender geht.
  final bool savable;

  Meet get _meet => when.meet.value;

  Future<void> _answer(BuildContext context, bool yes) async {
    if (!await ensureAlias(context, store, when.meet.boardId)) return;
    if (!context.mounted) return;
    await attempt(context, () => store.setComing(when, yes));
  }

  Future<void> _cancel(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'An diesem Tag absagen?',
      text:
          'Am ${showDay(when.day, now: store.now)} steht dann „fällt aus“. '
          'Die anderen Tage bleiben.',
      action: 'Absagen',
    );
    if (!sure || !context.mounted) return;
    await attempt(
      context,
      () =>
          store.saveMeet(when.meet.boardId, _meet.without(when.day), when.meet),
    );
  }

  Future<void> _toCalendar(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'In deinen Kalender?',
      text:
          'Die Datei enthält nur „Termin“ und die Zeit, weder Gruppe noch Ort. '
          'Den Kalender können andere Apps lesen, oft auch eine Cloud. '
          'Änderungen und Absagen kommen dort nicht von selbst an.',
      action: 'Speichern',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () async {
      final path = await store.saveCalendar(when);
      if (path != null && context.mounted) {
        showNote(context, 'Gespeichert: $path');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final off = _meet.isOff(when.day);
    final (own, all) = (store.comes(when), store.coming(when));
    final names = [
      for (final answer in all)
        if (answer.value.yes && !answer.isOwn)
          store.nameOf(answer.boardId, answer.sender.id, answer.value.alias),
      if (own ?? false) 'du',
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${showWhen(_meet.startOn(when.day), store.now)} bis '
            '${showTime(_meet.endOn(when.day))}',
            style: TextStyle(
              color: skin.accent,
              fontWeight: FontWeight.w700,
              decoration: off ? TextDecoration.lineThrough : null,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _meet.title,
            style: TextStyle(
              color: skin.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (_meet.rhythm != Rhythm.once) Facts([_meet.rhythmText]),
          if (off) ...[
            const SizedBox(height: 8),
            const Tag('Fällt aus', icon: Icons.event_busy_outlined),
          ] else ...[
            if (_meet.place.isNotEmpty) ...[
              const SizedBox(height: 8),
              SelectableText(_meet.place, style: TextStyle(color: skin.text)),
            ],
            if (_meet.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              EmojiText(
                _meet.note,
                style: TextStyle(color: skin.text, height: 1.4),
              ),
            ],
            const SizedBox(height: 12),
            Choices<bool>(
              values: const [true, false],
              selected: (yes) => yes == own,
              label: (yes) => yes ? 'Ich komme' : 'Ich kann nicht',
              keyOf: (yes) =>
                  Key('coming-${when.meet.key}-${dayCode(when.day)}-$yes'),
              onTap: (yes) => _answer(context, yes),
            ),
            if (names.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Dabei: ${names.join(', ')}',
                style: TextStyle(color: skin.textMuted),
              ),
            ],
            if (savable) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                key: Key('calendar-${when.meet.key}-${dayCode(when.day)}'),
                onPressed: () => _toCalendar(context),
                icon: const Icon(Icons.event_available_outlined),
                label: const Text('In den Kalender'),
              ),
            ],
          ],
          EntryHead(
            store: store,
            entry: when.meet,
            alias: '',
            own: [
              (
                Icons.edit_outlined,
                'Bearbeiten',
                () => openPage<bool>(
                  context,
                  MeetEditor(
                    store: store,
                    boardId: when.meet.boardId,
                    entry: when.meet,
                  ),
                ),
              ),
              if (!off && _meet.rhythm != Rhythm.once)
                (
                  Icons.event_busy_outlined,
                  'An diesem Tag absagen',
                  () => _cancel(context),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class MeetEditor extends StatefulWidget {
  const MeetEditor({
    super.key,
    required this.store,
    required this.boardId,
    this.entry,
  });

  final SupportStore store;
  final String boardId;
  final Entry<Meet>? entry;

  @override
  State<MeetEditor> createState() => _MeetEditorState();
}

class _MeetEditorState extends State<MeetEditor> {
  late final Meet? _old = widget.entry?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _place = TextEditingController(text: _old?.place);
  late final _note = TextEditingController(text: _old?.note);
  late DateTime? _day = _old?.day;
  late int? _minutes = _old?.minutes;
  late int _length = _old?.length ?? 90;
  late Rhythm _rhythm = _old?.rhythm ?? Rhythm.once;

  @override
  void dispose() {
    for (final field in [_title, _place, _note]) {
      field.dispose();
    }
    super.dispose();
  }

  Meet? get _meet =>
      _title.text.trim().isEmpty || _day == null || _minutes == null
      ? null
      : Meet(
          title: _title.text.trim(),
          day: dayOf(_day!),
          minutes: _minutes!,
          length: _length,
          rhythm: _rhythm,
          place: _place.text.trim(),
          note: _note.text.trim(),
          off: _old?.off ?? const {},
        );

  @override
  Widget build(BuildContext context) {
    final meet = _meet;
    return FormPage(
      title: _old == null ? 'Neues Treffen' : 'Treffen bearbeiten',
      action: 'Speichern',
      missing: meet == null
          ? 'Es fehlen noch Titel, Tag oder Uhrzeit.'
          : !meet.isAhead(widget.store.now)
          ? 'Der Termin ist schon vorbei.'
          : null,
      onSave: (context) => attempt(
        context,
        () => widget.store.saveMeet(widget.boardId, meet!, widget.entry),
      ),
      children: [
        FormText(
          key: const Key('meet-title'),
          controller: _title,
          label: 'Was',
          hint: 'Gesprächsrunde',
          onChanged: (_) => setState(() {}),
        ),
        DayTimeField(
          keyName: 'meet',
          day: _day,
          minutes: _minutes,
          now: widget.store.now,
          // Eine laufende Reihe hat früher begonnen.
          first: _old?.day.isBefore(widget.store.now) ?? false
              ? _old!.day
              : null,
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        const Heading('Wie lange?'),
        Choices(
          values: {60, 90, 120, _length},
          selected: (length) => length == _length,
          label: (length) => '$length Minuten',
          keyOf: (length) => Key('meet-length-$length'),
          onTap: (length) => setState(() => _length = length),
        ),
        const Heading('Wie oft?'),
        Choices(
          values: Rhythm.values,
          selected: (rhythm) => rhythm == _rhythm,
          label: (rhythm) => rhythm.label,
          keyOf: (rhythm) => Key('meet-rhythm-${rhythm.name}'),
          onTap: (rhythm) => setState(() => _rhythm = rhythm),
        ),
        if (meet != null && _rhythm == Rhythm.monthly)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              meet.rhythmText,
              style: TextStyle(color: context.skin.textMuted),
            ),
          ),
        FormText(
          key: const Key('meet-place'),
          controller: _place,
          label: 'Wo',
          hint: 'Adresse oder Link zur Videorunde',
          maxLength: 300,
          lines: 2,
        ),
        FormText(
          controller: _note,
          label: 'Gut zu wissen',
          hint: 'Barrierefrei, Klingel „Beratung“',
          maxLength: 1000,
          lines: 5,
        ),
      ],
    );
  }
}
