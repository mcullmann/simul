import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show visibleText;
import 'days.dart';
import 'listing.dart';
import 'money.dart';
import 'search.dart';

/// Karten im Gespräch.
const introKind = 'intro';
const offerKind = 'offer';
const meetKind = 'meet';
const answerKind = 'answer';
const handoverKind = 'handover';
const reportKind = 'report';

/// Worum es in einem Gespräch geht. Das steht nur in der ersten,
/// verschlüsselten Karte, damit der Server nicht erfährt, wer sich wofür
/// interessiert.
class Topic {
  const Topic(this.ads, {this.report});

  /// Die Kennungen der Anzeigen, die wichtigste zuerst.
  final List<String> ads;

  /// Bei einer Meldung der Markt, um dessen Aufsicht es geht. Leer, wenn sie
  /// von einem selbst ist. Ob sie gilt, entscheidet [MarketStore.isReport]:
  /// Sonst könnte jeder einem Verkäufer eine amtlich wirkende Meldung schicken.
  final String? report;

  /// Es zählt die erste gültige Karte: Eine spätere könnte eine andere Anzeige
  /// unterschieben. Wer anfragt, ist nie selbst der Besitzer.
  static Topic? of(List<PluginCard> cards, {required String me, String? peer}) {
    for (final card in cards) {
      final report = card.kind == reportKind;
      if (card.kind != introKind && !report) continue;
      // Simul ändert sie nie. Bearbeiten behält Kennung und Zeitpunkt, so ließe
      // sich dem Gespräch nachträglich eine andere Anzeige unterschieben.
      if (card.edited) return null;
      final owner = card.data['owner'];
      if (owner is! String || card.sender.id == owner) continue;
      if (!report && owner != me && owner != peer) continue;
      final keys = {
        for (final key in [
          card.data['key'],
          if (card.data['more'] case final List<dynamic> more) ...more,
        ])
          if (key is String && key.length <= 40) adId(owner, key),
      };
      if (keys.isEmpty) continue;
      return Topic(
        keys.take(maxTogether).toList(),
        report: !report
            ? null
            : card.isOwn
            ? ''
            : '${card.data['board']}',
      );
    }
    return null;
  }

  static Topic? fromJson(Object? json) => switch (json) {
    {'ads': final List<dynamic> ads} => Topic(
      ads.whereType<String>().toList(),
      report: json['report'] is String ? json['report'] as String : null,
    ),
    _ => null,
  };

  Map<String, dynamic> toJson() => {'ads': ads, 'report': ?report};
}

/// So viele Anzeigen passen in eine Anfrage.
const maxTogether = 20;

/// Der Stand der Anzeigen beim Anschreiben, damit das Gespräch auch ohne sie
/// verständlich bleibt. Alle gehören derselben Person.
CardDraft introDraft(List<Ad> ads) {
  final total = totalCents(ads);
  return CardDraft(
    kind: introKind,
    data: {
      'v': 1,
      'key': ads.first.listing.key,
      'owner': ads.first.card.sender.id,
      if (ads.length > 1)
        'more': [for (final ad in ads.skip(1)) ad.listing.key],
      'title': ads.length == 1
          ? ads.first.listing.title
          : '${ads.length} Anzeigen',
      'price': ads.length == 1
          ? ads.first.listing.priceLabel
          : (total == null ? '' : 'zusammen ${euros(total)}'),
    },
    text: [
      'Es geht um:',
      for (final ad in ads) '${ad.listing.title} (${ad.listing.priceLabel})',
    ].join(ads.length == 1 ? ' ' : '\n'),
  );
}

