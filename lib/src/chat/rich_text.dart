import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../payment/payment_providers.dart' show linkOpenerProvider;

/// Formatierte Nachrichten.
///
/// Das HTML stammt vom Absender und ist nicht vertrauenswürdig. Übernommen
/// wird nur, was hier bekannt ist; von allem anderen bleibt der Text. Es wird
/// nichts nachgeladen und nichts ausgeführt.

/// Ein Stück Text mit gleicher Auszeichnung.
@immutable
class RichRun {
  const RichRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.strike = false,
    this.underline = false,
    this.code = false,
    this.mention,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool strike;
  final bool underline;
  final bool code;

  /// Matrix-ID der erwähnten Person.
  final String? mention;
}

/// Ein Absatz, Listenpunkt oder Codeblock.
@immutable
class RichBlock {
  const RichBlock(
    this.runs, {
    this.marker,
    this.indent = 0,
    this.quote = false,
    this.code = false,
  });

  final List<RichRun> runs;

  /// Steht vor einem Listenpunkt, zum Beispiel `•` oder `2.`.
  final String? marker;

  /// Tiefe der Liste.
  final int indent;
  final bool quote;
  final bool code;

  String get text => runs.map((r) => r.text).join();
}

const _inline = {
  'b': 'bold',
  'strong': 'bold',
  'i': 'italic',
  'em': 'italic',
  's': 'strike',
  'del': 'strike',
  'strike': 'strike',
  'u': 'underline',
  'code': 'code',
};

const _paragraphs = {
  'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'table', 'tr', 'hr', //
  'details', 'summary',
};

/// Deren Inhalt ist nie für die Anzeige gedacht.
const _hidden = {'mx-reply', 'script', 'style', 'head', 'title'};

/// So tief verschachtelt es kein Mensch, nur ein Angreifer.
const _maxDepth = 40;

final _name = RegExp(r'(/?)([a-zA-Z][\w-]*)');
final _href = RegExp('''\\bhref\\s*=\\s*(?:"([^"]*)"|'([^']*)')''');
final _start = RegExp(r'\bstart\s*=\s*"?(\d{1,6})');
final _entity = RegExp(r'&(#x[0-9a-fA-F]{1,6}|#\d{1,7}|[a-zA-Z]{2,8});');
final _space = RegExp(r'[ \t\r\n]+');

String _decode(String text) => text.replaceAllMapped(_entity, (m) {
  final name = m[1]!;
  if (name.startsWith('#')) {
    final hex = name[1] == 'x' || name[1] == 'X';
    final code = int.tryParse(
      name.substring(hex ? 2 : 1),
      radix: hex ? 16 : 10,
    );
    // Ersatzzeichen und Steuerzeichen haben hier nichts zu suchen.
    final valid =
        code != null &&
        code >= 32 &&
        code <= 0x10FFFF &&
        (code < 0xD800 || code > 0xDFFF);
    return valid ? String.fromCharCode(code) : '';
  }
  return switch (name) {
    'lt' => '<',
    'gt' => '>',
    'amp' => '&',
    'quot' => '"',
    'apos' => "'",
    'nbsp' => '\u{A0}',
    _ => m[0]!,
  };
});

/// Die erwähnte Person, wenn der Link auf eine zeigt.
String? _mentioned(String href) {
  const prefix = 'https://matrix.to/#/';
  if (!href.startsWith(prefix)) return null;
  try {
    final id = Uri.decodeComponent(href.substring(prefix.length));
    return id.startsWith('@') ? id.split('?').first : null;
  } on ArgumentError {
    return null;
  }
}

class _List {
  _List({required this.ordered, required this.next});

  final bool ordered;
  int next;
}

