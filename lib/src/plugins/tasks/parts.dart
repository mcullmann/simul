import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'detail.dart';
import 'pickers.dart';
import 'store.dart';
import 'task.dart';

/// Ab dieser Breite stehen die Einzelheiten rechts daneben statt in einem Blatt.
const wideFrom = 900.0;

Duration motion(BuildContext context) => MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 160);

/// Ob die Schrift so groß ist, dass zwei Dinge nicht nebeneinander passen.
bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 14;

/// Führt [action] aus und bietet an, es zurückzunehmen.
Future<bool> act(BuildContext context, Future<Undo> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  final line = MediaQuery.textScalerOf(context).scale(20);
  Undo? undo;
  if (!await attempt(context, () async => undo = await action())) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(undo!.text),
        // Die Eingabe unten bleibt frei.
        margin: EdgeInsets.fromLTRB(16, 0, 16, 64 + line),
        // Mit Knopf bliebe die Leiste sonst stehen.
        persist: false,
        action: SnackBarAction(
          label: 'Rückgängig',
          onPressed: () async {
            try {
              await undo!.run();
            } on PluginException catch (error) {
              messenger.showSnackBar(SnackBar(content: Text(error.message)));
            }
          },
        ),
      ),
    );
  return true;
}

/// Wer etwas offen hat: Die Seiten stellen das Ziel für Einzelheiten.
class TaskScope extends InheritedWidget {
  const TaskScope({
    super.key,
    required this.selected,
    required this.onSelect,
    required super.child,
  });

  /// Kennung der offenen Aufgabe.
  final String? selected;

  /// `null`: schmal, dann öffnet sich ein Blatt.
  final ValueChanged<String?>? onSelect;

  static TaskScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TaskScope>();

  @override
  bool updateShouldNotify(TaskScope old) =>
      old.selected != selected || (old.onSelect == null) != (onSelect == null);
}

void openTask(BuildContext context, TaskStore store, Task task) {
  final select = context.getInheritedWidgetOfExactType<TaskScope>()?.onSelect;
  if (select != null) return select(task.id);
  unawaited(
    openSheet<void>(context, TaskDetail(store: store, taskId: task.id)),
  );
}

/// Ob gerade geschrieben wird. Dann gehören Buchstaben in das Textfeld.
bool isTyping() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context != null &&
      (context.widget is EditableText ||
          context.findAncestorWidgetOfExactType<EditableText>() != null);
}

/// Eine Seite des Bereichs: der Inhalt, unten die Eingabe und auf breiten
/// Fenstern rechts die Einzelheiten.
class TaskFrame extends StatefulWidget {
  const TaskFrame({
    super.key,
    required this.store,
    required this.builder,
    this.bottom,
    this.onNew,
    this.onSearch,
  });

  final TaskStore store;
  final WidgetBuilder builder;
  final Widget? bottom;
  final VoidCallback? onNew;
  final VoidCallback? onSearch;

  @override
  State<TaskFrame> createState() => _TaskFrameState();
}

class _TaskFrameState extends State<TaskFrame> {
  String? _open;

  @override
  void initState() {
    super.initState();
    widget.store.opened();
  }

  @override
  void dispose() {
    widget.store.left();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || isTyping()) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape && _open != null) {
      setState(() => _open = null);
      return KeyEventResult.handled;
    }
    final action = switch (event.character) {
      'n' => widget.onNew,
      '/' => widget.onSearch,
      _ => null,
    };
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _onKey,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= wideFrom;
        return ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
            final open = _open == null ? null : widget.store.task(_open!);
            final shown = wide && open != null && open.gone == null;
            return TaskScope(
              selected: shown ? open.id : null,
              onSelect: wide ? (id) => setState(() => _open = id) : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: Builder(builder: widget.builder)),
                        ?widget.bottom,
                      ],
                    ),
                  ),
                  if (shown)
                    Container(
                      key: const Key('task-side'),
                      width: 380,
                      decoration: BoxDecoration(
                        color: context.skin.surface,
                        border: Border(
                          left: BorderSide(color: context.skin.divider),
                        ),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        child: TaskDetail(
                          key: ValueKey(_open),
                          store: widget.store,
                          taskId: open.id,
                          onClose: () => setState(() => _open = null),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}

/// Titel einer Seite mit der Suche daneben.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.actions = const []});

  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: context.skin.text,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      ...actions,
    ],
  );
}

