import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'search.dart';

/// Kartenarten im Gespräch. Sie stehen auf dem Server und ändern sich nie.
const answerKind = 'answer';
const infoKind = 'info';

/// Zusage oder Absage für eine Wohnung.
enum Answer {
  yes(AskerStep.yes),
  no(AskerStep.no);

  const Answer(this.step);

  /// Der Stand, der daraus folgt.
  final AskerStep step;

  static Answer? of(PluginCard card) =>
      card.kind == answerKind ? card.data.pick('answer', values) : null;

  /// Die jüngste Antwort von [who]. Bearbeitete zählen nicht: Sie behalten
  /// ihren Zeitpunkt, könnten also aus einer Absage im Nachhinein eine Zusage
  /// machen.
  static Answer? latest(List<PluginCard> cards, String? who) {
    PluginCard? newest;
    for (final card in cards) {
      if (card.sender.id != who || card.edited || of(card) == null) continue;
      if (newest == null || !card.at.isBefore(newest.at)) newest = card;
    }
    return newest == null ? null : of(newest);
  }

  CardDraft toDraft(String text) => CardDraft(
    kind: answerKind,
    data: {'v': 1, 'answer': name, if (text.isNotEmpty) 'text': text},
    text: [
      this == yes ? 'Zusage für die Wohnung' : 'Absage für die Wohnung',
      if (text.isNotEmpty) text,
    ].join('\n'),
  );
}

/// Ab wann jemand nach etwas fragen darf. Folgt der Orientierungshilfe der
/// Datenschutzkonferenz zu Selbstauskünften, Fassung Januar 2026.
enum InfoStage {
  visit('Für die Besichtigung', 'Mehr braucht vorher niemand.'),
  wanted(
    'Wenn du die Wohnung willst',
    'Erst, wenn du sie gesehen hast und mieten möchtest.',
  ),
  promised('Nach der Zusage', 'Erst, wenn der Vertrag nur noch davon abhängt.');

  const InfoStage(this.label, this.hint);

  final String label;
  final String hint;
}

/// Eine Angabe der Selbstauskunft. Was Vermieter nicht fragen dürfen, etwa
/// Familienstand oder Herkunft, gibt es hier nicht.
enum InfoItem {
  name(InfoStage.visit, 'Name'),
  address(InfoStage.visit, 'Anschrift'),
  wbs(InfoStage.visit, 'Wohnberechtigungsschein', ['Vorhanden']),
  adults(InfoStage.wanted, 'Erwachsene, die einziehen'),
  children(InfoStage.wanted, 'Kinder, die einziehen'),
  job(InfoStage.wanted, 'Beruf'),
  employer(InfoStage.wanted, 'Arbeitgeber'),
  income(InfoStage.wanted, 'Nettoeinkommen im Monat mindestens'),
  pets(InfoStage.wanted, 'Haustiere außer Kleintieren'),
  insolvency(InfoStage.wanted, 'Laufende Insolvenz', ['Nein', 'Ja']),
  eviction(
    InfoStage.wanted,
    'Räumungstitel wegen Mietschulden in den letzten fünf Jahren',
    ['Nein', 'Ja'],
  );

  const InfoItem(this.stage, this.label, [this.answers = const []]);

  final InfoStage stage;
  final String label;

  /// Leer heißt freier Text.
  final List<String> answers;

  static const maxText = 200;
}

/// Die eigene Selbstauskunft. Sie liegt nur auf diesem Gerät, bis man einzelne
/// Angaben an jemanden sendet.
class SelfInfo {
  const SelfInfo([this.values = const {}]);

  factory SelfInfo.fromJson(Object? json) =>
      SelfInfo(json is Map ? readItems(json) : const {});

  final Map<InfoItem, String> values;

  SelfInfo having(InfoItem item, String value) => SelfInfo({
    for (final MapEntry(:key, value: old) in values.entries)
      if (key != item) key: old,
    if (value.trim().isNotEmpty) item: value.trim(),
  });

  Map<String, dynamic> toJson() => itemsToJson(values);
}

Map<String, dynamic> itemsToJson(Map<InfoItem, String> items) => {
  for (final MapEntry(:key, :value) in items.entries) key.name: value,
};

/// Liest Angaben, auch fremde. Unbekanntes und Unpassendes fällt weg.
Map<InfoItem, String> readItems(Map<dynamic, dynamic> json) => {
  for (final item in InfoItem.values)
    if (json.text(item.name, InfoItem.maxText) case final value
        when value.isNotEmpty &&
            (item.answers.isEmpty || item.answers.contains(value)))
      item: value,
};

CardDraft infoDraft(Map<InfoItem, String> items, List<CardImage> images) =>
    CardDraft(
      kind: infoKind,
      data: {'v': 1, 'items': itemsToJson(items)},
      text: [
        'Selbstauskunft',
        for (final MapEntry(:key, :value) in items.entries)
          '${key.label}: $value',
        if (images.isNotEmpty) 'Nachweise: ${images.length}',
      ].join('\n'),
      images: images,
    );

/// Bis wohin man in diesem Gespräch gehen kann. [wants] ist die eigene Aussage,
/// die Wohnung gesehen zu haben und mieten zu wollen.
InfoStage stageIn(List<PluginCard> cards, String? peer, {required bool wants}) {
  if (!wants) return InfoStage.visit;
  return Answer.latest(cards, peer) == Answer.yes
      ? InfoStage.promised
      : InfoStage.wanted;
}