/// Zerlegt das HTML einer Nachricht.
List<RichBlock> parseRich(String html) {
  final blocks = <RichBlock>[];
  var runs = <RichRun>[];
  final open = <String>[];
  final lists = <_List>[];
  final links = <String>[];
  var linkText = '';
  var quotes = 0;
  var pre = 0;
  String? hidden;
  String? marker;

  void endBlock() {
    while (runs.isNotEmpty && runs.last.text.trim().isEmpty) {
      runs.removeLast();
    }
    if (runs.isNotEmpty) {
      final last = runs.removeLast();
      runs.add(_copy(last, last.text.trimRight()));
      blocks.add(
        RichBlock(
          runs,
          marker: marker,
          indent: lists.length,
          quote: quotes > 0,
          code: pre > 0,
        ),
      );
      marker = null;
    }
    runs = [];
  }

  void add(String raw) {
    var text = _decode(raw);
    if (pre == 0) {
      text = text.replaceAll(_space, ' ');
      final atStart = runs.isEmpty || runs.last.text.endsWith('\n');
      if (atStart || runs.last.text.endsWith(' ')) text = text.trimLeft();
    }
    if (text.isEmpty) return;
    if (links.isNotEmpty) linkText += text;
    bool has(String style) => open.any((tag) => _inline[tag] == style);
    runs.add(
      RichRun(
        text,
        bold: has('bold') || open.any((t) => t.length == 2 && t[0] == 'h'),
        italic: has('italic'),
        strike: has('strike'),
        underline: has('underline') || links.isNotEmpty,
        code: has('code') && pre == 0,
        mention: links.isEmpty ? null : _mentioned(links.last),
      ),
    );
  }

  void closeLink() {
    if (links.isEmpty) return;
    final href = links.removeLast();
    // Ein Link darf nicht verschweigen, wohin er führt.
    if (_mentioned(href) == null &&
        href.isNotEmpty &&
        linkText.trim() != href &&
        !href.startsWith('https://matrix.to/')) {
      runs.add(RichRun(' ($href)'));
    }
    linkText = '';
  }

  var end = 0;
  var close = -1;
  while (true) {
    final start = html.indexOf('<', end);
    if (start < 0) break;
    if (html.startsWith('<!--', start)) {
      if (hidden == null) add(html.substring(end, start));
      final stop = html.indexOf('-->', start + 4);
      end = stop < 0 ? html.length : stop + 3;
      continue;
    }
    // Nicht für jedes „<“ von vorn suchen, das würde quadratisch.
    if (close < start) close = html.indexOf('>', start);
    // Ohne Ende gibt es auch danach kein Tag mehr.
    if (close < 0) break;
    final match = _name.matchAsPrefix(html, start + 1);
    if (match == null) {
      // Ein einzelnes „<“ ist einfach nur Text.
      if (hidden == null) add(html.substring(end, start + 1));
      end = start + 1;
      continue;
    }
    if (hidden == null) add(html.substring(end, start));
    final inside = html.substring(match.end, close);
    end = close + 1;
    final tag = match[2]!.toLowerCase();
    final closing = match[1] == '/';
    if (hidden != null) {
      if (closing && tag == hidden) hidden = null;
      continue;
    }
    if (_hidden.contains(tag)) {
      if (!closing) hidden = tag;
      continue;
    }
    switch (tag) {
      case 'br':
        if (pre > 0) {
          add('\n');
        } else if (runs.isNotEmpty) {
          runs.add(const RichRun('\n'));
        }
      case 'a':
        closeLink();
        if (!closing) {
          final href = _href.firstMatch(inside);
          links.add(_decode(href?[1] ?? href?[2] ?? '').trim());
        }
      case 'blockquote':
        endBlock();
        quotes = closing ? (quotes - 1).clamp(0, _maxDepth) : quotes + 1;
      case 'pre':
        if (closing) {
          endBlock();
          pre = 0;
        } else {
          endBlock();
          pre = 1;
        }
      case 'ul' || 'ol':
        endBlock();
        if (closing) {
          if (lists.isNotEmpty) lists.removeLast();
        } else if (lists.length < _maxDepth) {
          final start = _start.firstMatch(inside)?[1];
          lists.add(_List(ordered: tag == 'ol', next: int.parse(start ?? '1')));
        }
      case 'li':
        endBlock();
        if (!closing) {
          final list = lists.lastOrNull;
          marker = list?.ordered ?? false ? '${list!.next++}.' : '•';
        }
      default:
        final paragraph = _paragraphs.contains(tag);
        if (paragraph) endBlock();
        if (_inline.containsKey(tag) || (paragraph && tag[0] == 'h')) {
          if (!closing) {
            if (open.length < _maxDepth) open.add(tag);
          } else {
            final i = open.lastIndexOf(tag);
            if (i >= 0) open.removeAt(i);
          }
        }
    }
  }
  if (hidden == null) add(html.substring(end));
  closeLink();
  endBlock();
  return blocks;
}

RichRun _copy(RichRun run, String text) => RichRun(
  text,
  bold: run.bold,
  italic: run.italic,
  strike: run.strike,
  underline: run.underline,
  code: run.code,
  mention: run.mention,
);

/// Die Nachricht in einer Zeile, für Zitate und Listen.
String oneLine(MessageInfo message) {
  if (message.post case final post?) return post.title;
  final formatted = message.formatted;
  if (formatted != null) {
    final text = parseRich(formatted)
        .map((b) => b.marker == null ? b.text : '${b.marker} ${b.text}')
        .join(' ')
        .replaceAll(_space, ' ');
    if (text.isNotEmpty) return text;
  }
  return switch (message) {
    _ when message.body.isNotEmpty => message.body,
    _ when message.kind == MessageKind.voice => 'Sprachnachricht',
    _ when message.kind == MessageKind.video => 'Video',
    _ => message.attachment?.name ?? '',
  };
}

/// Schriften mit fester Breite, die es auf mindestens einem System gibt.
TextStyle monospace(TextStyle style) => style.copyWith(
  fontFamily: 'monospace',
  fontFamilyFallback: const ['Consolas', 'Menlo', 'Courier New'],
  fontSize: (style.fontSize ?? 15) * 0.92,
);