/// Der Kreis zum Abhaken. Sein Rand nennt die Dringlichkeit, der Text daneben
/// auch.
class TickCircle extends StatelessWidget {
  const TickCircle({
    super.key,
    required this.done,
    required this.title,
    required this.onTap,
    this.priority = 0,
  });

  final bool done;
  final String title;
  final int priority;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final color = done
        ? skin.accent
        : priority >= 4
        ? skin.danger
        : priority == 3
        ? skin.accent
        : skin.textMuted;
    return Semantics(
      checked: done,
      label: title,
      enabled: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: onTap == null ? color.withValues(alpha: .5) : color,
            size: 24,
          ),
        ),
      ),
    );
  }
}

/// Eine Aufgabe in einer Liste.
class TaskRow extends StatefulWidget {
  const TaskRow({
    super.key,
    required this.store,
    required this.task,
    this.showList = true,
    this.showDay = true,
    this.menu = const [],
    this.handle,
  });

  final TaskStore store;
  final Task task;
  final bool showList;
  final bool showDay;

  /// Weitere Einträge im Menü.
  final List<(IconData, String, VoidCallback)> menu;

  /// Griff zum Ziehen.
  final Widget? handle;

  @override
  State<TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<TaskRow> {
  bool _leaving = false;

  TaskStore get _store => widget.store;
  Task get _task => widget.task;

  /// Zeigt den Haken sofort und lässt die Zeile einen Augenblick stehen.
  Future<void> _tick() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final wait = motion(context);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (!mounted) return;
    await act(context, () => _store.tick(_task));
    if (mounted) setState(() => _leaving = false);
  }

  Future<void> _plan() async {
    final day = await pickWhen(context, store: _store, task: _task);
    if (day == null || !mounted) return;
    await act(context, () => _store.plan(_task, day.day, day.minutes));
  }

  void _planOn(int days) => unawaited(
    act(
      context,
      () => _store.plan(_task, addDays(dayOf(_store.now), days), _task.minutes),
    ),
  );

  Future<void> _move() async {
    final list = await pickList(context, store: _store, task: _task);
    if (list == null || !mounted) return;
    if (!await confirmMove(context, _task, list) || !mounted) return;
    await act(context, () => _store.move(_task, list));
  }

  void _drop() => unawaited(act(context, () => _store.drop(_task)));

