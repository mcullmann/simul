import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart' show dayCode;
import '../../plugin/kit/kit.dart';
import 'pickers.dart';
import 'quick.dart';
import 'store.dart';
import 'task.dart';

/// Hebt hervor, was in der Eingabe erkannt wurde.
class QuickController extends TextEditingController {
  List<Part> parts = const [];
  Color? tint;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final spans = <TextSpan>[];
    var at = 0;
    for (final part in parts) {
      if (part.start < at || part.end > text.length) continue;
      spans
        ..add(TextSpan(text: text.substring(at, part.start)))
        ..add(
          TextSpan(
            text: text.substring(part.start, part.end),
            style: TextStyle(color: tint, fontWeight: FontWeight.w600),
          ),
        );
      at = part.end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }
}

/// Die Eingabe unten auf jeder Seite: eine Zeile, ein Tippen, fertig. Sie bleibt
/// offen für die nächste.
class QuickAdd extends StatefulWidget {
  const QuickAdd({
    super.key,
    required this.store,
    required this.focus,
    this.list,
    this.day,
  });

  final TaskStore store;
  final FocusNode focus;

  /// Die Liste, in der man gerade ist. Sonst der Eingang.
  final TaskList? list;

  /// Der Tag, der ohne andere Angabe gilt.
  final DateTime? day;

