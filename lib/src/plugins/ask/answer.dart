import 'dart:convert';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'sha256.dart';

const answerKind = 'answer';
const thanksKind = 'thanks';

String fingerprintOf(List<Object> parts) =>
    sha256Hex(utf8.encode(jsonEncode(parts)));

/// Ein Verweis auf einen Eintrag: wem er gehört und seine Kennung.
({String owner, String key})? linkIn(Map<dynamic, dynamic> data) {
  final (owner, key) = (data.text('owner', 255), data.text('key', 40));
  return owner.isEmpty || key.isEmpty ? null : (owner: owner, key: key);
}

/// Verweist auf die Antwort, die geholfen hat, und hält ihren Stand fest. Sonst
/// ließe sie sich danach in etwas ganz anderes umschreiben.
class Mark {
  const Mark({required this.owner, required this.key, required this.state});

  factory Mark.to(Entry<Answer> answer) => Mark(
    owner: answer.sender.id,
    key: answer.key,
    state: answer.value.fingerprint(answer.card.images),
  );

  static Mark? of(Map<dynamic, dynamic> data) => switch (linkIn(data)) {
    (:final owner, :final key) => Mark(
      owner: owner,
      key: key,
      state: data.text('state', 64),
    ),
    null => null,
  };

  final String owner;
  final String key;
  final String state;

  /// Kennung der Antwort.
  String get answer => entryId(owner, key);

  Map<String, dynamic> toData() => {'owner': owner, 'key': key, 'state': state};
}

/// Was unter einer Frage steht: eine Antwort oder eine Rückfrage.
class Answer {
  const Answer({
    required this.question,
    required this.text,
    this.asks = false,
    this.asked = '',
    this.changed = false,
  });

  static Answer? of(PluginCard card) {
    final link = linkIn(card.data.child('question'));
    final text = card.data.text('text', maxText);
    if (link == null || text.isEmpty) return null;
    final question = entryId(link.owner, link.key);
    // Die Kennung gehört zur Frage. So kann keine Bearbeitung die Antwort unter
    // eine andere schieben.
    if (!card.data.text('key', 40).startsWith(_prefix(question))) return null;
    return Answer(
      question: question,
      text: text,
      asks: card.data.flag('asks'),
      asked: card.data.text('asked', 64),
      changed: card.edited || card.data.flag('changed'),
    );
  }

  static const maxText = 4000;
  static const maxImages = 4;

  /// Kennung der Frage, samt ihrem Eigentümer.
  final String question;
  final String text;

  /// Eine Rückfrage oder Ergänzung, keine Lösung.
  final bool asks;

  /// Der Stand der Frage, als geantwortet wurde.
  final String asked;
  final bool changed;

  static String _prefix(String question) =>
      '${fingerprintOf([question]).substring(0, 16)}.';

  /// Eine neue Kennung für eine Antwort auf [question].
  static String keyFor(String question) => '${_prefix(question)}${newKey()}';

  /// Ändert sich mit allem, was an der Antwort zu sehen ist.
  String fingerprint(List<PluginImage> images) =>
      fingerprintOf([text, asks, for (final image in images) image.source]);

  Map<String, dynamic> toData() {
    final cut = question.indexOf(' ');
    return {
      'question': {
        'owner': question.substring(0, cut),
        'key': question.substring(cut + 1),
      },
      'text': text,
      if (asks) 'asks': true,
      if (asked.isNotEmpty) 'asked': asked,
      if (changed) 'changed': true,
    };
  }
}
