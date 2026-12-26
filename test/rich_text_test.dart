import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/chat/mentions.dart';
import 'package:messenger/src/chat/rich_text.dart';
import 'package:messenger/src/chat/text_format.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

String text(String html) => parseRich(html).map((b) => b.text).join('|');

void main() {
  group('Formatierte Nachricht', () {
    test('Auszeichnung lässt sich verschachteln', () {
      final runs = parseRich('<b>a <i>b</i></b> <s>c</s> <code>d</code>')
          .single
          .runs;
      expect(runs.map((r) => r.text).join(), 'a b c d');
      final b = runs.firstWhere((r) => r.text == 'b');
      expect((b.bold, b.italic, b.strike), (true, true, false));
      expect(runs.firstWhere((r) => r.text == 'c').strike, isTrue);
      expect(runs.firstWhere((r) => r.text == 'd').code, isTrue);
    });

    test('Listen, Zitate und Code sind eigene Blöcke', () {
      final blocks = parseRich(
        '<p>vor</p><ol start="3"><li>c</li><li>d<ul><li>tief</li></ul></li>'
        '</ol><blockquote>q</blockquote><pre><code>x\n  y\n</code></pre>nach',
      );
      expect(blocks.map((b) => b.text), [
        'vor', 'c', 'd', 'tief', 'q', 'x\n  y', 'nach', //
      ]);
      expect(blocks.map((b) => b.marker), [
        null, '3.', '4.', '•', null, null, null, //
      ]);
      expect(blocks[3].indent, 2);
      expect(blocks[4].quote, isTrue);
      expect(blocks[5].code, isTrue);
      expect(blocks[6].code || blocks[6].quote, isFalse);
    });

    test('Entitäten, Leerraum und Umbrüche', () {
      expect(
        text('1 &lt; 2 &amp;amp; &#x41;&#66;&hallo;'),
        '1 < 2 &amp; AB&hallo;',
      );
      expect(text('a\n   b<br>c<br/>d'), 'a b\nc\nd');
      expect(text('&#xD800;&#0;ok'), 'ok');
    });

    test('Unbekanntes und Gefährliches verliert seine Wirkung', () {
      expect(text('<script>alert(1)</script>ok'), 'ok');
      expect(text('<style>b{}</style><img src="http://x/y.png">ok'), 'ok');
      expect(
        text('<mx-reply><blockquote>alt</blockquote></mx-reply>neu'),
        'neu',
      );
      expect(text('<!-- weg -->da'), 'da');
      expect(text('5 < 6 und <'), '5 < 6 und <');
      expect(text('</b></li></ul></pre></blockquote>ok'), 'ok');
      expect(text(''), '');
    });

    test('ein Link verrät sein wahres Ziel', () {
      expect(
        text('<a href="https://boese.example">https://bank.example</a>!'),
        'https://bank.example (https://boese.example)!',
      );
      expect(
        text('<a href="https://a.example">https://a.example</a>'),
        'https://a.example',
      );
    });

    test('Erwähnungen, auch mit umgeschriebener Adresse', () {
      for (final id in ['@bert:matrix.test', '%40bert%3Amatrix.test']) {
        final run = parseRich('<a href="https://matrix.to/#/$id">Bert</a>')
            .single
            .runs
            .single;
        expect(run.mention, '@bert:matrix.test');
      }
      expect(
        parseRich('<a href="https://matrix.to/#/%zz">x</a>').single.text,
        'x',
      );
    });

    test('riesige und tiefe Nachrichten bremsen nicht', () {
      final watch = Stopwatch()..start();
      parseRich('${'<b>' * 20000}x${'</b>' * 20000}');
      parseRich('<ul><li>' * 8000);
      parseRich('<' * 60000);
      parseRich('${'<' * 60000}>');
      parseRich('<!--' * 15000);
      parseRich('<a href="' * 7000);
      printOnFailure('${watch.elapsedMilliseconds} ms');
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });
  });

  group('Formatieren', () {
    TextEditingValue value(String text, int start, [int? end]) =>
        TextEditingValue(
          text: text,
          selection: TextSelection(
            baseOffset: start,
            extentOffset: end ?? start,
          ),
        );

    test('setzt Zeichen um das Markierte und nimmt sie zurück', () {
      final bold = applyFormat(value('ein Wort hier', 4, 9), TextFormat.bold);
      expect(bold.text, 'ein **Wort** hier');
      expect(bold.selection.textInside(bold.text), 'Wort');
      expect(applyFormat(bold, TextFormat.bold).text, 'ein Wort hier');
      final both = applyFormat(bold, TextFormat.italic);
      expect(both.text, 'ein ***Wort*** hier');
      expect(applyFormat(both, TextFormat.italic).text, 'ein **Wort** hier');
    });

    test('ohne Markierung steht die Schreibmarke dazwischen', () {
      final v = applyFormat(value('a ', 2), TextFormat.code);
      expect((v.text, v.selection.start), ('a ``', 3));
    });

    test('Listen und Zitate gelten für ganze Zeilen', () {
      final list = applyFormat(value('a\nb\nc', 0, 3), TextFormat.numbers);
      expect(list.text, '1. a\n2. b\nc');
      final all = value(list.text, 0, 9);
      expect(applyFormat(all, TextFormat.numbers).text, 'a\nb\nc');
      expect(applyFormat(all, TextFormat.quote).text, '> a\n> b\nc');
    });

    test('mehrere Zeilen Code werden ein Block', () {
      final v = applyFormat(value('x\ny', 0, 3), TextFormat.code);
      expect(v.text, '```\nx\ny\n```');
    });
  });

  group('Erwähnen', () {
    MentionQuery? at(String text) => mentionQuery(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );

    test('beginnt am @, aber nicht in Adressen', () {
      expect(at('Hallo @Be'), (start: 6, text: 'Be'));
      expect(at('@'), (start: 0, text: ''));
      expect(at('mail@web'), isNull);
      expect(at('@Bert\nneu'), isNull);
      expect(at('ohne'), isNull);
    });

    const members = [
      MemberInfo(userId: '@anna:matrix.test', name: 'Anna', isOwn: true),
      MemberInfo(userId: '@b1:matrix.test', name: 'Bert', isOwn: false),
      MemberInfo(userId: '@b2:matrix.test', name: 'Bert', isOwn: false),
      MemberInfo(userId: '@cm:matrix.test', name: 'Cara Maria', isOwn: false),
    ];

    test('findet Namen, Nachnamen und Matrix-IDs', () {
      List<String> ids(String q) =>
          matchMembers(members, q).map((m) => m.userId).toList();
      expect(ids('mar'), ['@cm:matrix.test']);
      expect(ids('CM'), ['@cm:matrix.test']);
      expect(ids('al'), ['@room']);
      expect(ids('ann'), isEmpty);
    });

    test('bei gleichen Namen zählt nur die Auswahl', () {
      List<String> ids(Map<String, String> picked) => mentionsFor(
        '@Bert',
        members,
        picked,
        group: false,
      ).map((m) => m.userId).toList();
      expect(ids({}), ['@cm:matrix.test']);
      expect(ids({'Bert': '@b2:matrix.test'}), [
        '@b2:matrix.test',
        '@cm:matrix.test',
      ]);
    });
  });

  test('in einer Zeile steht der Text ohne Zeichen', () {
    expect(
      oneLine(message('1', '**a**', formatted: '<b>a</b><ul><li>b</li></ul>')),
      'a • b',
    );
  });
}
