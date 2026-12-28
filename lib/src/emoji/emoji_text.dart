import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Die Schrift für Emojis. Simul bringt sie mit, damit sie überall gleich
/// aussehen. Apple kann ihr Format nicht lesen, dort gilt die Schrift des
/// Systems.
String get emojiFont => switch (defaultTargetPlatform) {
  TargetPlatform.iOS || TargetPlatform.macOS => 'Apple Color Emoji',
  _ => 'SimulEmoji',
};

const _tone = r'[\u{1F3FB}-\u{1F3FF}]';

/// Ein Zeichen, das für sich ein Emoji ist. Zeichen wie © und ™ zählen nur mit
/// ausdrücklichem Emoji-Zusatz (FE0F), alle neueren immer, außer der Absender
/// verlangt Text (FE0E).
const _single =
    '(?:'
    r'(?:(?=\p{Extended_Pictographic})[\u{2600}-\u{1FFFF}]|\p{Emoji_Presentation})'
    '(?!\\u{FE0E})\\u{FE0F}?$_tone?'
    '|\\p{Emoji}\\u{FE0F}(?!\\u{20E3})$_tone?'
    ')';

final _emojis = RegExp(
  '(?:'
  r'\p{Regional_Indicator}{2}'
  '|[0-9#*]\\u{FE0F}?\\u{20E3}'
  '|$_single[\\u{E0020}-\\u{E007F}]*(?:\\u{200D}$_single)*'
  ')',
  unicode: true,
);

/// Zerlegt Text so, dass Emojis die Emoji-Schrift bekommen. Ohne das nimmt das
/// System für manche eine Textschrift, und sie erscheinen schwarz-weiß.
TextSpan emojiSpan(String text, [TextStyle? style]) {
  final spans = <TextSpan>[];
  var end = 0;
  for (final match in _emojis.allMatches(text)) {
    if (match.start > end) {
      spans.add(TextSpan(text: text.substring(end, match.start)));
    }
    spans.add(
      TextSpan(
        text: match[0],
        style: TextStyle(
          fontFamily: emojiFont,
          fontStyle: FontStyle.normal,
          fontWeight: FontWeight.normal,
          letterSpacing: 0,
        ),
      ),
    );
    end = match.end;
  }
  if (spans.isEmpty) return TextSpan(text: text, style: style);
  if (end < text.length) spans.add(TextSpan(text: text.substring(end)));
  return TextSpan(style: style, children: spans);
}

/// Wie viele Emojis der Text enthält, wenn er sonst nichts enthält. Sonst 0.
int emojiOnlyCount(String text) {
  final rest = text.replaceAll(_emojis, '');
  return rest.trim().isEmpty ? _emojis.allMatches(text).length : 0;
}

/// Wie [Text], aber mit einheitlichen Emojis. Für alles, was Menschen
/// schreiben.
class EmojiText extends StatelessWidget {
  const EmojiText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text.rich(
    emojiSpan(text),
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    textAlign: textAlign,
  );
}

/// Zeigt einheitliche Emojis schon beim Schreiben.
class EmojiTextController extends TextEditingController {
  EmojiTextController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Während eine Eingabehilfe schreibt, zeigt Flutter die Unterstreichung.
    if (withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return emojiSpan(text, style);
  }

  /// Setzt [emoji] an die Schreibmarke oder ersetzt das Markierte.
  void insert(String emoji) {
    final at = selection.isValid
        ? selection
        : TextSelection.collapsed(offset: text.length);
    value = TextEditingValue(
      text: text.replaceRange(at.start, at.end, emoji),
      selection: TextSelection.collapsed(offset: at.start + emoji.length),
    );
  }
}
