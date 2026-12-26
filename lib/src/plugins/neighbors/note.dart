import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const noteKind = 'note';
const echoKind = 'echo';
const shelfKind = 'shelf';
const factKind = 'fact';
const introKind = 'intro';
const replyKind = 'reply';
const residentKind = 'resident';
const acceptKind = 'accept';

enum NoteType {
  need(
    'Hilfe gesucht',
    'Kann jemand am Samstag beim Schrank anfassen?',
    Icons.front_hand_outlined,
    7,
    echo: 'Ich helfe',
    answer: 'Schreiben',
    hasTime: true,
  ),
  offer(
    'Hilfe angeboten',
    'Ich fahre Donnerstag einkaufen, wer braucht etwas?',
    Icons.volunteer_activism_outlined,
    14,
    answer: 'Gern, danke',
    hasTime: true,
  ),
  borrow(
    'Ausleihen',
    'Hat jemand eine Bohrmaschine?',
    Icons.handyman_outlined,
    7,
    answer: 'Habe ich',
  ),
  ask(
    'Frage',
    'Wer kennt einen guten Klempner?',
    Icons.help_outline,
    14,
    answer: 'Privat schreiben',
  ),
  parcel(
    'Paket angenommen',
    'Ich habe ein Paket angenommen',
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
    hasTime: true,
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
    hasTime: true,
  );

  const NoteType(
    this.label,
    this.example,
    this.icon,
    this.days, {
    required this.answer,
    this.echo,
    this.hasTime = false,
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

  /// Ob ein Zeitpunkt dazu passt.
  final bool hasTime;

  bool get canBeUrgent => this == notice || this == lost;
}

class Note {
  const Note({
    required this.type,
    required this.title,
    this.text = '',
    required this.until,
    this.at,
    this.urgent = false,
    this.done = false,
  });

  static const maxTitle = 120;
  static const maxText = 1500;
  static const maxDays = 60;

  /// So lange gilt ein eiliger Zettel als eilig.
  static const urgentFor = Duration(hours: 24);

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
      at: data.time('at'),
      urgent: type.canBeUrgent && data.flag('urgent'),
      done: data.flag('done'),
    );
  }

  final NoteType type;
  final String title;
  final String text;
  final DateTime until;

  /// Wann es stattfindet, etwa das Hoffest oder die Hilfe beim Tragen.
  final DateTime? at;
  final bool urgent;

  final bool done;

  bool isOpen(DateTime now) => !done && now.isBefore(until);

  Map<String, dynamic> toData() => {
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'until': until.millisecondsSinceEpoch,
    if (at != null) 'at': at!.millisecondsSinceEpoch,
    if (urgent) 'urgent': true,
    if (done) 'done': true,
  };

  /// Wozu jemand ja sagt. Verlängern ändert das nicht.
  String get mark => markOf([type.name, title, text, at]);

  String get asText => '${urgent ? 'Eilig' : type.label}: $title';

  /// Abgenommen um [now]. Kurz danach entfernt ihn das eigene Gerät ganz.
  Note finished(DateTime now) =>
      _with(until: now.isBefore(until) ? now : until, done: true);

  Note hangingUntil(DateTime until) => _with(until: until, done: false);

  Note _with({DateTime? until, bool? done}) => Note(
    type: type,
    title: title,
    text: text,
    until: until ?? this.until,
    at: at,
    urgent: urgent,
    done: done ?? this.done,
  );
}

enum FactType {
  contact('Ansprechpartner', Icons.contact_phone_outlined),
  bins('Müll und Termine', Icons.delete_outline),
  rule('Regeln', Icons.gavel_outlined),
  place('Wo ist was', Icons.meeting_room_outlined),
  tip('Empfehlungen', Icons.recommend_outlined),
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
    this.days = const [],
  });

  static const maxDays = 120;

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
      days: switch (data['days']) {
        final List<dynamic> all => [
          for (final day in all.take(maxDays))
            if ({'day': day}.time('day') case final time?) dayOf(time),
        ]..sort(),
        _ => const [],
      },
    );
  }

  final FactType type;
  final String title;
  final String text;

  /// Der erste Termin. Mit [weeks] wiederholt er sich.
  final DateTime? first;
  final int weeks;

  /// Einzelne Tage aus einem Kalender. Sie gelten statt [first] und [weeks].
  final List<DateTime> days;

  bool get hasDates => first != null || days.isNotEmpty;

  /// Der nächste Termin ab dem Tag von [now].
  DateTime? next(DateTime now) {
    if (days.isNotEmpty) {
      return days.where((day) => !day.isBefore(dayOf(now))).firstOrNull;
    }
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

  String get mark => markOf([type.name, title, text]);

  Map<String, dynamic> toData() => {
    'type': type.name,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    if (first != null) 'first': first!.millisecondsSinceEpoch,
    if (weeks > 0) 'weeks': weeks,
    if (days.isNotEmpty)
      // Mittags, damit der Tag auch in anderen Zeitzonen stimmt.
      'days': [
        for (final day in days)
          DateTime(day.year, day.month, day.day, 12).millisecondsSinceEpoch,
      ],
  };

  static String rhythm(int weeks) => switch (weeks) {
    0 => 'Einmal',
    1 => 'Jede Woche',
    _ => 'Alle $weeks Wochen',
  };
}