  @override
  State<QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<QuickAdd> {
  final _text = QuickController();
  final _ignored = <String>{};
  String? _chosen;
  bool _withDay = true;
  bool _busy = false;

  TaskStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_update);
  }

  @override
  void didUpdateWidget(QuickAdd old) {
    super.didUpdateWidget(old);
    if (old.focus == widget.focus) return;
    old.focus.removeListener(_update);
    widget.focus.addListener(_update);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_update);
    _text.dispose();
    super.dispose();
  }

  void _update() {
    if (mounted) setState(() {});
  }

  TaskList get _base {
    final chosen = _chosen == null ? null : _store.list(_chosen!);
    final list = chosen ?? widget.list ?? _store.inbox;
    return list.canWrite ? list : _store.inbox;
  }

  Quick _parse() {
    final quick = parseQuick(
      _text.text,
      now: _store.now,
      lists: [
        for (final list in _store.lists)
          if (list.canWrite) list.name,
      ],
      people: [
        for (final list in _store.lists)
          for (final member in _store.members(list))
            if (!member.invited) shortName(member.user),
      ],
      ignored: _ignored,
    );
    return quick;
  }

  TaskList _target(Quick quick) => quick.list == null
      ? _base
      : _store.lists.firstWhere(
          (l) => l.canWrite && l.name == quick.list,
          orElse: () => _base,
        );

  Fields _fields(Quick quick, TaskList target) {
    final day = quick.day ?? (_withDay ? widget.day : null);
    final who = _store
        .members(target)
        .where((m) => shortName(m.user) == quick.who)
        .firstOrNull;
    return {
      F.title: quick.title,
      if (day != null) F.day: dayCode(day),
      F.minutes: ?quick.minutes,
      // Eine Uhrzeit nennt, wer erinnert werden will.
      if (quick.minutes != null) F.remind: 0,
      F.rule: ?quick.rule?.toJson(),
      if (quick.priority > 0) F.priority: quick.priority,
      if (quick.tags.isNotEmpty) F.tags: quick.tags,
      F.who: ?who?.user.id,
    };
  }

  Future<void> _add() async {
    final quick = _parse();
    if (quick.title.isEmpty || _busy) return;
    if (quick.title.runes.length > Task.maxTitle) {
      showNote(context, 'Der Titel ist zu lang. Eine Notiz fasst mehr.');
      return;
    }
    final target = _target(quick);
    final (text, ignored) = (_text.text, {..._ignored});
    setState(() {
      _busy = true;
      _text.clear();
      _ignored.clear();
    });
    widget.focus.requestFocus();
    final done = await attempt(
      context,
      () => _store.add(target, _fields(quick, target)),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!done && _text.text.isEmpty) {
        _text.text = text;
        _ignored.addAll(ignored);
      }
    });
  }

  String _label(Part part, Quick quick) => switch (part.kind) {
    PartKind.day when quick.day != null => showDayNear(quick.day!, _store.now),
    PartKind.time => '${showMinutes(quick.minutes!)} Uhr',
    PartKind.rule => quick.rule!.label,
    PartKind.priority => 'Priorität ${priorityNames[quick.priority]}',
    _ => part.text,
  };

  /// Was zu einem angefangenen `+`, `#` oder `@` passt.
  List<String> _suggestions() {
    final end = _text.selection.isValid
        ? _text.selection.end
        : _text.text.length;
    final match = RegExp(r'(?:^|\s)([+#@])([^\s+#@]*)$')
        .firstMatch(_text.text.substring(0, end));
    if (match == null) return const [];
    final start = match[2]!.toLowerCase();
    final names = switch (match[1]) {
      '+' => [
        for (final list in _store.lists)
          if (list.canWrite) list.name,
      ],
      '#' => _store.tags,
      _ => [
        for (final member in _store.members(_base))
          if (!member.invited) shortName(member.user),
      ],
    };
    return [
      for (final name in names)
        if (name.toLowerCase().startsWith(start) && name.toLowerCase() != start)
          '${match[1]}$name',
    ].take(6).toList();
  }

  void _complete(String name) {
    final end = _text.selection.isValid
        ? _text.selection.end
        : _text.text.length;
    final start = _text.text.lastIndexOf(name[0], end - 1);
    final text = '${_text.text.substring(0, start)}$name ';
    _text.value = TextEditingValue(
      text: '$text${_text.text.substring(end).trimLeft()}',
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.focus.requestFocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final quick = _parse();
    _text
      ..parts = quick.parts
      ..tint = skin.accent;
    final target = _target(quick);
    final open = widget.focus.hasFocus || _text.text.isNotEmpty;
    final day = widget.day;
    final suggestions = open ? _suggestions() : const <String>[];
    final now = _store.now;
    return Material(
      color: skin.background,
      shape: Border(top: BorderSide(color: skin.divider)),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: EdgeInsets.symmetric(
              horizontal: sideMargin(box.maxWidth, 680),
              vertical: 10,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (open)
                  // Tippen auf ein Feld hier soll die Tastatur nicht schließen.
                  TextFieldTapRegion(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 8,
                          children: [
                            for (final name in suggestions)
                              ActionChip(
                                key: Key('suggest-$name'),
                                label: Text(name),
                                onPressed: () => _complete(name),
                              ),
                            if (suggestions.isEmpty) ...[
                              ActionChip(
                                key: const Key('quick-target'),
                                avatar: Icon(listIcon(target), size: 18),
                                label: Text(
                                  target.isRemote
                                      ? '${target.name} (Vikunja)'
                                      : target.name,
                                ),
                                tooltip: 'Liste wählen',
                                onPressed: () async {
                                  final list = await pickList(
                                    context,
                                    store: _store,
                                    selected: target,
                                  );
                                  if (list == null || !mounted) return;
                                  setState(() => _chosen = list.id);
                                  widget.focus.requestFocus();
                                },
                              ),
                              if (day != null && quick.day == null && _withDay)
                                InputChip(
                                  key: const Key('quick-day'),
                                  label: Text(showDayNear(day, now)),
                                  deleteButtonTooltipMessage: 'Ohne Tag',
                                  onDeleted: () =>
                                      setState(() => _withDay = false),
                                ),
                              for (final part in quick.parts)
                                if (part.kind != PartKind.list)
                                  InputChip(
                                    key: Key('part-${part.kind.name}'),
                                    label: Text(_label(part, quick)),
                                    deleteButtonTooltipMessage:
                                        '„${part.text}“ gehört zum Titel',
                                    onDeleted: () =>
                                        setState(() => _ignored.add(part.text)),
                                  ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                TextField(
                  key: const Key('quick-text'),
                  controller: _text,
                  focusNode: widget.focus,
                  textInputAction: TextInputAction.done,
                  onChanged: (text) => setState(() {
                    if (text.isEmpty) {
                      _ignored.clear();
                      _withDay = true;
                    }
                  }),
                  onSubmitted: (_) => _add(),
                  // Das Feld bleibt nach der Eingabe offen.
                  onEditingComplete: () {},
                  decoration: InputDecoration(
                    hintText: open
                        ? 'Müll morgen 18 Uhr #haus'
                        : 'Neue Aufgabe',
                    prefixIcon: const Icon(Icons.add),
                    suffixIcon: _text.text.trim().isEmpty
                        ? null
                        : IconButton(
                            key: const Key('quick-add'),
                            tooltip: 'Hinzufügen',
                            onPressed: _add,
                            icon: Icon(
                              Icons.arrow_upward_rounded,
                              color: skin.accent,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
