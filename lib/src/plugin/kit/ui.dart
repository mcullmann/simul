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

/// Öffnet ein Blatt von unten, in den Farben des Bereichs.
Future<T?> openSheet<T>(BuildContext context, Widget sheet) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 620),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(child: sheet),
      ),
    );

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

/// Lädt [userId] ein. Wer einmal ausgeschlossen wurde, kommt nur nach einer
/// Rückfrage zurück; dann ruft es [invite] noch einmal mit `pardon` auf.
Future<bool> attemptInvite(
  BuildContext context,
  String userId,
  Future<void> Function({required bool pardon}) invite, {
  String from = '',
}) async {
  final done = 'Eingeladen: $userId';
  var excluded = false;
  final sent = await attempt(context, () async {
    try {
      await invite(pardon: false);
    } on ExcludedException {
      excluded = true;
    }
  });
  if (!excluded) {
    if (sent && context.mounted) showNote(context, done);
    return sent;
  }
  if (!context.mounted) return false;
  final sure = await confirm(
    context,
    title: 'Wieder einladen?',
    text:
        '$userId wurde ${from.isEmpty ? '' : 'aus $from '}ausgeschlossen. Mit '
        'der Einladung endet das.',
    action: 'Wieder einladen',
  );
  if (!sure || !context.mounted) return false;
  return attempt(context, () => invite(pardon: true), done: done);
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

/// Eine ruhige Fläche für einen Eintrag oder zusammengehörende Angaben.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    this.title,
    this.hint,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
  });

  final String? title;
  final String? hint;
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title case final title?)
                    Text(
                      title,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (hint case final hint?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        hint,
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                  if (title != null || hint != null) const SizedBox(height: 14),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ob die Schrift so groß eingestellt ist, dass nebeneinander kein Platz mehr
/// ist.
bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 14;

/// Zwei bis vier Ansichten derselben Seite, nebeneinander zum Umschalten, bei
/// großer Schrift untereinander.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.keyOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final ValueChanged<T> onSelected;
  final Key Function(T value)? keyOf;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.controlRadius);
    return Material(
      color: skin.surface,
      borderRadius: radius,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: hasLargeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final value in values) _segment(context, value),
                ],
              )
            : Row(
                children: [
                  for (final value in values)
                    Expanded(child: _segment(context, value)),
                ],
              ),
      ),
    );
  }

  Widget _segment(BuildContext context, T value) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.controlRadius);
    return Semantics(
      selected: value == selected,
      button: true,
      child: Material(
        color: value == selected ? skin.accent : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: keyOf?.call(value),
          borderRadius: radius,
          onTap: () => onSelected(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
            child: Text(
              label(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: value == selected ? skin.onAccent : skin.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ob die Schrift so groß eingestellt ist, dass nebeneinander nichts mehr passt.
bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;

/// Feste Leiste unten auf einer Seite: links das Nebensächliche, rechts das, was
/// man hier tut.
class BottomActions extends StatelessWidget {
  const BottomActions({
    super.key,
    required this.primary,
    this.secondary,
    this.note,
    this.width = 680,
  });

  final Widget primary;
  final Widget? secondary;

  /// Steht statt [secondary] links, etwa was noch fehlt.
  final String? note;
  final double width;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final left = switch (note) {
      final note? => Text(note, style: TextStyle(color: skin.textMuted)),
      null => secondary,
    };
    return Material(
      color: skin.background,
      shape: Border(top: BorderSide(color: skin.divider)),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: EdgeInsets.symmetric(
              horizontal: sideMargin(box.maxWidth, width),
              vertical: 10,
            ),
            // Bei großer Schrift ist nebeneinander kein Platz.
            child: hasLargeText(context)
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [?left, primary],
                  )
                : Row(
                    spacing: 12,
                    children: [
                      if (left != null) Expanded(child: left),
                      Expanded(child: primary),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Angaben mit Bezeichnung links und Wert rechts. Leere fehlen.
class Details extends StatelessWidget {
  const Details(this.rows, {super.key});

  final List<(String, String?)> rows;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    // Bei großer Schrift brächen die Bezeichnungen mitten im Wort um.
    final stacked = hasLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in rows)
          if (value != null && value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: TextStyle(color: skin.textMuted)),
                        Text(value, style: TextStyle(color: skin.text)),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 140,
                          child: Text(
                            label,
                            style: TextStyle(color: skin.textMuted),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            value,
                            style: TextStyle(color: skin.text),
                          ),
                        ),
                      ],
                    ),
            ),
      ],
    );
  }
}

/// Steht, wo ein Bild fehlt: ein ruhiges Symbol auf neutraler Fläche.
class NoPicture extends StatelessWidget {
  const NoPicture({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.skin.surfaceRaised,
    child: LayoutBuilder(
      builder: (context, box) => Center(
        child: Icon(
          icon,
          size: (box.biggest.shortestSide * 0.28).clamp(18, 56),
          color: context.skin.textMuted,
        ),
      ),
    ),
  );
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

/// Ein kurzes Merkmal. [strong] hebt in der Farbe des Bereichs hervor.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.icon, this.color, this.strong = false});

  final String text;
  final IconData? icon;

  /// Nur, wo die Farbe etwas bedeutet, etwa `skin.danger` für „Dringend“.
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final tint = color ?? (strong ? skin.accent : null);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: tint?.withValues(alpha: 0.14) ?? skin.surfaceRaised,
        borderRadius: BorderRadius.circular(skin.controlRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: tint ?? skin.textMuted),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: EmojiText(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tint ?? skin.text,
                fontSize: 14,
                fontWeight: tint == null ? FontWeight.w400 : FontWeight.w600,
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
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
                    color: skin.accent,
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
