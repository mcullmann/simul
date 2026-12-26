import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/chat/format.dart';
import 'package:messenger/src/chat/rich_text.dart';
import 'package:messenger/src/emoji/emoji_text.dart';
import 'package:messenger/src/location/place_text.dart';
import 'package:messenger/src/plugin/kit/guard.dart';
import 'package:messenger/src/plugins/dating/danger.dart';
import 'package:messenger/src/plugins/support/post.dart';

import 'support/slow_text.dart';

void main() {
  group('Lange Texte von Fremden halten Simul nicht auf:', () {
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
      expectFast(soundsLikeCrisis, words: ['mir', 'mich a', 'nicht mehr']);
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
