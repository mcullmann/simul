import 'package:material_ui/material_ui.dart';

/// Formatierungen des Eingabefelds. Sie setzen dieselben Zeichen, die man auch
/// tippen kann (`**fett**`); der Kern macht daraus beim Senden die Formatierung.
enum TextFormat {
  bold('Fett', Icons.format_bold, mark: '**'),
  italic('Kursiv', Icons.format_italic, mark: '*'),
  strike('Durchgestrichen', Icons.format_strikethrough, mark: '~~'),
  code('Code', Icons.code, mark: '`'),
  quote('Zitat', Icons.format_quote, prefix: '> '),
  bullets('Aufzählung', Icons.format_list_bulleted, prefix: '- '),
  numbers('Nummerierung', Icons.format_list_numbered, prefix: '1. ');

  const TextFormat(this.label, this.icon, {this.mark, this.prefix});

  final String label;
  final IconData icon;

  /// Steht vor und hinter dem Text.
  final String? mark;

  /// Steht am Anfang jeder Zeile.
  final String? prefix;
}

/// Wendet [format] auf das Markierte an, oder nimmt es wieder weg.
TextEditingValue applyFormat(TextEditingValue value, TextFormat format) {
  final text = value.text;
  final selection = value.selection.isValid
      ? value.selection
      : TextSelection.collapsed(offset: text.length);
  return format.prefix != null
      ? _lines(text, selection, format)
      : _marks(text, selection, format.mark!);
}

TextEditingValue _marks(String text, TextSelection selection, String mark) {
  var start = selection.start;
  var end = selection.end;
  // Zeichen neben einem Leerzeichen gelten nicht als Formatierung.
  while (start < end && text[start].trim().isEmpty) {
    start++;
  }
  while (end > start && text[end - 1].trim().isEmpty) {
    end--;
  }
  final inner = text.substring(start, end);
  if (mark == '`' && inner.contains('\n')) {
    final before = start == 0 || text[start - 1] == '\n' ? '' : '\n';
    final after = end == text.length || text[end] == '\n' ? '' : '\n';
    final block = '$before```\n$inner\n```$after';
    return TextEditingValue(
      text: text.replaceRange(start, end, block),
      selection: TextSelection.collapsed(offset: start + block.length),
    );
  }
  final outside =
      text.substring(0, start).endsWith(mark) &&
      text.substring(end).startsWith(mark) &&
      // Der Stern für kursiv ist auch der halbe für fett.
      !(mark == '*' &&
          text.substring(0, start).endsWith('**') &&
          !text.substring(0, start).endsWith('***'));
  if (outside) {
    return TextEditingValue(
      text: text.replaceRange(start - mark.length, end + mark.length, inner),
      selection: TextSelection(
        baseOffset: start - mark.length,
        extentOffset: end - mark.length,
      ),
    );
  }
  return TextEditingValue(
    text: text.replaceRange(start, end, '$mark$inner$mark'),
    selection: TextSelection(
      baseOffset: start + mark.length,
      extentOffset: end + mark.length,
    ),
  );
}

final _anyPrefix = RegExp(r'^(?:> |- |\d{1,2}\. )');

TextEditingValue _lines(
  String text,
  TextSelection selection,
  TextFormat format,
) {
  final start = selection.start == 0
      ? 0
      : text.lastIndexOf('\n', selection.start - 1) + 1;
  final next = text.indexOf('\n', selection.end);
  final end = next < 0 ? text.length : next;
  final lines = text.substring(start, end).split('\n');
  String prefix(int i) =>
      format == TextFormat.numbers ? '${i + 1}. ' : format.prefix!;
  final remove = [
    for (final (i, line) in lines.indexed) line.startsWith(prefix(i)),
  ].every((has) => has);
  final changed = [
    for (final (i, line) in lines.indexed)
      '${remove ? '' : prefix(i)}${line.replaceFirst(_anyPrefix, '')}',
  ].join('\n');
  return TextEditingValue(
    text: text.replaceRange(start, end, changed),
    selection: TextSelection.collapsed(offset: start + changed.length),
  );
}