  Future<void> _menu(Offset at) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final chosen = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final (icon, label, run) in [
          (Icons.today_outlined, 'Heute', () => _planOn(0)),
          (Icons.event_outlined, 'Morgen', () => _planOn(1)),
          (Icons.edit_calendar_outlined, 'Anderer Tag', _plan),
          (Icons.drive_file_move_outlined, 'In andere Liste', _move),
          ...widget.menu,
          (Icons.delete_outline, 'Löschen', _drop),
        ])
          PopupMenuItem(value: run, child: MenuLine(icon, label)),
      ],
    );
    if (mounted) chosen?.call();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || !_task.list.canWrite || isTyping()) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.space) {
      unawaited(_tick());
    } else if (event.logicalKey == LogicalKeyboardKey.delete) {
      _drop();
    } else if (event.character == 'h') {
      _planOn(0);
    } else if (event.character == 'm') {
      _planOn(1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  String get _line {
    final task = _task;
    final now = _store.now;
    final steps = _store.steps(task);
    final parent = _store.parentOf(task);
    final day = task.day;
    final who = _store
        .members(task.list)
        .where((m) => m.user.id == task.who)
        .firstOrNull;
    return [
      if (task.waiting && task.list.isRemote) 'Wartet auf Vikunja',
      if (day != null && (widget.showDay || task.minutes != null))
        [
          if (widget.showDay) showDayNear(day, now),
          if (task.minutes != null) '${showMinutes(task.minutes!)} Uhr',
        ].join(', '),
      ?(task.rule?.label ?? task.otherRule),
      if (steps.isNotEmpty)
        '${steps.where((s) => !s.isOpen).length} von ${steps.length} Schritten',
      if (parent != null) 'Schritt von ${parent.title}',
      if (task.priority >= 3) priorityNames[task.priority],
      if (who != null) who.isOwn ? 'Du' : shortName(who.user),
      ...task.assigned,
      if (widget.showList && !task.list.isInbox) task.list.name,
      if (widget.showList && task.list.isRemote) 'Vikunja',
      for (final tag in task.tags) '#$tag',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final task = _task;
    final canWrite = task.list.canWrite;
    final done = !task.isOpen || _leaving;
    final selected = TaskScope.of(context)?.selected == task.id;
    final line = _line;
    final late = task.isLate(_store.now);
    final row = Material(
      color: selected ? skin.surfaceRaised : Colors.transparent,
      borderRadius: BorderRadius.circular(skin.controlRadius),
      clipBehavior: Clip.antiAlias,
      // Für Vorleser zählt die Beschriftung darunter: Der Rechtsklick meldete
      // sich sonst als zweites Tippen ohne Namen.
      child: GestureDetector(
        excludeFromSemantics: true,
        onSecondaryTapUp: canWrite ? (d) => _menu(d.globalPosition) : null,
        onLongPressStart: canWrite ? (d) => _menu(d.globalPosition) : null,
        child: Semantics(
          container: true,
          onLongPress: canWrite
              ? () {
                  final box = context.findRenderObject()! as RenderBox;
                  unawaited(
                    _menu(box.localToGlobal(box.size.center(Offset.zero))),
                  );
                }
              : null,
          label: [task.title, if (line.isNotEmpty) line].join(', '),
          child: InkWell(
            key: Key('task-${task.title}'),
            onTap: () => openTask(context, _store, task),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TickCircle(
                  key: Key('tick-${task.title}'),
                  done: done,
                  title: task.title,
                  priority: task.priority,
                  onTap: canWrite ? _tick : null,
                ),
                Expanded(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 13, 8, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          EmojiText(
                            task.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: done ? skin.textMuted : skin.text,
                              fontSize: 16,
                              height: 1.3,
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (line.isNotEmpty)
                            Text(
                              line,
                              maxLines: hasLargeText(context) ? 3 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: late && widget.showDay
                                    ? skin.danger
                                    : skin.textMuted,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (task.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 14, 8, 0),
                    child: Icon(
                      Icons.notes,
                      size: 18,
                      color: skin.textMuted,
                      semanticLabel: 'Mit Notiz',
                    ),
                  ),
                ?widget.handle,
              ],
            ),
          ),
        ),
      ),
    );
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _onKey,
      child: canWrite && task.isOpen
          ? Dismissible(
              key: ValueKey('swipe-${task.id}'),
              movementDuration: motion(context),
              background: _swipe(Icons.check, 'Erledigt', true),
              secondaryBackground: _swipe(
                Icons.edit_calendar_outlined,
                'Verschieben',
                false,
              ),
              confirmDismiss: (direction) async {
                if (direction == DismissDirection.startToEnd) {
                  unawaited(_tick());
                } else {
                  unawaited(_plan());
                }
                return false;
              },
              child: row,
            )
          : row,
    );
  }

  Widget _swipe(IconData icon, String label, bool left) {
    final skin = context.skin;
    return Container(
      alignment: left ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: skin.accent.withValues(alpha: .14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon, size: 20, color: skin.accent),
          Text(label, style: TextStyle(color: skin.accent)),
        ],
      ),
    );
  }
}
