import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const noteKind = 'note';
const echoKind = 'echo';
const shelfKind = 'shelf';
const factKind = 'fact';
const introKind = 'intro';

enum NoteType {
  need(
    'Hilfe gesucht',
    'Kann jemand am Samstag beim Schrank anfassen?',
    Icons.front_hand_outlined,
    7,
    answer: 'Ich helfe',
  ),
  offer(
    'Hilfe angeboten',
    'Ich fahre Donnerstag einkaufen, wer braucht etwas?',
    Icons.volunteer_activism_outlined,
    14,
    answer: 'Gern, danke',
  ),
  borrow(
    'Ausleihen',
    'Hat jemand eine Bohrmaschine?',
    Icons.handyman_outlined,
    7,
    answer: 'Habe ich',
  ),
  parcel(
    'Paket angenommen',
    'Ich habe ein Paket für Familie Kaya',
    Icons.inventory_2_outlined,
    14,
    answer: 'Das ist meins',
  ),
  notice(
    'Hinweis',
    'Morgen von 9 bis 12 Uhr kein Wasser',
    Icons.campaign_outlined,
    3,
    echo: 'Bei mir auch',
    answer: 'Nachfragen',
  ),
  lost(
    'Verloren',
    'Graue Katze entlaufen, hört auf Mimi',
    Icons.search,
    30,
    answer: 'Ich weiß etwas',
  ),
  found(
    'Gefunden',
    'Schlüsselbund lag im Hof',
    Icons.key_outlined,
    30,
    answer: 'Das ist meins',
  ),
  idea(
    'Vorschlag',
    'Hoffest im Juni?',
    Icons.celebration_outlined,
    21,
    echo: 'Bin dabei',
    answer: 'Schreiben',
  );

  const NoteType(
    this.label,
    this.example,
    this.icon,
    this.days, {
    required this.answer,
    this.echo,
  });

  final String label;
  final String example;
  final IconData icon;

  /// So lange hängt der Zettel, wenn niemand etwas anderes wählt.
  final int days;

  /// Der Knopf, der ein Gespräch beginnt.
  final String answer;

  /// Womit man sich ohne Gespräch anschließt.
  final String? echo;
}

class Note {
  const Note({
    required this.type,
    required this.title,
    this.text = '',
    required this.until,
    this.done = false,
  });

  static const maxTitle = 120;
  static const maxText = 1500;
  static const maxDays = 60;

  static Note? of(PluginCard card) {
    final data = card.data;
    final type = data.pick('type', NoteType.values);
    final title = data.text('title', maxTitle);
    final until = data.time('until');
    if (type == null || title.isEmpty || until == null) return null;
    final latest = card.at.add(const Duration(days: maxDays));
    return Note(
      type: type,
      title: title,
      text: data.text('text', maxText),
      until: until.isAfter(latest) ? latest : until,
      done: data.flag('done'),
    );
  }

  final NoteType type;
  final String title;
  final String text;
  final DateTime until;
  final bool done;

  bool isOpen(DateTime now) => !done && now.isBefore(until);

  Map<String, dynamic> toData() => {
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'until': until.millisecondsSinceEpoch,
    if (done) 'done': true,
  };

  String get asText => '${type.label}: $title';

  Note finished() =>
      Note(type: type, title: title, text: text, until: until, done: true);
}

enum FactType {
  contact('Ansprechpartner', Icons.contact_phone_outlined),
  bins('Müll und Termine', Icons.delete_outline),
  rule('Regeln', Icons.gavel_outlined),
  place('Wo ist was', Icons.meeting_room_outlined),
  other('Sonstiges', Icons.info_outline);

  const FactType(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Etwas Bleibendes unter „Gut zu wissen“, auf Wunsch mit einem Termin, der sich
/// wiederholt.
class Fact {
  const Fact({
    required this.type,
    required this.title,
    this.text = '',
    this.first,
    this.weeks = 0,
  });

  static Fact? of(PluginCard card) {
    final data = card.data;
    final title = data.text('title', Note.maxTitle);
    if (title.isEmpty) return null;
    return Fact(
      type: data.pick('type', FactType.values) ?? FactType.other,
      title: title,
      text: data.text('text', Note.maxText),
      first: data.time('first'),
      weeks: data.whole('weeks', max: 52) ?? 0,
    );
  }

  final FactType type;
  final String title;
  final String text;

  /// Der erste Termin. Mit [weeks] wiederholt er sich.
  final DateTime? first;
  final int weeks;

  /// Der nächste Termin ab dem Tag von [now].
  DateTime? next(DateTime now) {
    final first = this.first;
    if (first == null) return null;
    final (from, today) = (
      DateTime.utc(first.year, first.month, first.day),
      DateTime.utc(now.year, now.month, now.day),
    );
    final passed = today.difference(from).inDays;
    if (passed <= 0) return DateTime(first.year, first.month, first.day);
    if (weeks == 0) return null;
    final rounds = (passed / (weeks * 7)).ceil();
    // Über den Kalender gerechnet, damit die Zeitumstellung nichts verschiebt.
    return DateTime(first.year, first.month, first.day + rounds * weeks * 7);
  }

  Map<String, dynamic> toData() => {
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    if (first != null) 'first': first!.millisecondsSinceEpoch,
    if (weeks > 0) 'weeks': weeks,
  };

  static String rhythm(int weeks) => switch (weeks) {
    0 => 'Einmal',
    1 => 'Jede Woche',
    _ => 'Alle $weeks Wochen',
  };
}

/// Was jemand verleiht, nur als Stichworte. Mit Preis oder Kalender gehört es
/// auf den Marktplatz.
List<String>? shelfOf(PluginCard card) {
  final things = card.data.texts('things', max: 60, length: 60);
  return things.isEmpty ? null : things;
}

/// Ob [day] von [now] aus morgen ist.
bool isTomorrow(DateTime day, DateTime now) =>
    dayOf(day) == DateTime(now.year, now.month, now.day + 1);
