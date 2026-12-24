import '../../plugin/api.dart';
import 'days.dart';
import 'listing.dart';
import 'money.dart';

/// Karten im Gespräch.
const introKind = 'intro';
const offerKind = 'offer';
const meetKind = 'meet';
const answerKind = 'answer';
const handoverKind = 'handover';

/// Was beim Beginn eines Gesprächs für den Server lesbar mitgeht: nur, welche
/// Anzeige gemeint ist, nicht ihr Inhalt.
Map<String, dynamic> aboutAd(Ad ad) => {
  'board': ad.card.roomId,
  'key': ad.listing.key,
  'owner': ad.card.sender.id,
};

/// Die Anzeige eines Gesprächs. Nur wer daran teilnimmt, kann ihr Besitzer sein.
String? adIdOf(PluginChat chat, String me) {
  final key = chat.about['key'], owner = chat.about['owner'];
  if (key is! String || owner is! String) return null;
  return owner == me || owner == chat.peer ? adId(owner, key) : null;
}

/// Ein Stand der Anzeige, damit das Gespräch auch ohne sie verständlich bleibt.
CardDraft introDraft(Ad ad) => CardDraft(
  kind: introKind,
  data: {
    'v': 1,
    'title': ad.listing.title,
    'price': ad.listing.priceLabel,
    'type': ad.listing.type.name,
  },
  text: 'Es geht um: ${ad.listing.title} (${ad.listing.priceLabel})',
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
      note: note is String ? note.trim() : '',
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
      place: place is String ? place.trim() : '',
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

CardDraft answerDraft(PluginCard to, {required bool yes}) => CardDraft(
  kind: answerKind,
  data: {'v': 1, 'to': to.id, 'yes': yes},
  text: to.isOwn && !yes
      ? 'Vorschlag zurückgezogen'
      : (yes ? 'Angenommen' : 'Abgelehnt'),
);

const handoverDraft = CardDraft(
  kind: handoverKind,
  data: {'v': 1},
  text: 'Die Übergabe hat geklappt.',
);

enum Reply { open, accepted, declined, withdrawn, replaced }

/// Wo ein Gespräch steht, gelesen aus seinen Karten.
class Deal {
  Deal._(this.replies, this.agreed, this.meeting, this.confirmed);

  factory Deal.of(List<PluginCard> cards) {
    final replies = <String, Reply>{};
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
        open[card.kind] = card;
        proposals[card.id] = card;
        replies[card.id] = Reply.open;
        continue;
      }
      if (card.kind == handoverKind) confirmed.add(card.sender.id);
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
      replies[proposal.id] = own
          ? Reply.withdrawn
          : (yes ? Reply.accepted : Reply.declined);
      open.remove(proposal.kind);
      if (!yes) continue;
      if (proposal.kind == offerKind) {
        agreed = proposal;
      } else {
        meeting = proposal;
      }
    }
    return Deal._(replies, agreed, meeting, confirmed);
  }

  /// Der Stand jedes Vorschlags nach Kennung.
  final Map<String, Reply> replies;

  /// Der zuletzt angenommene Vorschlag.
  final PluginCard? agreed;
  final PluginCard? meeting;

  /// Wer die Übergabe bestätigt hat.
  final Set<String> confirmed;

  bool get isDone => confirmed.length > 1;
}