/// Titel und Preis aus der ersten Karte, falls die Anzeige nicht geladen ist.
/// Beides hat die Gegenseite geschrieben: Der Titel steht deshalb gekürzt in
/// Anführungszeichen, und als Preis gilt nur, was wie einer aussieht.
String introLabel(PluginCard card) {
  final title = card.data['title'], price = card.data['price'];
  final line = title is String
      ? visibleText(title).replaceAll(RegExp(r'[\s„“”"]+'), ' ').trim()
      : '';
  if (card.edited || line.isEmpty) return 'Anzeige';
  final short = String.fromCharCodes(line.runes.take(maxTitle));
  return '„$short“${price is String && _price.hasMatch(price) ? ', $price' : ''}';
}

final _price = RegExp(
  r'^(bis |zusammen )?\d{1,3}(\.?\d{3}){0,3}(,\d\d)? €( VB)?'
  r'( / (Tag|Stunde|Monat))?$',
);

/// Was alles zusammen kostet. `null`, wenn ein Preis fehlt oder je Tag gilt.
int? totalCents(List<Ad> ads) {
  var sum = 0;
  for (final ad in ads) {
    final cents = effectiveCents(ad.listing);
    if (cents == null || ad.listing.unit != PriceUnit.once) return null;
    sum += cents;
  }
  return sum <= maxCents ? sum : null;
}

/// Nur diese Gründe zeigt Simul an, nie freien Text.
const reportReasons = [
  'Betrug oder Fälschung',
  'Verboten oder gefährlich',
  'Beleidigend oder anstößig',
  'Falsche Kategorie oder doppelt',
];

/// Eine Meldung an die Aufsicht eines Marktes.
CardDraft reportDraft(Ad ad, String reason) => CardDraft(
  kind: reportKind,
  data: {
    'v': 1,
    'key': ad.listing.key,
    'owner': ad.card.sender.id,
    'board': ad.card.roomId,
    'title': ad.listing.title,
    'reason': reason,
  },
  text:
      'Gemeldete Anzeige: ${ad.listing.title} von ${ad.card.sender.id}\n'
      'Grund: $reason',
);

/// Ein Preisvorschlag, beim Leihen mit Zeitraum.
class Offer {
  const Offer({this.cents, this.span, this.note = ''});

  final int? cents;
  final DaySpan? span;
  final String note;

  static Offer? parse(PluginCard card) {
    if (card.kind != offerKind || card.data['v'] != 1) return null;
    final cents = card.data['cents'], note = card.data['note'];
    final offer = Offer(
      cents: cents is int && cents >= 0 && cents <= maxCents ? cents : null,
      span: DaySpan.parse(card.data['span']),
      note: note is String ? visibleText(note).trim() : '',
    );
    return offer.cents == null && offer.span == null ? null : offer;
  }

  String get label => [
    if (span case final span?) span.label,
    if (cents case final cents?) cents == 0 ? 'kostenlos' : euros(cents),
  ].join(', ');

  CardDraft toDraft() => CardDraft(
    kind: offerKind,
    data: {
      'v': 1,
      'cents': ?cents,
      'span': ?span?.toJson(),
      if (note.isNotEmpty) 'note': note,
    },
    text: ['Vorschlag: $label', if (note.isNotEmpty) note].join('\n'),
  );
}

/// Ein Vorschlag für die Übergabe.
class Meet {
  const Meet({required this.at, required this.place});

  final DateTime at;
  final String place;

  static Meet? parse(PluginCard card) {
    if (card.kind != meetKind || card.data['v'] != 1) return null;
    final at = card.data['at'], place = card.data['place'];
    if (at is! int || at < 0 || at > 8640000000000000) return null;
    return Meet(
      at: DateTime.fromMillisecondsSinceEpoch(at),
      place: place is String ? visibleText(place).trim() : '',
    );
  }

  String get label =>
      '${weekdays[at.weekday - 1]}, ${showDay(at)}, '
      '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')} Uhr';

  CardDraft toDraft() => CardDraft(
    kind: meetKind,
    data: {
      'v': 1,
      'at': at.millisecondsSinceEpoch,
      if (place.isNotEmpty) 'place': place,
    },
    text: ['Übergabe: $label', if (place.isNotEmpty) place].join('\n'),
  );
}