/// Eine Antwort unter einem Zettel. Alle in der Nachbarschaft lesen sie.
class Reply {
  const Reply({required this.to, required this.text});

  static const maxText = 600;

  static Reply? of(PluginCard card) {
    final (to, text) = (targetOf(card), card.data.text('text', maxText));
    return to == null || text.isEmpty ? null : Reply(to: to, text: text);
  }

  /// Der Eintrag, zu dem sie gehört.
  final String to;
  final String text;
}

/// Ein Prüfwert über einen Inhalt. Eine Zustimmung nennt ihn und gilt dadurch
/// nicht für das, was jemand später daraus macht.
String markOf(List<Object?> parts) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          for (final part in parts)
            part is DateTime ? part.millisecondsSinceEpoch : part,
        ]),
      ),
    )
    .toString()
    .substring(0, 32);

/// Jemand schließt sich einem Eintrag an.
class Echo {
  const Echo(this.to, this.mark);

  static Echo? of(PluginCard card) => switch (targetOf(card)) {
    final to? => Echo(to, card.data.text('of', 32)),
    null => null,
  };

  final String to;
  final String mark;
}

/// Die Zusage an jemanden, der helfen will. Sie gilt nur von der Person, der der
/// Zettel gehört, und nur so, wie sie zuerst gesendet wurde.
class Accepted {
  const Accepted(this.to, this.helper);

  static Accepted? of(PluginCard card) {
    final (to, helper) = (targetOf(card), card.data.text('helper', 255));
    if (card.edited || to == null || helper.isEmpty) return null;
    return card.data.text('owner', 255) == card.sender.id
        ? Accepted(to, helper)
        : null;
  }

  final String to;

  /// Matrix-ID.
  final String helper;
}

/// Der Eintrag, auf den sich eine Karte bezieht.
String? targetOf(PluginCard card) {
  final key = card.data.text('note', 40);
  final owner = card.data.text('owner', 255);
  return key.isEmpty || owner.isEmpty ? null : entryId(owner, key);
}

/// Was jemand verleiht, nur als Stichworte. Mit Preis oder Kalender gehört es
/// auf den Marktplatz.
class Shelf {
  const Shelf(this.things, [this.out = const {}]);

  static Shelf? of(PluginCard card) {
    final things = card.data.texts('things', max: 60, length: 60);
    if (things.isEmpty) return null;
    return Shelf(things, {
      for (final thing in card.data.texts('out', max: 60, length: 60))
        if (things.contains(thing)) thing,
    });
  }

  final List<String> things;

  /// Was davon gerade verliehen ist. An wen, steht nirgends.
  final Set<String> out;

  Map<String, dynamic> toData() => {
    'things': things,
    if (out.isNotEmpty) 'out': out.toList(),
  };
}

/// Was jemand in einer geschlossenen Nachbarschaft freiwillig über sich sagt.
class Resident {
  const Resident({this.where = '', this.helps = ''});

  static Resident? of(PluginCard card) {
    final (where, helps) = (
      card.data.text('where', maxWhere),
      card.data.text('helps', maxHelps),
    );
    return where.isEmpty && helps.isEmpty
        ? null
        : Resident(where: where, helps: helps);
  }

  static const maxWhere = 40;
  static const maxHelps = 120;

  bool get isEmpty => where.isEmpty && helps.isEmpty;

  /// Etwa „2. Stock links“.
  final String where;

  /// Womit man helfen kann.
  final String helps;

  Map<String, dynamic> toData() => {
    if (where.isNotEmpty) 'where': where,
    if (helps.isNotEmpty) 'helps': helps,
  };
}
