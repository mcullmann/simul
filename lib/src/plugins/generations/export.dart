import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'book_store.dart';
import 'offer.dart';

/// Mehr Fotos und Aufnahmen passen nicht in eine Datei, die sich noch öffnen
/// lässt.
const maxMedia = 100 * 1024 * 1024;

/// Nimmt das eigene Lebensbuch mit: als Datei, auf Telefonen als Text.
Future<void> exportBook(BuildContext context, BookStore books) async {
  final asFile = books.host.canSaveFile;
  final sure = await confirm(
    context,
    title: asFile ? 'Lebensbuch als Datei?' : 'Lebensbuch als Text?',
    text: asFile
        ? 'Die Datei enthält alles, auch Fotos und Aufnahmen. Sie öffnet sich '
              'in jedem Browser und lässt sich drucken. Sie ist nicht '
              'verschlüsselt: Wer an sie herankommt, kann sie lesen.'
        : 'Der Text kommt in die Zwischenablage, ohne Fotos und Aufnahmen. '
              'Andere Apps auf diesem Gerät können ihn dort lesen. Füg ihn '
              'gleich dort ein, wo er bleiben soll. Eine vollständige Kopie '
              'geht mit Simul am Computer.',
    action: asFile ? 'Speichern' : 'Kopieren',
  );
  if (!sure || !context.mounted) return;
  await attempt(context, () async {
    final complete = await books.loadAll();
    if (!complete) {
      throw const PluginException(
        'Dein Buch ist noch nicht ganz geladen. Versuch es mit Verbindung noch '
        'einmal.',
      );
    }
    final stories = books.stories;
    if (!asFile) {
      final done = await books.host.copyPrivate(BookStore.asText(stories));
      if (context.mounted) {
        showNote(
          context,
          done ? 'Der Text ist kopiert' : 'Kopieren ging nicht',
        );
      }
      return;
    }
    final (html, missing) = await bookHtml(books.host, stories, books.now);
    final path = await books.host.saveFile(
      'Lebensbuch.html',
      utf8.encode(html),
    );
    if (path != null && context.mounted) {
      showNote(
        context,
        missing == 0
            ? 'Gespeichert: $path'
            : 'Gespeichert: $path. $missing Fotos oder Aufnahmen fehlen darin.',
      );
    }
  });
}

/// Eine einzelne Seite ohne Verweise nach außen und ohne Programm darin. Dazu,
/// wie viele Fotos und Aufnahmen fehlen.
Future<(String, int)> bookHtml(
  PluginHost host,
  List<Entry<Story>> stories,
  DateTime now, {
  int limit = maxMedia,
}) async {
  const safe = HtmlEscape();
  var missing = 0;
  var left = limit;
  Future<String?> data(
    Future<Uint8List> Function() load,
    String Function(Uint8List bytes) type,
  ) async {
    try {
      final bytes = await load();
      if (bytes.length > left) {
        missing++;
        return null;
      }
      left -= bytes.length;
      return 'data:${type(bytes)};base64,${base64Encode(bytes)}';
    } on PluginException {
      missing++;
      return null;
    }
  }

  final page = StringBuffer(
    '<!doctype html><html lang="de"><head><meta charset="utf-8">'
    '<meta http-equiv="Content-Security-Policy" content="default-src '
    "'none'; img-src data:; media-src data:; style-src 'unsafe-inline'"
    '"><meta name="viewport" content="width=device-width">'
    '<title>Lebensbuch</title><style>'
    'body{font:18px/1.6 Georgia,serif;max-width:40em;margin:2em auto;'
    'padding:0 1em;color:#222;background:#fff}'
    'h1,h2,h3{line-height:1.25}h2{margin-top:3em;border-bottom:1px solid #bbb}'
    'article{margin:2em 0}p{white-space:pre-wrap}'
    'img{max-width:100%;max-height:24em;margin:.5em .5em 0 0}'
    '.when{color:#555;font-size:.85em}'
    '@media print{h2{break-before:page}img,h3{break-inside:avoid}'
    'audio{display:none}}'
    '</style></head><body><h1>Lebensbuch</h1>'
    '<p class="when">${safe.convert(shortName(host.me))}, Stand '
    '${showDay(now)}</p>',
  );
  for (final (chapter, part) in BookStore.inOrder(stories)) {
    page.write('<h2>${safe.convert(chapter?.label ?? 'Weiteres')}</h2>');
    for (final entry in part) {
      final story = entry.value;
      page.write('<article>');
      if (story.prompt.isNotEmpty) {
        page.write('<h3>${safe.convert(story.prompt)}</h3>');
      }
      page.write(
        '<p class="when">${[if (story.year case final year?) 'Es war $year', 'erzählt am ${showDay(entry.since)}'].join(', ')}</p>',
      );
      if (story.text.isNotEmpty) {
        page.write('<p>${safe.convert(story.text)}</p>');
      }
      for (final image in story.images.whereType<PluginImage>()) {
        final source = await data(
          () => host.image(image, preview: false),
          _imageType,
        );
        page.write(
          source == null
              ? '<p class="when">(Ein Foto fehlt hier.)</p>'
              : '<img alt="" src="$source">',
        );
      }
      if (story.sound case final PluginSound sound) {
        final source = await data(() => host.soundBytes(sound), soundType);
        page.write(
          source == null
              ? '<p class="when">(Eine Aufnahme fehlt hier.)</p>'
              : '<audio controls src="$source"></audio>',
        );
      }
      page.write('</article>');
    }
  }
  page.write('</body></html>');
  return ('$page', missing);
}

String _imageType(Uint8List bytes) => switch (bytes) {
  [0x89, 0x50, ...] => 'image/png',
  [0x52, 0x49, 0x46, 0x46, ...] => 'image/webp',
  _ => 'image/jpeg',
};
