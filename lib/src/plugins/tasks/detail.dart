import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'parts.dart';
import 'pickers.dart';
import 'store.dart';
import 'task.dart';

/// Alles zu einer Aufgabe. Angaben, die fehlen, stehen unten zum Hinzufügen. Was
/// man ändert, gilt sofort.
class TaskDetail extends StatefulWidget {
  const TaskDetail({
    super.key,
    required this.store,
    required this.taskId,
    this.onClose,
  });

  final TaskStore store;
  final String taskId;

  /// Steht die Seite daneben, schließt das sie. `null`: Sie ist ein Blatt.
  final VoidCallback? onClose;

  @override
  State<TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetail> {
  late Task _task = widget.store.task(widget.taskId)!;
  late final _title = TextEditingController(text: _task.title);
  late final _note = TextEditingController(text: _task.note);
  final _step = TextEditingController();
  final _stepFocus = FocusNode();
  final _titleFocus = FocusNode();
  final _noteFocus = FocusNode();
  late bool _showNote = _task.note.isNotEmpty;
  bool _showSteps = false;
  bool _mayRestyle = false;
  Timer? _typing;
  late String _titleBase = _task.title;
  late String _noteBase = _task.note;
  int _saving = 0;

  TaskStore get _store => widget.store;
  bool get _canWrite => _task.list.canWrite;

  @override
  void initState() {
    super.initState();
    _store.addListener(_update);
    _titleFocus.addListener(_save);
    _noteFocus.addListener(_save);
  }

  void _update() {
    final next = _store.task(widget.taskId);
    if (next == null || !mounted) return;
    setState(() {
      _task = next;
      // Beim Senden meldet sich auch ein Fehlschlag mit dem alten Stand.
      if (_saving > 0) return;
      if (!_titleTyped) _follow(_title, _titleBase = next.title);
      if (!_noteTyped) _follow(_note, _noteBase = next.note);
    });
  }

  /// Übernimmt einen neuen Stand, ohne die Schreibmarke zu verlieren.
  static void _follow(TextEditingController field, String text) {
    if (field.text.trim() == text.trim()) return;
    field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: min(max(0, field.selection.end), text.length),
      ),
    );
  }

  @override
  void dispose() {
    _store.removeListener(_update);
    _typing?.cancel();
    _saveNow();
    for (final part in [
      _title,
      _note,
      _step,
      _stepFocus,
      _titleFocus,
      _noteFocus,
    ]) {
      part.dispose();
    }
    super.dispose();
  }

  void _typed() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 900), _save);
  }

  static String _oneLine(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');

  // Verglichen wird mit dem Text, an dem jemand zu schreiben begann. Sonst
  // stellte schon das Verlassen des Feldes einen alten Stand wieder her.
  bool get _titleTyped => _oneLine(_title.text) != _oneLine(_titleBase);
  bool get _noteTyped => _note.text.trim() != _noteBase.trim();

  /// Was getippt wurde und was dabei zu sehen war.
  ({Fields set, Fields base}) _written() {
    final title = _oneLine(_title.text);
    var note = _note.text.trim();
    final theirs = _task.note.trim();
    final seen = _noteBase.trim();
    if (_noteTyped &&
        !_task.list.isRemote &&
        theirs != seen &&
        theirs.isNotEmpty &&
        !note.contains(theirs)) {
      // Jemand hat die Notiz zugleich geändert. Vikunja fragt dann nach, hier
      // bleiben beide Fassungen stehen.
      note = '$note\n\nAndere Fassung:\n$theirs';
    }
    return (
      set: {
        if (_titleTyped && title.isNotEmpty) F.title: title,
        if (_noteTyped) F.note: note.isEmpty ? null : note,
      },
      base: {
        if (_titleTyped) F.title: _titleBase,
        if (_noteTyped) F.note: seen.isEmpty ? null : seen,
      },
    );
  }

  Future<void> _save() async {
    if (!mounted) return;
    final (:set, :base) = _written();
    if (set.isEmpty) return;
    final (title, note) = (_titleBase, _noteBase);
    if (set[F.title] case final String title) _titleBase = title;
    if (set.containsKey(F.note)) {
      _noteBase = set[F.note] as String? ?? '';
      _follow(_note, _noteBase);
    }
    _saving++;
    final done = await attempt(
      context,
      () => _store.change(_task, set, base: base),
    );
    _saving--;
    if (!done) {
      _titleBase = title;
      _noteBase = note;
    }
    _update();
  }

  /// Beim Schließen, dann ist kein Platz mehr für eine Meldung.
  void _saveNow() {
    final (:set, :base) = _written();
    if (set.isEmpty || !_canWrite || _task.gone != null || _store.isClosed) {
      return;
    }
    final task = _task;
    scheduleMicrotask(
      () => _store
          .change(task, set, base: base)
          .then((_) {}, onError: (Object _) {}),
    );
  }

  Future<void> _change(Fields fields) =>
      attempt(context, () => _store.change(_task, fields));

  void _close() {
    if (widget.onClose case final close?) {
      close();
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _when() async {
    final when = await pickWhen(context, store: _store, task: _task);
    if (when == null || !mounted) return;
    await attempt(context, () => _store.plan(_task, when.day, when.minutes));
  }

  Future<void> _rule() async {
    final chosen = await pickRule(context, task: _task, now: _store.now);
    if (chosen == null || !mounted) return;
    final rule = chosen.rule;
    await _change({
      F.rule: rule?.toJson(),
      if (rule != null && _task.day == null)
        ...whenFields(rule.first(_store.now), _task.minutes),
    });
  }

  Future<void> _remind() async {
    final before = await pickReminder(context, _task);
    if (before == null || !mounted) return;
    await _change({
      F.remind: before < 0 ? null : before,
      if (_task.day == null && before >= 0)
        ...whenFields(dayOf(_store.now), null),
    });
  }

  Future<void> _tags() async {
    final text = await askText(
      context,
      title: 'Schlagwörter',
      action: 'Übernehmen',
      label: 'Getrennt durch Leerzeichen',
      hint: 'garten wichtig',
      initial: _task.tags.join(' '),
      maxLength: 200,
      lines: 1,
      required: false,
    );
    if (text == null || !mounted) return;
    final tags = {
      for (final tag in text.split(RegExp(r'[\s,]+')))
        if (tag.replaceFirst('#', '') case final name when name.isNotEmpty)
          name,
    };
    await _change({F.tags: tags.isEmpty ? null : tags.toList()});
  }

  Future<void> _addStep() async {
    final text = _step.text.trim();
    if (text.isEmpty) return;
    _step.clear();
    _stepFocus.requestFocus();
    final done = await attempt(
      context,
      () => _store.add(_task.list, {F.title: text, F.parent: _task.key}),
    );
    if (!done && mounted && _step.text.isEmpty) _step.text = text;
  }

  Future<void> _move() async {
    final list = await pickList(context, store: _store, task: _task);
    if (list == null || list.id == _task.list.id || !mounted) return;
    if (!await confirmMove(context, _task, list) || !mounted) return;
    final moved = await act(context, () => _store.move(_task, list));
    if (moved && mounted) _close();
  }

  Future<void> _drop() async {
    if (await act(context, () => _store.drop(_task)) && mounted) _close();
  }

  Future<void> _tick() async {
    final open = _task.isOpen;
    if (await act(context, () => _store.tick(_task)) && open && mounted) {
      if (_task.rule == null) _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final task = _task;
    final steps = _store.steps(task);
    final members = [
      for (final m in _store.members(task.list))
        if (!m.invited) m,
    ];
    final who = members.where((m) => m.user.id == task.who).firstOrNull;
    final timed = task.minutes != null;
    final showSteps = steps.isNotEmpty || _showSteps;
    final now = _store.now;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TickCircle(
              key: const Key('detail-tick'),
              done: !task.isOpen,
              title: task.title,
              priority: task.priority,
              onTap: _canWrite ? _tick : null,
            ),
            Expanded(
              child: TextField(
                key: const Key('detail-title'),
                controller: _title,
                focusNode: _titleFocus,
                readOnly: !_canWrite || !task.canEditText,
                minLines: 1,
                maxLines: 4,
                maxLength: Task.maxTitle,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _typed(),
                onSubmitted: (_) => _save(),
                style: TextStyle(
                  color: skin.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  hintText: 'Titel',
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                  isDense: true,
                ),
              ),
            ),
            if (_canWrite)
              PopupMenuButton<VoidCallback>(
                key: const Key('detail-menu'),
                tooltip: 'Mehr',
                onSelected: (run) => run(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('detail-move'),
                    value: _move,
                    child: const MenuLine(
                      Icons.drive_file_move_outlined,
                      'In andere Liste',
                    ),
                  ),
                  PopupMenuItem(
                    key: const Key('detail-drop'),
                    value: _drop,
                    child: const MenuLine(Icons.delete_outline, 'Löschen'),
                  ),
                ],
              ),
            if (widget.onClose != null)
              IconButton(
                key: const Key('detail-close'),
                tooltip: 'Schließen',
                onPressed: _close,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (task.day case final day?)
          _Fact(
            key: const Key('fact-when'),
            icon: Icons.event_outlined,
            text: [
              showDayNear(day, now),
              if (timed) '${showMinutes(task.minutes!)} Uhr',
            ].join(', '),
            strong: task.isLate(now),
            onTap: _canWrite ? _when : null,
            onClear: _canWrite
                ? () => attempt(context, () => _store.plan(task, null))
                : null,
          ),
        if (task.rule != null || task.otherRule != null)
          _Fact(
            key: const Key('fact-rule'),
            icon: Icons.repeat,
            text:
                task.rule?.label ?? '${task.otherRule} (in Vikunja festgelegt)',
            onTap: _canWrite ? _rule : null,
            onClear: _canWrite && task.rule != null
                ? () => _change({F.rule: null})
                : null,
          ),
        if (task.remind case final remind?)
          _Fact(
            key: const Key('fact-remind'),
            icon: Icons.notifications_outlined,
            text: remindLabel(remind, timed: timed),
            onTap: _canWrite ? _remind : null,
            onClear: _canWrite ? () => _change({F.remind: null}) : null,
          ),
        if (task.priority > 0)
          _Fact(
            key: const Key('fact-priority'),
            icon: Icons.flag_outlined,
            text: 'Priorität: ${priorityNames[task.priority]}',
            onTap: _canWrite ? _priority : null,
            onClear: _canWrite ? () => _change({F.priority: null}) : null,
          ),
        if (task.tags.isNotEmpty)
          _Fact(
            key: const Key('fact-tags'),
            icon: Icons.tag,
            text: task.tags.join(', '),
            onTap: _canWrite ? _tags : null,
            onClear: _canWrite ? () => _change({F.tags: null}) : null,
          ),
        if (who != null || task.assigned.isNotEmpty)
          _Fact(
            key: const Key('fact-who'),
            icon: Icons.person_outline,
            text: who == null
                ? task.assigned.join(', ')
                : who.isOwn
                ? 'Du'
                : shortName(who.user),
            onClear: _canWrite && who != null
                ? () => _change({F.who: null})
                : null,
          ),
        if (showSteps) ...[
          Heading(
            'Schritte',
            trailing: Text(
              '${steps.where((s) => !s.isOpen).length} von ${steps.length}',
              style: TextStyle(color: skin.textMuted),
            ),
          ),
          for (final step in steps) _StepRow(store: _store, step: step),
          if (_canWrite)
            TextField(
              key: const Key('step-text'),
              controller: _step,
              focusNode: _stepFocus,
              maxLength: Task.maxTitle,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _addStep(),
              decoration: InputDecoration(
                hintText: 'Schritt hinzufügen',
                counterText: '',
                suffixIcon: IconButton(
                  key: const Key('step-add'),
                  tooltip: 'Hinzufügen',
                  onPressed: _addStep,
                  icon: const Icon(Icons.add),
                ),
              ),
            ),
        ],
        if (_showNote) ...[
          const SizedBox(height: 12),
          if (!task.canEditNote && _canWrite)
            const Notice(
              text:
                  'Diese Notiz ist länger, als Simul sie zeigt. Damit nichts '
                  'verloren geht, lässt sie sich hier nur lesen.',
            )
          else if (task.styledNote && !_mayRestyle && _canWrite)
            Notice(
              text:
                  'Diese Notiz ist in Vikunja gestaltet, etwa mit Fettschrift '
                  'oder Bildern. Beim Ändern bleibt nur der Text.',
              actions: [
                TextButton(
                  key: const Key('note-anyway'),
                  onPressed: () => setState(() => _mayRestyle = true),
                  child: const Text('Trotzdem ändern'),
                ),
              ],
            ),
          TextField(
            key: const Key('detail-note'),
            controller: _note,
            focusNode: _noteFocus,
            readOnly:
                !_canWrite ||
                !task.canEditNote ||
                task.styledNote && !_mayRestyle,
            minLines: 2,
            maxLines: 12,
            maxLength: Task.maxNote,
            onChanged: (_) => _typed(),
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    maxLength != null && currentLength > maxLength * .8
                    ? Text('$currentLength von $maxLength')
                    : null,
            decoration: const InputDecoration(
              labelText: 'Notiz',
              alignLabelWithHint: true,
            ),
          ),
        ],
        if (_canWrite) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, icon, label, missing, run) in [
                ('when', Icons.event_outlined, 'Tag', task.day == null, _when),
                (
                  'rule',
                  Icons.repeat,
                  'Wiederholen',
                  task.rule == null && task.otherRule == null,
                  _rule,
                ),
                (
                  'remind',
                  Icons.notifications_outlined,
                  'Erinnern',
                  task.remind == null,
                  _remind,
                ),
                (
                  'priority',
                  Icons.flag_outlined,
                  'Priorität',
                  task.priority == 0,
                  _priority,
                ),
                ('tags', Icons.tag, 'Schlagwort', task.tags.isEmpty, _tags),
                (
                  'who',
                  Icons.person_outline,
                  'Zuständig',
                  who == null && members.length > 1,
                  () => _who(members),
                ),
                (
                  'steps',
                  Icons.checklist_outlined,
                  'Schritte',
                  !showSteps && task.parent.isEmpty,
                  () {
                    setState(() => _showSteps = true);
                    _stepFocus.requestFocus();
                  },
                ),
                (
                  'note',
                  Icons.notes,
                  'Notiz',
                  !_showNote,
                  () {
                    setState(() => _showNote = true);
                    _noteFocus.requestFocus();
                  },
                ),
              ])
                if (missing)
                  ActionChip(
                    key: Key('add-$key'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    onPressed: run,
                  ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Text(
          [
            task.list.name,
            if (task.list.isRemote)
              'Vikunja „${_store.remoteOf(task.list)?.name ?? ''}“, dort nicht '
                  'Ende-zu-Ende verschlüsselt'
            else
              'Ende-zu-Ende verschlüsselt',
            if (!_canWrite) 'Nur zum Lesen',
            if (task.waiting && task.list.isRemote) 'Änderung wartet',
          ].join(' · '),
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
      ],
    );
  }

  Future<void> _priority() async {
    final chosen = await openSheet<int>(
      context,
      Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Heading('Priorität'),
            for (var i = priorityNames.length - 1; i >= 0; i--)
              ListTile(
                key: Key('priority-$i'),
                contentPadding: EdgeInsets.zero,
                title: Text(priorityNames[i]),
                selected: i == _task.priority,
                onTap: () => Navigator.pop(context, i),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await _change({F.priority: chosen == 0 ? null : chosen});
  }

  Future<void> _who(List<PluginMember> members) async {
    final chosen = await openSheet<String>(
      context,
      Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Heading('Wer übernimmt es?'),
            for (final member in members)
              ListTile(
                key: Key('who-${member.user.id}'),
                contentPadding: EdgeInsets.zero,
                leading: _store.host.avatar(member.user, size: 36),
                title: Text(member.isOwn ? 'Du' : shortName(member.user)),
                onTap: () => Navigator.pop(context, member.user.id),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) await _change({F.who: chosen});
  }
}

/// Eine Angabe zum Antippen und Entfernen.
class _Fact extends StatelessWidget {
  const _Fact({
    super.key,
    required this.icon,
    required this.text,
    this.onTap,
    this.onClear,
    this.strong = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return InkWell(
      borderRadius: BorderRadius.circular(skin.controlRadius),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Icon(
                icon,
                size: 20,
                color: strong ? skin.danger : skin.textMuted,
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: strong ? skin.danger : skin.text),
              ),
            ),
            if (onClear != null)
              IconButton(
                tooltip: 'Entfernen',
                onPressed: onClear,
                icon: Icon(Icons.close, size: 18, color: skin.textMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.store, required this.step});

  final TaskStore store;
  final Task step;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final write = step.list.canWrite;
    return Row(
      children: [
        TickCircle(
          key: Key('step-tick-${step.title}'),
          done: !step.isOpen,
          title: step.title,
          onTap: write ? () => attempt(context, () => store.tick(step)) : null,
        ),
        Expanded(
          child: EmojiText(
            step.title,
            style: TextStyle(
              color: step.isOpen ? skin.text : skin.textMuted,
              decoration: step.isOpen ? null : TextDecoration.lineThrough,
            ),
          ),
        ),
        if (write)
          IconButton(
            key: Key('step-drop-${step.title}'),
            tooltip: 'Schritt löschen',
            onPressed: () => act(context, () => store.drop(step)),
            icon: Icon(Icons.close, size: 18, color: skin.textMuted),
          ),
      ],
    );
  }
}