/// Adressen im Text. Was dasteht, wird geöffnet: Ein Link hinter anderem Text
/// bekommt seine Adresse in Klammern dazu, siehe [parseRich].
final _links = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// Unsichtbares, das die Schreibrichtung umkehrt oder etwas versteckt.
final _invisible = RegExp(r'[\p{Cc}\p{Cf}]', unicode: true);

const _maxLink = 2000;

/// Die Adresse am Anfang von [found], ohne das Satzzeichen dahinter. `null`,
/// wenn sie täuschen könnte oder keine ist.
String? _address(String found) {
  var end = found.length;
  while (end > 0 && '.,;:!?\'*_…“”»'.contains(found[end - 1])) {
    end--;
  }
  // Eine Klammer gehört nur dazu, wenn sie in der Adresse aufgeht.
  if (end > 0 && found[end - 1] == ')' && !found.contains('(')) end--;
  final address = found.substring(0, end);
  if (address.length > _maxLink || _invisible.hasMatch(address)) return null;
  final uri = Uri.tryParse(address);
  // `https://bank.de@boese.example` führt nicht zur Bank.
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  // Buchstaben anderer Schriften sehen aus wie lateinische, `а` wie `a`.
  final host = address.split('/')[2];
  if (host.runes.any((c) => c > 0x24F)) return null;
  return address;
}

/// Zerlegt [text] in Stücke mit und ohne Link.
List<({String text, String? link})> splitLinks(String text) {
  final parts = <({String text, String? link})>[];
  var end = 0;
  for (final match in _links.allMatches(text)) {
    final address = _address(match[0]!);
    if (address == null) continue;
    if (match.start > end) {
      parts.add((text: text.substring(end, match.start), link: null));
    }
    parts.add((text: address, link: address));
    end = match.start + address.length;
  }
  if (end < text.length || parts.isEmpty) {
    parts.add((text: text.substring(end), link: null));
  }
  return parts;
}

bool hasLink(String text) => splitLinks(text).any((p) => p.link != null);

/// Zeigt eine formatierte Nachricht. Adressen darin lassen sich antippen.
class RichBody extends StatefulWidget {
  const RichBody({super.key, required this.blocks, required this.style});

  final List<RichBlock> blocks;
  final TextStyle style;

  @override
  State<RichBody> createState() => _RichBodyState();
}

class _RichBodyState extends State<RichBody> {
  final _taps = <String, TapGestureRecognizer>{};

  List<RichBlock> get blocks => widget.blocks;
  TextStyle get style => widget.style;

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  Future<void> _open(String link) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final open = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(linkOpenerProvider);
    if (await open(link)) return;
    messenger?.showSnackBar(const SnackBar(content: Text('Link kopiert')));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, block) in blocks.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
          child: _block(block),
        ),
    ],
  );

  Color get _color => style.color!;

  Widget _block(RichBlock block) {
    final base = block.code ? monospace(style) : style;
    Widget child = Text.rich(
      TextSpan(children: [for (final run in block.runs) _span(run)]),
      style: base,
    );
    if (block.marker case final marker?) {
      child = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 22, child: Text(marker, style: style)),
          Flexible(child: child),
        ],
      );
    }
    if (block.indent > 1) {
      // Ab hier würde die Einrückung den Text erdrücken.
      final depth = (block.indent - 1).clamp(0, 4);
      child = Padding(
        padding: EdgeInsets.only(left: 16.0 * depth),
        child: child,
      );
    }
    if (block.code) {
      child = Container(
        key: const Key('code-block'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: _color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      );
    }
    if (block.quote) {
      child = Container(
        key: const Key('quote-block'),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: _color.withValues(alpha: 0.45), width: 3),
          ),
        ),
        child: child,
      );
    }
    return child;
  }

  TextSpan _span(RichRun run) {
    final background = run.code || run.mention != null
        ? _color.withValues(alpha: 0.12)
        : null;
    final decorations = [
      if (run.strike) TextDecoration.lineThrough,
      if (run.underline && run.mention == null) TextDecoration.underline,
    ];
    var own = TextStyle(
      fontWeight: run.bold || run.mention != null ? FontWeight.w700 : null,
      fontStyle: run.italic ? FontStyle.italic : null,
      decoration: decorations.isEmpty
          ? null
          : TextDecoration.combine(decorations),
      decorationColor: _color,
      backgroundColor: background,
    );
    if (run.code) {
      own = monospace(own.copyWith(fontSize: style.fontSize));
      return emojiSpan(run.text, own);
    }
    final parts = splitLinks(run.text);
    if (parts.length == 1 && parts.single.link == null) {
      return emojiSpan(run.text, own);
    }
    return TextSpan(
      style: own,
      children: [
        for (final part in parts)
          if (part.link case final link?)
            TextSpan(
              text: part.text,
              style: const TextStyle(decoration: TextDecoration.underline),
              mouseCursor: SystemMouseCursors.click,
              recognizer: _taps.putIfAbsent(
                link,
                () => TapGestureRecognizer()..onTap = () => _open(link),
              ),
            )
          else
            emojiSpan(part.text),
      ],
    );
  }
}
