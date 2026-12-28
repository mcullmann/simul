import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'session.dart';
import 'words.dart';

TextDirection directionOf(String text) =>
    runsLeft(text) ? TextDirection.rtl : TextDirection.ltr;

/// Text in irgendeiner Sprache. Arabisch und Persisch laufen von rechts nach
/// links, sonst stünden Satzzeichen am falschen Ende.
class Spoken extends StatelessWidget {
  const Spoken(this.text, {super.key, this.style, this.align, this.maxLines});

  final String text;
  final TextStyle? style;
  final TextAlign? align;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: directionOf(text),
    child: EmojiText(
      text,
      style: style,
      textAlign: align,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    ),
  );
}

/// Ein verbesserter Satz: Gestrichenes und Neues in einem.
class FixedText extends StatelessWidget {
  const FixedText(this.before, this.after, {super.key});

  final String before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Text.rich(
      TextSpan(
        children: [
          for (final (change, word) in diffWords(before, after))
            TextSpan(
              text: '$word ',
              style: switch (change) {
                Change.same => TextStyle(color: skin.text),
                Change.gone => TextStyle(
                  color: skin.textMuted,
                  decoration: TextDecoration.lineThrough,
                ),
                Change.added => TextStyle(
                  color: skin.accent,
                  fontWeight: FontWeight.w700,
                ),
              },
            ),
        ],
      ),
      textDirection: directionOf(after),
      style: const TextStyle(fontSize: 16, height: 1.4),
      semanticsLabel: 'Statt: $before. Besser: $after',
    );
  }
}

/// Fragt nach einem Wort mit Bedeutung. [from] ist die Nachricht, aus der es
/// stammt: Ihre Wörter stehen zum Antippen da, sie selbst wird zum Beispiel.
Future<WordDraft?> askWord(
  BuildContext context, {
  Iterable<String> offered = const [],
  Word? word,
  String lang = '',
  String from = '',
  String action = 'Speichern',
}) => showDialog<WordDraft>(
  context: context,
  builder: (_) => _WordDialog(
    offered: offered,
    word: word,
    lang: lang,
    from: from,
    action: action,
  ),
);

class _WordDialog extends StatefulWidget {
  const _WordDialog({
    required this.offered,
    required this.word,
    required this.lang,
    required this.from,
    required this.action,
  });

  final Iterable<String> offered;
  final Word? word;
  final String lang;
  final String from;
  final String action;

  @override
  State<_WordDialog> createState() => _WordDialogState();
}

class _WordDialogState extends State<_WordDialog> {
  late final _word = TextEditingController(text: widget.word?.word);
  late final _meaning = TextEditingController(text: widget.word?.meaning);
  late final _example = TextEditingController(
    text: widget.word?.example ?? _cut(widget.from, Word.maxExample),
  );
  late String _lang = widget.word?.lang ?? widget.lang;