/// Der Text nennt beim Annehmen, was angenommen wurde. So steht es auch dann
/// noch da, wenn der Vorschlag verschwindet.
CardDraft answerDraft(PluginCard to, {required bool yes}) => CardDraft(
  kind: answerKind,
  data: {'v': 1, 'to': to.id, 'yes': yes},
  text: to.isOwn && !yes
      ? 'Vorschlag zurückgezogen'
      : yes
      ? 'Angenommen: ${Offer.parse(to)?.label ?? Meet.parse(to)?.label ?? ''}'
      : 'Abgelehnt',
);

/// Kennung der Erinnerung an eine Übergabe, eine je Gespräch.
String meetReminder(String chatId) => 'meet-$chatId';

const handoverDraft = CardDraft(
  kind: handoverKind,
  data: {'v': 1},
  text: 'Die Übergabe ist erfolgt.',
);

enum Reply { open, accepted, declined, withdrawn, replaced, changed }

/// Wo ein Gespräch steht, gelesen aus seinen Karten.
class Deal {
  Deal._(this.replies, this.answers, this.agreed, this.meeting, this.confirmed);

  factory Deal.of(List<PluginCard> cards) {
    final replies = <String, Reply>{};
    final answers = <String, PluginCard>{};
    final proposals = <String, PluginCard>{};
    // Der jüngste offene Vorschlag je Art.
    final open = <String, PluginCard>{};
    final confirmed = <String>{};
    PluginCard? agreed;
    PluginCard? meeting;
    for (final card in cards) {
      if (Offer.parse(card) != null || Meet.parse(card) != null) {
        // Wer einen neuen Vorschlag macht, ersetzt den offenen davor.
        if (open[card.kind] case final old?) replies[old.id] = Reply.replaced;
        // Simul ändert Vorschläge nie nachträglich. Wer es doch tut, könnte einen
        // schon angenommenen Preis austauschen, deshalb gilt er nicht mehr.
        if (card.edited) {
          open.remove(card.kind);
          replies[card.id] = Reply.changed;
          continue;
        }
        open[card.kind] = card;
        proposals[card.id] = card;
        replies[card.id] = Reply.open;
        continue;
      }
      if (card.kind == handoverKind && !card.edited) {
        confirmed.add(card.sender.id);
      }
      if (card.kind != answerKind) continue;
      final proposal = proposals[card.data['to']];
      final yes = card.data['yes'];
      if (proposal == null ||
          yes is! bool ||
          replies[proposal.id] != Reply.open) {
        continue;
      }
      final own = proposal.sender.id == card.sender.id;
      // Den eigenen Vorschlag kann man nur zurückziehen.
      if (own && yes) continue;
      // Auch eine Zusage, die sich nachträglich ändert, ist keine.
      if (card.edited) {
        replies[proposal.id] = Reply.changed;
        open.remove(proposal.kind);
        continue;
      }
      replies[proposal.id] = own
          ? Reply.withdrawn
          : (yes ? Reply.accepted : Reply.declined);
      open.remove(proposal.kind);
      answers[card.id] = proposal;
      if (!yes) continue;
      if (proposal.kind == offerKind) {
        agreed = proposal;
      } else {
        meeting = proposal;
      }
    }
    return Deal._(replies, answers, agreed, meeting, confirmed);
  }

  /// Der Stand jedes Vorschlags nach Kennung.
  final Map<String, Reply> replies;

  /// Zu jeder Antwort, die gilt, ihr Vorschlag.
  final Map<String, PluginCard> answers;

  /// Der zuletzt angenommene Vorschlag.
  final PluginCard? agreed;
  final PluginCard? meeting;

  /// Wer die Übergabe bestätigt hat.
  final Set<String> confirmed;

  bool get isDone => confirmed.length > 1;
}
