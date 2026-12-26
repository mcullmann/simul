import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/kit/ical.dart';
import 'package:messenger/src/plugins/support/meet.dart';
import 'package:messenger/src/plugins/support/post.dart';

void main() {
  test('Krisen werden auch in anderen Worten erkannt', () {
    for (final text in [
      'Ich will einfach nur noch sterben',
      'Ich nehme mir heute das Leben',
      'Ich möchte nicht mehr aufwachen',
      'Ich will meinem Leben ein Ende setzen',
      'Ich wünschte, ich wäre tot',
      'Ohne mich wären alle besser dran',
      'Ich habe Angst, mir etwas anzutun',
      'Ich ritze mich',
      'Seit der Diagnose will ich manchmal nicht mehr leben.',
      'Ich habe mich wieder geritzt',
      // Bewusst: Als ganzer Satz zeigt es lieber einmal zu oft Hilfe.
      'Ich kann nicht mehr',
      'Ich kann einfach nicht mehr.',
    ]) {
      expect(soundsLikeCrisis(text), isTrue, reason: text);
    }
    for (final text in [
      'Ich kann nicht mehr gut laufen.',
      'Ich kann nicht mehr als zwei Stunden sitzen',
      'Ich habe mich geschnitten, beim Kochen.',
      'Mit der Diagnose zu leben ist anstrengend.',
      'Meine Mutter ist gestorben.',
      'Das Rauchen will ich beenden.',
      'Ich will wieder arbeiten.',
      'Seitdem geht es mir besser.',
      'Ich werde morgen nicht da sein.',
    ]) {
      expect(soundsLikeCrisis(text), isFalse, reason: text);
    }
  });

  test('Namen, die nach Amt klingen', () {
    const carer = Carer(org: 'Rheuma-Liga Hameln', contact: 'x');
    for (final name in [
      'Begleitung',
      'Simul',
      'Dr. Weber',
      'Rheuma-Liga Hameln',
      'rheumaliga hameln',
      'Moderatorin',
      'B e g l e i t u n g',
      'Begl. Brandt',
    ]) {
      expect(soundsOfficial(name, carer), isTrue, reason: name);
    }
    for (final name in ['Möwe', 'Andrea', 'Kiesel', 'Simulant', 'Drossel']) {
      expect(soundsOfficial(name, carer), isFalse, reason: name);
    }
  });

  test('Abwerben zu anderen Diensten', () {
    expect(leadsElsewhere('Schreib mir auf WhatsApp'), isTrue);
    expect(leadsElsewhere('Gib mir deine Nummer'), isTrue);
    expect(leadsElsewhere('Ich bin instabil, aber da'), isFalse);
  });

  test('Das Land folgt der Region des Geräts', () {
    expect(HelpCountry.ofRegion('CH'), HelpCountry.ch);
    expect(HelpCountry.ofRegion('at'), HelpCountry.at);
    expect(HelpCountry.ofRegion('US'), HelpCountry.de);
    expect(HelpCountry.ofRegion(null), HelpCountry.de);
  });

  test('Zusammengesetzte Emojis zählen ganz', () {
    expect(fits('👩‍👩‍👧' * 100, 400), isFalse);
    expect(fits('a' * 400, 400), isTrue);
  });

  group('Treffen', () {
    List<String> days(Meet meet, DateTime from, DateTime to) => [
      for (final day in meet.days(from, to)) dayCode(day),
    ];

    test('Im Kalender steht jede Reihe an denselben Tagen', () {
      final (from, to) = (DateTime(2026, 3, 10), DateTime(2027, 3, 1));
      for (final (rhythm, day) in [
        (Rhythm.once, DateTime(2026, 3, 10)),
        (Rhythm.weekly, DateTime(2026, 1, 6)),
        (Rhythm.biweekly, DateTime(2026, 1, 6)),
        (Rhythm.monthly, DateTime(2026, 1, 13)),
        (Rhythm.monthly, DateTime(2026, 1, 30)),
      ]) {
        var meet = Meet(
          title: 'Trauergruppe',
          day: day,
          minutes: 18 * 60,
          rhythm: rhythm,
          place: 'Klinik',
          note: 'Station 3',
        );
        if (rhythm != Rhythm.once) {
          meet = meet.without(meet.days(from, to).elementAt(2));
        }
        final text = writeIcs('', [
          meet.toIcs(meet.days(from, to).first, uid: 'u'),
        ], now: DateTime(2026, 3, 9));
        expect(
          [for (final hit in IcsFile.parse(text).between(from, to)) hit.start],
          [
            for (final day in meet.days(from, to))
              if (!meet.isOff(day)) meet.startOn(day),
          ],
          reason: '$rhythm ab $day',
        );
        for (final word in ['Trauer', 'Klinik', 'Station']) {
          expect(text, isNot(contains(word)));
        }
      }
    });

    test('Jeden Monat am zweiten Dienstag, auch lange danach', () {
      final meet = Meet(
        title: 'Runde',
        day: DateTime(2026, 1, 13),
        minutes: 18 * 60,
        rhythm: Rhythm.monthly,
      );
      expect(meet.rhythmText, 'Jeden Monat am zweiten Dienstag');
      expect(days(meet, DateTime(2026, 1, 1), DateTime(2026, 4, 30)), [
        '20260113',
        '20260210',
        '20260310',
        '20260414',
      ]);
      expect(days(meet, DateTime(2029, 5, 1), DateTime(2029, 5, 31)), [
        '20290508',
      ]);
    });

    test('Der fünfte heißt der letzte', () {
      final meet = Meet(
        title: 'Runde',
        day: DateTime(2026, 1, 30),
        minutes: 600,
        rhythm: Rhythm.monthly,
      );
      expect(meet.rhythmText, 'Jeden Monat am letzten Freitag');
      expect(days(meet, DateTime(2026, 1, 1), DateTime(2026, 4, 1)), [
        '20260130',
        '20260227',
        '20260327',
      ]);
    });

    test('Wochen, Zeitumstellung, Absagen und fremde Angaben', () {
      final meet = Meet(
        title: 'Runde',
        day: DateTime(2026, 3, 22),
        minutes: 18 * 60,
        rhythm: Rhythm.biweekly,
      );
      expect(days(meet, DateTime(2026, 3, 23), DateTime(2026, 4, 30)), [
        '20260405',
        '20260419',
      ]);
      expect(meet.startOn(DateTime(2026, 4, 5)).hour, 18);
      final off = meet.without(DateTime(2026, 4, 5));
      expect(off.isOff(DateTime(2026, 4, 5)), isTrue);
      expect(Meet.of(off.toData())!.toData(), off.toData());
      expect(Meet.of(const {'title': 'x', 'day': '20261399'}), isNull);
      expect(
        Meet.of(const {'title': 'x', 'day': '20260405', 'minutes': 5000}),
        isNull,
      );
    });
  });
}
