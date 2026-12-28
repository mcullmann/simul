import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/guard.dart';
import 'package:messenger/src/plugins/market/categories.dart';
import 'package:messenger/src/plugins/market/days.dart';
import 'package:messenger/src/plugins/market/deal.dart';
import 'package:messenger/src/plugins/market/listing.dart';
import 'package:messenger/src/plugins/market/money.dart';
import 'package:messenger/src/plugins/market/search.dart';

import '../support/market.dart';
import '../support/slow_text.dart';

void main() {
  group('Beträge', () {
    test('werden deutsch gezeigt', () {
      expect(euros(0), '0 €');
      expect(euros(1250), '12,50 €');
      expect(euros(1205), '12,05 €');
      expect(euros(123456700), '1.234.567 €');
    });

    test('werden gelesen, wie man sie tippt', () {
      expect(parseEuros('12'), 1200);
      expect(parseEuros(' 12,5 €'), 1250);
      expect(parseEuros('12.50'), 1250);
      expect(parseEuros('1.250'), 125000);
      expect(parseEuros('1.250,99'), 125099);
      for (final bad in ['', '-1', 'abc', '1,234,5', '12,', '1e5']) {
        expect(parseEuros(bad), isNull, reason: bad);
      }
    });
  });

  group('Tage', () {
    test('ein Zeitraum ordnet und überschneidet sich', () {
      final a = DaySpan(DateTime(2027, 3, 30), DateTime(2027, 3, 27));
      expect(a.toJson(), ['2027-03-27', '2027-03-30']);
      // Am 28.3.2027 wird die Uhr umgestellt.
      expect(a.days, 4);
      expect(
        a.overlaps(DaySpan(DateTime(2027, 3, 30), DateTime(2027, 4))),
        true,
      );
      expect(
        a.overlaps(DaySpan(DateTime(2027, 3, 31), DateTime(2027, 4))),
        false,
      );
    });

    test('Unsinn wird nicht gelesen', () {
      expect(parseDay('2026-02-31'), isNull);
      expect(parseDay('gestern'), isNull);
      expect(DaySpan.parse(['2026-02-03', '2026-02-01']), isNull);
      expect(DaySpan.parse(['2026-01-01', '2036-01-01']), isNull);
      expect(DaySpan.parse('x'), isNull);
    });
  });

  group('Anzeige', () {
    test('übersteht den Weg über die Karte', () {
      final listing = Listing(
        key: 'abcdefgh12345678',
        type: ListingType.lend,
        title: 'Bohrmaschine',
        text: 'Mit Koffer',
        category: 'home',
        part: 'tools',
        cents: 500,
        unit: PriceUnit.day,
        deposit: 5000,
        condition: Condition.good,
        shipping: true,
        shippingCents: 499,
        place: hameln,
        attributes: const {'width': 30, 'color': 'Blau'},
        booked: [DaySpan(DateTime(2027), DateTime(2027, 1, 3))],
        isTrader: true,
        until: DateTime.utc(2027, 2),
      );
      final back = Listing.parse(listing.toData())!;
      expect(back.toData(), listing.toData());
      expect(back.priceLabel, '5 € / Tag');
      expect(
        back.isFree(DaySpan(DateTime(2027, 1, 4), DateTime(2027, 1, 5))),
        true,
      );
      expect(
        back.isFree(DaySpan(DateTime(2027, 1, 3), DateTime(2027, 1, 5))),
        false,
      );
    });

    test('ohne Titel, Kennung oder Art ist sie keine', () {
      final good = sample().toData();
      expect(Listing.parse(good), isNotNull);
      for (final (key, value) in <(String, Object?)>[
        ('v', 2),
        ('type', 'steal'),
        ('key', 'KURZ'),
        ('key', 5),
        ('title', ' \n '),
        ('title', null),
        ('until', '2026-13-01'),
      ]) {
        expect(Listing.parse({...good, key: value}), isNull, reason: key);
      }
    });

    test('kaputte Angaben fallen einzeln weg', () {
      final listing = Listing.parse({
        ...sample().toData(),
        'title': 'A\nB',
        'cents': -5,
        'oldCents': 'viel',
        'category': 'gibtsnicht',
        'part': 'tools',
        'condition': 3,
        'place': {'name': 'X', 'lat': 900, 'lon': 0},
        'booked': [
          1,
          ['2026-01-01', '2026-01-02'],
          null,
        ],
        'attributes': {'width': 'breit', 'x': 1},
        'pickup': 'ja',
      })!;
      expect(listing.title, 'A B');
      expect(listing.cents, isNull);
      expect(listing.oldCents, isNull);
      expect(listing.category, 'other');
      expect(listing.part, isNull);
      expect(listing.condition, isNull);
      expect(listing.place, isNull);
      expect(listing.booked, hasLength(1));
      expect(listing.attributes, isEmpty);
    });

    test('Auswahl und Zahlen müssen zur Kategorie passen', () {
      final listing = Listing.parse({
        ...sample(category: 'car').toData(),
        'attributes': {
          'fuel': 'Kernkraft',
          'mileage': 90000,
          'year': double.nan,
        },
      })!;
      expect(listing.attributes, {'mileage': 90000});
    });

    test('der Preis steht in jeder Art richtig da', () {
      expect(sample(type: ListingType.give, cents: 5).priceLabel, 'Geschenkt');
      expect(
        sample(cents: 8000, priceKind: PriceKind.negotiable).priceLabel,
        '80 € VB',
      );
      expect(
        sample(type: ListingType.want, cents: 8000).priceLabel,
        'bis 80 €',
      );
      expect(
        sample(type: ListingType.lend, cents: null).priceLabel,
        'Kostenlos',
      );
      expect(sample(cents: null).priceLabel, 'Auf Anfrage');
    });

    test('sie läuft ab und lässt sich pausieren', () {
      final now = DateTime(2026, 12, 24, 23);
      final at = DateTime(2026, 12, 20);
      bool seen(Listing listing, {DateTime? at0}) =>
          ad('1', listing, at: at0 ?? at).isVisible(now);
      expect(seen(sample(until: DateTime.utc(2026, 12, 24))), true);
      expect(seen(sample(until: DateTime.utc(2026, 12, 23))), false);
      expect(seen(sample(state: ListingState.paused)), false);
      // Niemand kann länger stehen oder aus der Zukunft kommen.
      expect(seen(sample(), at0: DateTime(2026, 10)), false);
      expect(seen(sample(), at0: DateTime(2027)), false);
    });

    test('noch einmal gesendet zählt sie nicht als neu', () {
      final at = DateTime(2026, 12, 20);
      PluginCard card(int since) {
        final card = adCard('1', sample(), at: at);
        card.data['since'] = since;
        return card;
      }

      final start = DateTime(2026, 12, 3);
      expect(Ad.of(card(start.millisecondsSinceEpoch))!.at, start);
      expect(Ad.of(card(DateTime(2027).millisecondsSinceEpoch))!.at, at);
    });

    test('unsichtbare Zeichen fallen weg, Emojis bleiben', () {
      final data = sample().toData()
        ..['title'] = 'Re\u202Egal\u200B 👩‍🔧'
        ..['text'] = 'a\u0007b\nc';
      final listing = Listing.parse(data)!;
      expect(listing.title, 'Regal 👩‍🔧');
      expect(listing.text, 'ab\nc');
    });

    test('der ungefähre Ort nennt kein Viertel', () {
      final rough = roughPlace(hannover);
      expect(rough.postcode, '');
      expect(placeFrom(placeToData(rough))!.lat, 52.4);
      expect(rough.distanceTo(hannover), lessThan(8));
    });

    test('Kennungen der Kategorien sind eindeutig', () {
      expect({for (final c in categories) c.id}, hasLength(categories.length));
      for (final c in categories) {
        expect({
          for (final a in c.attributes) a.id,
        }, hasLength(c.attributes.length));
      }
    });
  });

  group('Suche', () {
    final desk = ad('desk', sample(title: 'Schreibtisch Eiche', cents: 8000));
    final bike = ad(
      'bike',
      sample(
        title: 'Kinderrad 16 Zoll',
        category: 'bike',
        part: 'kids',
        cents: 4500,
        place: hannover,
        attributes: {'wheel': 16},
      ),
      at: DateTime(2026, 12, 20),
    );
    final gift = ad(
      'gift',
      sample(title: 'Umzugskartons', type: ListingType.give, cents: null),
      at: DateTime(2026, 12, 23),
    );
    final far = ad(
      'far',
      sample(title: 'Lampe', cents: 2000, place: muenchen, shipping: true),
      at: DateTime(2026, 12, 22),
    );
    final ads = [desk, bike, gift, far];
    List<String> found(Query query, {PluginPlace? home}) => [
      for (final ad in search(ads, query, home: home)) ad.listing.title,
    ];

    test('findet Wörter ohne Rücksicht auf Umlaute und schließt aus', () {
      expect(found(const Query(words: 'SCHREIBTISCH eiche')), [
        'Schreibtisch Eiche',
      ]);
      expect(found(const Query(words: 'muenchen')), ['Lampe']);
      expect(found(const Query(words: 'München')), ['Lampe']);
      expect(found(const Query(words: 'eiche -schreibtisch')), isEmpty);
      expect(found(const Query(words: '-kinderrad')), hasLength(3));
      expect(found(const Query(words: ' - ')), hasLength(4));
    });

    test('findet andere Formen, andere Wörter und Tippfehler', () {
      Set<String> titles(String words, List<String> all) => {
        for (final found in search(
          [for (final t in all) ad('1', sample(title: t, category: 'other'))],
          Query(words: words),
          typos: true,
        ))
          found.listing.title,
      };
      for (final (title, words) in [
        ('Rennrad', 'Rennräder'),
        ('Fahrrad', 'Farrad'),
        ('Ecksofa', 'Couch'),
        ('Regale', 'Regal'),
        ('Tische', 'Tisch'),
        ('Stühle', 'Stuhl'),
        ('iPhone 13', 'iphone13'),
        ('Kühlschrank', 'kuhlschrank'),
        ('Kuehlschrank', 'Kühlschrank'),
        ('Staubsauger', 'Stuabsauger'),
      ]) {
        expect(titles(words, [title]), {title}, reason: '$words → $title');
      }
      expect(titles('iphone 13', ['iPhone 130', 'iPhone 12']), isEmpty);
      expect(titles('Lampe', ['Rampe', 'Tisch']), isEmpty);
      // Genaues zuerst.
      final ads = [
        ad('1', sample(title: 'Kommade')),
        ad(
          '2',
          sample(title: 'Kommode'),
          at: DateTime.now().subtract(const Duration(days: 9)),
        ),
      ];
      expect(
        search(
          ads,
          const Query(words: 'Kommode'),
          typos: true,
        ).map((a) => a.card.id),
        ['2', '1'],
      );
      // Ein Suchauftrag meldet nur Genaues.
      expect(search(ads, const Query(words: 'Kommode')), hasLength(1));
    });

    test('der Umkreis lässt Versand durch', () {
      expect(found(const Query(radiusKm: 25), home: hameln), [
        'Schreibtisch Eiche',
        'Umzugskartons',
        'Lampe',
      ]);
      expect(found(const Query(radiusKm: 50), home: hameln), hasLength(4));
      expect(found(const Query(radiusKm: 5)), hasLength(4));
    });

    test('filtert nach Preis, Art und Angaben', () {
      expect(found(const Query(maxCents: 5000)), [
        'Umzugskartons',
        'Lampe',
        'Kinderrad 16 Zoll',
      ]);
      expect(found(const Query(types: {ListingType.give})), ['Umzugskartons']);
      expect(
        found(
          const Query(
            category: 'bike',
            attributes: {
              'wheel': [14, 18],
            },
          ),
        ),
        ['Kinderrad 16 Zoll'],
      );
      expect(
        found(
          const Query(
            category: 'bike',
            attributes: {
              'wheel': [20, null],
            },
          ),
        ),
        isEmpty,
      );
    });

    test('sortiert, Unbekanntes kommt zuletzt', () {
      expect(found(const Query(sort: Sort.cheapest)).first, 'Umzugskartons');
      expect(
        found(const Query(sort: Sort.dearest)).first,
        'Schreibtisch Eiche',
      );
      expect(
        found(const Query(sort: Sort.nearest), home: muenchen).first,
        'Lampe',
      );
    });

    test('übersteht das Speichern', () {
      const query = Query(
        words: 'rad',
        types: {ListingType.sell},
        category: 'bike',
        part: 'kids',
        maxCents: 9000,
        radiusKm: 25,
        conditions: {Condition.good},
        picturesOnly: true,
        attributes: {
          'wheel': [14, null],
        },
        sort: Sort.nearest,
      );
      expect(Query.fromJson(query.toJson()).toJson(), query.toJson());
      expect(Query.fromJson('x').isEmpty, true);
      expect(Query.fromJson({'words': 3, 'types': 'x'}).isEmpty, true);
    });
  });

  group('Gesuch und Angebot', () {
    final wanted = ad(
      'w',
      sample(
        title: 'Suche Kinderfahrrad',
        type: ListingType.want,
        category: 'bike',
        cents: 5000,
      ),
      sender: bert,
    );

    List<Ad> matching(Listing own) =>
        counterparts(own, [wanted], me: '@anna:x');

    test('finden sich', () {
      final offer = sample(
        title: 'Kinderfahrrad 16 Zoll',
        category: 'bike',
        cents: 6000,
      );
      expect(matching(offer), [wanted]);
      expect(
        counterparts(wanted.listing, [
          ad('o', offer, sender: anna),
        ], me: bert.id),
        hasLength(1),
      );
    });

    test(
      'nicht bei zu hohem Preis, zu großer Entfernung oder anderer Ware',
      () {
        Listing offer({
          int cents = 4000,
          PluginPlace place = hameln,
          String title = 'Kinderfahrrad',
        }) =>
            sample(title: title, category: 'bike', cents: cents, place: place);
        expect(matching(offer()), hasLength(1));
        expect(matching(offer(cents: 9000)), isEmpty);
        expect(matching(offer(place: muenchen)), isEmpty);
        expect(matching(offer(title: 'Suche gebrauchte Lampe')), isEmpty);
      },
    );

    test('nicht mit eigenen Anzeigen', () {
      expect(
        counterparts(sample(title: 'Kinderfahrrad'), [wanted], me: bert.id),
        isEmpty,
      );
    });
  });

  group('Handel', () {
    PluginCard offer(String id, PluginUser from, int cents) =>
        chatCard(id, from, Offer(cents: cents).toDraft());
    PluginCard answer(PluginCard to, PluginUser from, {required bool yes}) =>
        chatCard('a${to.id}', from, answerDraft(to, yes: yes));

    test('nur der andere kann annehmen', () {
      final first = offer('1', anna, 5000);
      expect(
        Deal.of([first, answer(first, anna, yes: true)]).replies['1'],
        Reply.open,
      );
      final deal = Deal.of([first, answer(first, bert, yes: true)]);
      expect(deal.replies['1'], Reply.accepted);
      expect(deal.agreed, first);
    });

    test('ein Gegenvorschlag ersetzt den offenen', () {
      final first = offer('1', anna, 5000), second = offer('2', bert, 6000);
      final late = answer(first, bert, yes: true);
      final deal = Deal.of([first, second, late]);
      expect(deal.replies, {'1': Reply.replaced, '2': Reply.open});
      expect(deal.agreed, isNull);
    });

    test('Zurückziehen und Ablehnen, danach zählt keine Antwort mehr', () {
      final first = offer('1', anna, 5000);
      final gone = Deal.of([
        first,
        answer(first, anna, yes: false),
        answer(first, bert, yes: true),
      ]);
      expect(gone.replies['1'], Reply.withdrawn);
      expect(gone.agreed, isNull);
    });

    test('Übergabe und Preis stören sich nicht, erledigt ist es zu zweit', () {
      final price = offer('1', anna, 5000);
      final meet = chatCard(
        '2',
        bert,
        Meet(at: DateTime(2027, 1, 2, 18), place: 'Markt').toDraft(),
      );
      final cards = [
        price,
        meet,
        answer(price, bert, yes: true),
        answer(meet, anna, yes: true),
        chatCard('h1', anna, handoverDraft),
      ];
      final deal = Deal.of(cards);
      expect((deal.agreed, deal.meeting, deal.isDone), (price, meet, false));
      expect(
        Deal.of([...cards, chatCard('h2', anna, handoverDraft)]).isDone,
        false,
      );
      expect(
        Deal.of([...cards, chatCard('h3', bert, handoverDraft)]).isDone,
        true,
      );
    });

    test('kaputte Karten stören nicht', () {
      final deal = Deal.of([
        for (final data in <Map<String, dynamic>>[
          {},
          {'v': 1, 'cents': 'x'},
          {'v': 1, 'to': 7, 'yes': 'ja'},
          {'v': 1, 'at': 1e30},
        ])
          for (final kind in [offerKind, meetKind, answerKind])
            chatCard('x', bert, CardDraft(kind: kind, data: data, text: '')),
      ]);
      expect(deal.replies, isEmpty);
    });

    test('ein geänderter Vorschlag gilt nicht, auch nicht angenommen', () {
      final offer = chatCard('o', bert, const Offer(cents: 7000).toDraft());
      final yes = chatCard('a', anna, answerDraft(offer, yes: true));
      expect(yes.text, 'Angenommen: 70 €');
      expect(Deal.of([offer, yes]).agreed, isNotNull);
      final changed = chatCard(
        'o',
        bert,
        const Offer(cents: 700).toDraft(),
        edited: true,
      );
      final deal = Deal.of([changed, yes]);
      expect(deal.agreed, isNull);
      expect(deal.replies['o'], Reply.changed);
    });

    test('bearbeitete Antworten, Bestätigungen und Anfänge gelten nicht', () {
      PluginCard edit(PluginCard card, [Map<String, dynamic>? data]) =>
          chatCard(
            card.id,
            card.sender,
            CardDraft(kind: card.kind, data: data ?? card.data, text: ''),
            edited: true,
          );
      final offer = chatCard('o', bert, const Offer(cents: 4000).toDraft());
      for (final yes in [true, false]) {
        final answer = chatCard('a', anna, answerDraft(offer, yes: yes));
        final flipped = edit(answer, {...answer.data, 'yes': !yes});
        final deal = Deal.of([offer, flipped]);
        expect(deal.agreed, isNull);
        expect(deal.replies['o'], Reply.changed);
      }
      final done = Deal.of([
        chatCard('1', anna, handoverDraft),
        edit(chatCard('2', bert, handoverDraft)),
      ]);
      expect(done.isDone, false);
      final intro = chatCard(
        'i',
        bert,
        introDraft([ad('1', sample(), sender: anna)]),
      );
      final next = chatCard(
        'j',
        bert,
        introDraft([ad('2', sample(key: 'bbbbbbbb2'), sender: anna)]),
      );
      Topic? of(List<PluginCard> cards) =>
          Topic.of(cards, me: anna.id, peer: bert.id);
      expect(of([intro]), isNotNull);
      expect(of([edit(intro), next]), isNull);
    });

    test('ein Gespräch gehört nur zu Anzeigen der Beteiligten', () {
      final own = ad('1', sample(), sender: anna);
      final other = ad('2', sample(key: 'bbbbbbbb2'), sender: anna);
      String? found(List<PluginCard> cards) =>
          Topic.of(cards, me: anna.id, peer: bert.id)?.ads.single;
      final first = chatCard('i', bert, introDraft([own]));
      expect(found([first]), own.id);
      // Eine spätere Karte schiebt keine andere Anzeige unter.
      expect(
        found([
          first,
          chatCard('j', bert, introDraft([other])),
        ]),
        own.id,
      );
      // Der Besitzer fragt nicht selbst an.
      expect(
        found([
          chatCard('i', anna, introDraft([own])),
        ]),
        isNull,
      );
      const carla = PluginUser(id: '@carla:matrix.test', name: 'Carla');
      final foreign = ad('3', sample(), sender: carla);
      expect(
        found([
          chatCard('i', bert, introDraft([foreign])),
        ]),
        isNull,
      );
    });
  });

  group('Sicherheit', () {
    List<Risk> risks(String text) => risksIn(text, Risk.values.toSet());

    test('erkennt bekannte Maschen', () {
      expect(risks('Mein Kurier bringt das Geld'), contains(Risk.courier));
      expect(risks('Schick mir den SMS-Code'), contains(Risk.code));
      expect(risks('Zahl per PayPal Freunde und Familie'), [Risk.prepay]);
      expect(risks('Schreib mir auf WhatsApp'), [Risk.elsewhere]);
      expect(risks('Hier bezahlen: https://sicher-pay.top/x'), [Risk.link]);
    });

    test('erkennt aktuelle Maschen', () {
      for (final (text, risk) in [
        ('Scan bitte den QR-Code, um das Geld zu erhalten', Risk.payout),
        ('Ich habe über Sicher bezahlen gezahlt', Risk.payout),
        ('Bestätige hier: sicher-zahlung.support', Risk.link),
        ('Bestätige unter pay-de.online/8374', Risk.link),
        (
          'Ich habe zu viel überwiesen, schick mir bitte 50 Euro zurück',
          Risk.overpaid,
        ),
        ('Bitte überweise die Versandkosten über Wise vorab', Risk.prepay),
        ('Zahle bitte per PayPal Freunde', Risk.prepay),
        ('PayPal F&F geht auch', Risk.prepay),
        (
          'Gib mir deine Handynummer, ich schreibe dir bei Signal',
          Risk.elsewhere,
        ),
        ('Schick mir ein Foto von deinem Ausweis', Risk.papers),
        ('Your payment is waiting, enter your card details', Risk.payout),
        ('Sag mir kurz die PIN', Risk.code),
        ('Den Schlüssel schicke ich per Post', Risk.deposit),
        // Füllung davor und dahinter auch nicht.
        (
          '${'x ' * 2100}Scan den QR-Code, um das Geld zu erhalten${' x' * 4000}',
          Risk.payout,
        ),
        ('${'x' * 3990} Schick mir den SMS-Code', Risk.code),
        // Unsichtbare Zeichen helfen nicht.
        ('Schick mir den SMS-Co\u200Bde', Risk.code),
      ]) {
        expect(risks(text), contains(risk), reason: text);
      }
    });

    test('lässt gewöhnliche Sätze in Ruhe', () {
      for (final text in [
        'Hallo, ist das noch da?',
        'Ich kann morgen um 18 Uhr abholen, 50 Euro bar?',
        'Passt der Tisch in einen Kombi?',
        'Versand mit DHL wäre super.',
        'Ich verschicke mit DHL, Versand bezahlst du',
        'Anzahlung ist nicht nötig',
        'Der QR Code auf dem Karton fehlt',
        'Der Verstärker hat ein gutes Signal',
        'Die Pin am Stecker ist verbogen',
        'Kannst du es per Post schicken? Ich zahle vorab',
        'Der Schlüssel ist dabei, Versand möglich',
        'Handy ist kaputt, Nummer steht hinten drauf',
      ]) {
        expect(risks(text), isEmpty, reason: text);
      }
    });

    test('außerhalb des Handels sind Kurier und Messenger alltäglich', () {
      expect(risksIn('Der Kurier war da, schreib mir auf WhatsApp'), isEmpty);
    });

    test('eine riesige Nachricht hält nichts auf', () {
      expectWithin(const Duration(seconds: 1), () {
        for (final text in ['a' * 60000, 'a-' * 30000, 'ups ' * 15000]) {
          risks(text);
        }
      });
    });

    test('erkennt zu viel Persönliches in einer Anzeige', () {
      expect(tooPersonal('Ruf an: 05151 1234567'), ['eine Telefonnummer']);
      expect(tooPersonal('0049 5151 1234567'), hasLength(1));
      expect(tooPersonal('Am Markt 3'), ['eine genaue Adresse']);
      expect(tooPersonal('Größe 0123 456 789'), isEmpty);
      expect(tooPersonal('Musterstraße 12'), ['eine genaue Adresse']);
      expect(tooPersonal('anna@example.org'), ['eine E-Mail-Adresse']);
      expect(tooPersonal('Regal 85 breit, 200 hoch, 25 tief'), isEmpty);
    });
  });
}
