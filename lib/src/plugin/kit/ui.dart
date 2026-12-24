import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';

/// Öffnet [page] über dem Bereich, in dessen Farben.
Future<T?> openPage<T>(BuildContext context, Widget page) {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    MaterialPageRoute<T>(builder: (_) => themes.wrap(page)),
  );
}

void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Führt [action] aus und zeigt einen Fehler an. `true`: Es hat geklappt.
Future<bool> attempt(
  BuildContext context,
  FutureOr<void> Function() action, {
  String? done,
}) async {
  try {
    await action();
    if (done != null && context.mounted) showNote(context, done);
    return true;
  } on PluginException catch (error) {
    if (context.mounted) showNote(context, error.message);
    return false;
  }
}

/// Fragt nach, bevor etwas verloren geht oder nach außen geht.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(child: Text(text)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('kit-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Fragt nach einem Text. `null`: abgebrochen.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String action,
  String label = '',
  String hint = '',
  String note = '',
  String initial = '',
  int maxLength = 500,
  int lines = 3,
  bool required = true,
  bool Function(String text)? valid,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(
    title: title,
    action: action,
    label: label,
    hint: hint,
    note: note,
    initial: initial,
    maxLength: maxLength,
    lines: lines,
    valid: (text) =>
        (!required || text.isNotEmpty) && (valid?.call(text) ?? true),
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.action,
    required this.label,
    required this.hint,
    required this.note,
    required this.initial,
    required this.maxLength,
    required this.lines,
    required this.valid,
  });

  final String title;
  final String action;
  final String label;
  final String hint;
  final String note;
  final String initial;
  final int maxLength;
  final int lines;
  final bool Function(String text) valid;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _text.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.note.isNotEmpty) ...[
                Text(
                  widget.note,
                  style: TextStyle(color: context.skin.textMuted),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 6),
              TextField(
                key: const Key('kit-text'),
                controller: _text,
                autofocus: true,
                minLines: 1,
                maxLines: widget.lines,
                maxLength: widget.maxLength,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: widget.label.isEmpty ? null : widget.label,
                  hintText: widget.hint.isEmpty ? null : widget.hint,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('kit-text-ok'),
          onPressed: widget.valid(text)
              ? () => Navigator.pop(context, _text.text.trim())
              : null,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Seitlicher Rand, der den Inhalt auf breiten Fenstern in der Mitte hält.
double sideMargin(double width, double content) =>
    ((width - content) / 2).clamp(16, double.infinity);

/// Eine Seite zum Rollen, deren Inhalt höchstens [width] breit wird.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.width = 680});

  final List<Widget> children;
  final double width;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = sideMargin(box.maxWidth, width);
      return ListView(
        padding: EdgeInsets.fromLTRB(side, 16, side, 96),
        children: children,
      );
    },
  );
}

/// Überschrift eines Abschnitts.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing, this.hint});

  final String text;
  final String? hint;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  text,
                  style: TextStyle(
                    color: context.skin.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hint case final hint?)
                Text(hint, style: TextStyle(color: context.skin.textMuted)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Auswahl aus kurzen Wörtern, eines oder mehrere.
class Choices<T> extends StatelessWidget {
  const Choices({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onTap,
    this.icon,
    this.keyOf,
  });

  final Iterable<T> values;
  final bool Function(T value) selected;
  final String Function(T value) label;
  final ValueChanged<T> onTap;
  final IconData Function(T value)? icon;

  /// Für Tests und Bedienhilfen.
  final Key Function(T value)? keyOf;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        FilterChip(
          key: keyOf?.call(value),
          showCheckmark: false,
          avatar: icon == null ? null : Icon(icon!(value), size: 18),
          label: Text(label(value)),
          selected: selected(value),
          onSelected: (_) => onTap(value),
        ),
    ],
  );
}

/// Ein kurzer Hinweis mit Symbol. [strong] für alles, was schützt.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.title,
    this.strong = false,
    this.actions = const [],
  });

  final String text;
  final String? title;
  final IconData icon;
  final bool strong;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final tint = strong ? skin.danger : skin.accent;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(tint.withValues(alpha: .1), skin.surface),
        borderRadius: BorderRadius.circular(skin.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title case final title?)
                  Text(
                    title,
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(text, style: TextStyle(color: skin.text, height: 1.35)),
                if (actions.isNotEmpty)
                  Wrap(spacing: 8, runSpacing: 4, children: actions),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Eine Fläche für einen Eintrag, auf Wunsch zum Antippen.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.color});

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.cardRadius);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: color ?? skin.surfaceRaised,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }
}

/// Kurze Angaben nebeneinander, getrennt durch Punkte.
class Facts extends StatelessWidget {
  const Facts(this.facts, {super.key, this.lines = 2});

  final Iterable<String?> facts;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final text = facts.nonNulls.where((f) => f.isNotEmpty).join(' · ');
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: context.skin.textMuted, fontSize: 13),
    );
  }
}

/// Eine kleine Marke, etwa „Dringend“.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.icon, this.color});

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final tint = color ?? skin.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color.alphaBlend(tint.withValues(alpha: .14), skin.surface),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: tint),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Der Knopf für das, was man auf einer Seite am häufigsten tut. Er liegt unten
/// über [child].
class WithAction extends StatelessWidget {
  const WithAction({
    super.key,
    required this.child,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.actionKey,
  });

  final Widget child;
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      if (onPressed != null)
        Positioned(
          right: 16,
          bottom: 16,
          child: SafeArea(
            child: FloatingActionButton.extended(
              key: actionKey,
              heroTag: null,
              elevation: 2,
              backgroundColor: context.skin.accent,
              foregroundColor: context.skin.onAccent,
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            ),
          ),
        ),
    ],
  );
}

/// Eine Karte im Gespräch.
class ChatPanel extends StatelessWidget {
  const ChatPanel({
    super.key,
    required this.icon,
    required this.title,
    this.children = const [],
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        border: Border.all(color: skin.divider),
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: skin.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          for (final child in children) ...[const SizedBox(height: 8), child],
        ],
      ),
    );
  }
}
