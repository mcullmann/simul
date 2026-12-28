import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/chat/format.dart';
import 'package:messenger/src/chat/rich_text.dart';
import 'package:messenger/src/emoji/emoji_text.dart';
import 'package:messenger/src/location/place_text.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';
import 'package:messenger/src/plugins/ask/guess.dart';
import 'package:messenger/src/plugins/ask/safety.dart';
import 'package:messenger/src/plugins/ask/search.dart';
import 'package:messenger/src/plugins/dating/danger.dart';
import 'package:messenger/src/plugins/family/aisles.dart';
import 'package:messenger/src/plugins/family/amount.dart';
import 'package:messenger/src/plugins/family/things.dart' show Info;
import 'package:messenger/src/plugins/generations/scam.dart';
import 'package:messenger/src/plugins/living/home.dart' show readMoney;
import 'package:messenger/src/plugins/market/search.dart';
import 'package:messenger/src/plugins/neighbors/check.dart';
import 'package:messenger/src/plugins/players/game.dart';
import 'package:messenger/src/plugins/support/post.dart' hide Info;
import 'package:messenger/src/plugins/tandem/language.dart';
import 'package:messenger/src/plugins/tandem/session.dart';
import 'package:messenger/src/plugins/tandem/words.dart';
import 'package:messenger/src/plugins/tasks/quick.dart';

import 'support/slow_text.dart';

void main() {
  group('Lange Texte von Fremden halten Simul nicht auf:', () {
    test('Links in Nachrichten', () {
      expectFast(
        splitLinks,
        words: [
          'https://',
          'https://a.de/',
          'http://a@',
          'https://a.de/(',
          ')',
        ],
      );
    });
    test('Hinweise im Baukasten', () {
      expectFast(
        risksIn,
        words: [
          ...['kaution', 'miete', 'polizei', 'handy', 'code', 'ausweis', 'pin'],
          ...['schick', 'scan', 'enter', 'zu viel', 'dhl', 'gib', 'schreib'],
          ...['gibhandy', 'gib handy', 'überweis', 'wise', 'größe:', 'nr. 01'],
        ],
      );
      expectFast(tooPersonal, words: ['weg', 'str.']);
    });
    test('Kennenlernen', () {
      expectFast(
        dangerIn,
        words: ['bin', 'bin a', 'sonst', 'sonst schick', 'zeig dein', 'mir'],
      );
    });
    test('Selbsthilfe', () {
      expectFast(
        soundsLikeCrisis,
        words: ['mir', 'mich a', 'nicht mehr', 'ich kann nicht mehr', 'will'],
      );
      expectFast(soundsOfficial, words: ['begl', 'dr.']);
      expectFast(leadsElsewhere, words: ['signal', 'whats', 'meine']);
    });
    test('Generationen', () {
      expectFast(
        warningsIn,
        words: [
          ...['kaution', 'polizei', 'code', 'pin', 'geld', 'schick', 'bote'],
          ...['nummer', 'gold', 'überweis', 'hast du', 'deine', '1.000'],
        ],
      );
    });
    test('Frag jemanden', () {
      expectFast(
        cautionFor,
        words: ['mir', 'mich a', 'atmet', 'atmet a', 'blutet', 'tablette'],
      );
      expectFast(guessTopics, words: ['app', 'back']);
      expectFast(wordsIn, words: ['drucker']);
    });
    test('Nachbarschaft', () {
      expectFast(
        soundsAway,
        words: ['im', 'in', 'ich', 'bin', 'nicht', 'blumen', 'vom 1', 'haus'],
      );
      expectFast(soundsSuspicious, words: ['treibt']);
    });
    test('Marktplatz', () {
      expectFast(fold, words: ['-a', 'a1', 'ae']);
    });
    test('Wohnen', () => expectFast(readMoney, words: ['1.250', '.123']));
    test('Mitspieler', () => expectFast(plainName, words: ['dsa']));
    test('Sprachtandem', () {
      expectFast(runsLeft);
      expectFast((text) => diffWords(text, '$text a'));
      expectFast((text) => includesMeaning(text, text), words: [';']);
      // Wörter und Sätze der Sammlung sind schon beim Lesen begrenzt.
      expectFast((text) {
        final short = text.substring(0, Word.maxFix);
        isRight(short, short);
      }, words: ['a...', '/']);
      expectFast(wordsFromText, words: ['"a"', '"', 'a\tb\n', ' = ']);
    });
    test('Aufgaben', () {
      expectFast(htmlToText, words: ['<a href="https://a">', '<script>', '&']);
      expectFast(isStyledHtml, words: ['<p', '</br ']);
      expectFast(
        (text) => parseQuick(text, now: DateTime(2027)),
        words: ['#a', 'morgen', 'jeden', 'um 1', 'am 1.', '„', 'https://'],
      );
    });
    test('Familie', () {
      const words = ['1 1/2', 'ca. 2', '2-3', '½', 'EL', 'kg', 'Milch 2 l'];
      expectFast(Amount.split, words: words);
      expectFast(Amount.parse, words: words);
      expectFast(Aisle.of, words: ['tk', 'bio']);
      expectFast(Info.looksSecret, words: ['pin', 'passwor']);
    });
    test('Kalender', () {
      for (final field in ['SUMMARY:', 'RRULE:', 'DURATION:', 'DTSTART:']) {
        expectFast(
          (text) => _tolerant(
            () => IcsFile.parse(
              'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART:20270101T100000\r\n'
              '$field$text\r\nEND:VEVENT\r\nEND:VCALENDAR',
            ).events,
          ),
          words: ['FREQ=DAILY;', 'P1D', r'\n', '\n ', '"', ';', '='],
        );
      }
      expectFast(
        (text) => _tolerant(() => DavNode.parse('<a>$text</a>')),
        words: ['&amp;', '&#1'],
      );
      expectFast(
        (text) => _tolerant(
          () => DavNode.parse('<a $text/>').first('a')?.attribute('name'),
        ),
        words: ['name', 'name=', '="'],
      );
    });
    test('Anzeige von Nachrichten', () {
      expectFast(singleLine);
      expectFast(emojiSpan);
      expectFast(parseRich);
    });
    test('Orte', () {
      expectFast(parsePlace);
      expectFast((text) => parsePlace('https://$text'));
    });
  });

  test('Links und Adressen fallen weiter auf', () {
    for (final link in ['http://a.b', 'www.x.y', 'schau: bank-24.shop/x']) {
      expect(risksIn(link), [Risk.link], reason: link);
    }
    expect(risksIn('Treffen um 8.30/9 Uhr am See.'), isEmpty);
    expect(tooPersonal('an a.b+c@post.example'), ['eine E-Mail-Adresse']);
    expect(parsePlace('52.5163,   13.3777')?.lat, 52.5163);
  });
}

/// Unlesbares darf abgelehnt werden, nur nicht aufhalten.
void _tolerant(void Function() read) {
  try {
    read();
  } on FormatException {
    return;
  }
}
