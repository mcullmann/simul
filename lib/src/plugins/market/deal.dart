import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show visibleText;
import 'days.dart';
import 'listing.dart';
import 'money.dart';

/// Karten im Gespräch.
const introKind = 'intro';
const offerKind = 'offer';
const meetKind = 'meet';
const answerKind = 'answer';
const handoverKind = 'handover';

/// Die Anzeige, um die es in einem Gespräch geht. Sie steht nur in der ersten,
/// verschlüsselten Karte, damit der Server nicht erfährt, wer sich wofür
/// interessiert. Es zählt die erste gültige: Eine spätere könnte eine andere
/// Anzeige unterschieben. Sie stammt immer von dem, der angefragt hat, also nie
/// vom Besitzer.
String? adIdIn(List<PluginCard> cards, {required String me, String? peer}) {
  for (final card in cards) {
    if (card.kind != introKind) continue;
    final key = card.data['key'], owner = card.data['owner'];
    if (key is! String || owner is! String) continue;
    if (card.sender.id == owner || (owner != me && owner != peer)) continue;
    return adId(owner, key);
  }
  return null;
}

/// Ein Stand der Anzeige, damit das Gespräch auch ohne sie verständlich bleibt.
CardDraft introDraft(Ad ad) => CardDraft(
  kind: introKind,
  data: {
    'v': 1,
    'key': ad.listing.key,
    'owner': ad.card.sender.id,
    'cents': ?ad.listing.cents,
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

const handoverDraft = CardDraft(
  kind: handoverKind,
  data: {'v': 1},
  text: 'Die Übergabe ist erfolgt.',
);

enum Reply { open, accepted, declined, withdrawn, replaced, changed }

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