  /// Angetippte Wörter der Nachricht, nach ihrer Stelle.
  final _picked = <int>{};
  late final List<String> _parts = [
    // Gekürzt, denn eine fremde Nachricht kann beliebig lang sein.
    for (final part in _cut(widget.from, 2000).split(RegExp(r'\s+')).take(60))
      if (RegExp(r'\p{L}', unicode: true).hasMatch(part))
        part.replaceAll(
          RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true),
          '',
        ),
  ];

  static String _cut(String text, int max) =>
      String.fromCharCodes(text.trim().runes.take(max));

  bool get _isFix => widget.word?.isFix ?? false;

  @override
  void dispose() {
    _word.dispose();
    _meaning.dispose();
    _example.dispose();
    super.dispose();
  }

  void _pick(int i) => setState(() {
    if (!_picked.remove(i)) _picked.add(i);
    _word.text = _cut(
      [for (final i in _picked.toList()..sort()) _parts[i]].join(' '),
      Word.maxWord,
    );
  });

  @override
  Widget build(BuildContext context) {
    final (word, meaning) = (_word.text.trim(), _meaning.text.trim());
    final codes = {...widget.offered, if (_lang.isNotEmpty) _lang};
    return AlertDialog(
      title: Text(_isFix ? 'Verbesserter Satz' : 'Wort'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_parts.isNotEmpty) ...[
                Text(
                  'Tipp an, was du dir merken willst.',
                  style: TextStyle(color: context.skin.textMuted),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: SingleChildScrollView(
                    child: Choices(
                      values: [for (var i = 0; i < _parts.length; i++) i],
                      selected: _picked.contains,
                      label: (i) => _parts[i],
                      keyOf: (i) => Key('word-part-$i'),
                      onTap: _pick,
                    ),
                  ),
                ),
              ],
              FormText(
                key: const Key('pair-first'),
                controller: _word,
                direction: directionOf(_word.text),
                label: _isFix ? 'Besser' : 'Wort oder Wendung',
                maxLength: _isFix ? Word.maxFix : Word.maxWord,
                lines: _isFix ? 4 : 2,
                onChanged: (_) => setState(() {}),
              ),
              FormText(
                key: const Key('pair-second'),
                controller: _meaning,
                direction: directionOf(_meaning.text),
                label: _isFix ? 'So stand es da' : 'Bedeutung',
                maxLength: _isFix ? Word.maxFix : Word.maxMeaning,
                lines: _isFix ? 4 : 2,
                onChanged: (_) => setState(() {}),
              ),
              FormText(
                key: const Key('word-example'),
                controller: _example,
                label: _isFix
                    ? 'Erklärung (freiwillig)'
                    : 'Beispielsatz (freiwillig)',
                maxLength: Word.maxExample,
                lines: 3,
              ),
              if (codes.isNotEmpty && !_isFix) ...[
                const SizedBox(height: 12),
                Picker<String>(
                  label: 'Sprache',
                  values: codes.toList(),
                  value: _lang.isEmpty ? null : _lang,
                  show: fullName,
                  none: 'Keine Angabe',
                  onChanged: (code) => setState(() => _lang = code ?? ''),
                ),
              ],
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
          key: const Key('pair-ok'),
          onPressed: word.isEmpty || meaning.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  word: word,
                  meaning: meaning,
                  lang: _lang,
                  example: _example.text.trim(),
                )),
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Fragt nach der besseren Fassung eines Satzes. [before] ist der Satz, falls
/// er schon feststeht.
Future<({String before, String after, String note})?> askFix(
  BuildContext context, {
  String before = '',
}) => showDialog(
  context: context,
  builder: (_) => _FixDialog(
    before: String.fromCharCodes(before.trim().runes.take(Word.maxFix)),
  ),
);

class _FixDialog extends StatefulWidget {
  const _FixDialog({required this.before});

  final String before;

  @override
  State<_FixDialog> createState() => _FixDialogState();
}

class _FixDialogState extends State<_FixDialog> {
  late final _before = TextEditingController(text: widget.before);
  late final _after = TextEditingController(text: widget.before);
  final _note = TextEditingController();

  /// Solange die zweite Fassung unberührt ist, folgt sie der ersten.
  bool _touched = false;

  @override
  void dispose() {
    _before.dispose();
    _after.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (before, after) = (_before.text.trim(), _after.text.trim());
    final ready = before.isNotEmpty && after.isNotEmpty && before != after;
    return AlertDialog(
      title: const Text('Satz verbessern'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FormText(
                key: const Key('pair-first'),
                controller: _before,
                direction: directionOf(_before.text),
                label: 'So stand es da',
                maxLength: Word.maxFix,
                lines: 4,
                onChanged: (text) => setState(() {
                  if (!_touched) _after.text = text;
                }),
              ),
              FormText(
                key: const Key('pair-second'),
                controller: _after,
                direction: directionOf(_after.text),
                label: 'So ist es besser',
                maxLength: Word.maxFix,
                lines: 4,
                onChanged: (_) => setState(() => _touched = true),
              ),
              if (ready) ...[
                const SizedBox(height: 12),
                FixedText(before, after),
              ],
              FormText(
                key: const Key('fix-note'),
                controller: _note,
                label: 'Erklärung (freiwillig)',
                maxLength: Word.maxExample,
                lines: 3,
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
          key: const Key('pair-ok'),
          onPressed: ready
              ? () => Navigator.pop(context, (
                  before: before,
                  after: after,
                  note: _note.text.trim(),
                ))
              : null,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}
