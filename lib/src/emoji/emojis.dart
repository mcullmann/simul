import 'emoji_data.dart';

class Emoji {
  const Emoji(this.text, this.name, this.words, {required this.hasTones});

  final String text;
  final String name;

  /// Weitere Suchwörter, klein geschrieben.
  final String words;
  final bool hasTones;

  /// Mit Hautton 1 (hell) bis 5 (dunkel). 0 lässt es gelb.
  String withTone(int tone) {
    if (!hasTones || tone < 1 || tone > 5) return text;
    final first = String.fromCharCode(text.runes.first);
    var rest = text.substring(first.length);
    // Der Hautton ersetzt den Emoji-Zusatz.
    if (rest.startsWith('\u{FE0F}')) rest = rest.substring(1);
    return '$first${String.fromCharCode(0x1F3FA + tone)}$rest';
  }
}

class EmojiGroup {
  const EmojiGroup(this.name, this.emojis);

  final String name;
  final List<Emoji> emojis;
}

/// Alle Emojis nach Gruppen, in der Reihenfolge von Unicode.
final List<EmojiGroup> emojiGroups = [
  for (final (name, lines) in emojiSource)
    EmojiGroup(name, [for (final line in lines.split('\n')) _parse(line)]),
];

Emoji _parse(String line) {
  final parts = line.split('|');
  final tones = parts[0].endsWith('+');
  return Emoji(
    tones ? parts[0].substring(0, parts[0].length - 1) : parts[0],
    parts[1],
    '${parts[1]} ${parts.length > 2 ? parts[2] : ''}'.toLowerCase(),
    hasTones: tones,
  );
}

/// Sucht nach allen Wörtern der Eingabe. Treffer am Wortanfang stehen vorn.
List<Emoji> searchEmojis(String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return const [];
  final front = <Emoji>[];
  final rest = <Emoji>[];
  for (final emoji in emojiGroups.expand((g) => g.emojis)) {
    if (!words.every(emoji.words.contains)) continue;
    final starts = words.every((w) => ' ${emoji.words}'.contains(' $w'));
    (starts ? front : rest).add(emoji);
  }
  return [...front, ...rest];
}
