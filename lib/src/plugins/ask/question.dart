import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'answer.dart';

/// Arten der Karten. Sie stehen auf dem Server und ändern sich nie.
const questionKind = 'question';
const handKind = 'hand';
const introKind = 'intro';
const solvedKind = 'solved';

enum Topic {
  tech('Computer und Handy', Icons.devices_outlined),
  papers('Ämter und Formulare', Icons.description_outlined),
  home('Haushalt und Reparatur', Icons.handyman_outlined),
  garden('Garten und Pflanzen', Icons.yard_outlined),
  wheels('Auto und Fahrrad', Icons.pedal_bike_outlined),
  learning('Schule und Lernen', Icons.school_outlined),
  language('Übersetzen', Icons.translate),
  money('Geld und Verträge', Icons.receipt_long_outlined),
  cooking('Kochen und Backen', Icons.soup_kitchen_outlined),
  craft('Nähen und Basteln', Icons.content_cut),
  hobby('Hobby und Spiele', Icons.extension_outlined),
  advice('Alltag und Rat', Icons.forum_outlined);

  const Topic(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Wie eilig es ist. Danach schließt die Frage von selbst.
enum Urgency {
  now('Jetzt gerade', 'Offen für 3 Stunden', Duration(hours: 3)),
  today('Heute', 'Offen für 24 Stunden', Duration(hours: 24)),
  week('Hat Zeit', 'Offen für 7 Tage', Duration(days: 7));

  const Urgency(this.label, this.hint, this.span);

  final String label;
  final String hint;
  final Duration span;
}

enum Way {
  chat('Schreiben', Icons.chat_bubble_outline),
  call('Anrufen', Icons.call_outlined),
  screen('Bildschirm zeigen', Icons.screen_share_outlined),
  meet('Vorbeikommen', Icons.directions_walk);

  const Way(this.label, this.icon);

  final String label;
  final IconData icon;
}

class Question {
  const Question({
    required this.title,
    this.text = '',
    required this.topic,
    this.urgency = Urgency.today,
    this.ways = const {Way.chat},
    this.place,
    required this.until,
    this.solved = false,
    this.solution = '',
    this.helped,
    this.changed = false,
  });

  static Question? of(PluginCard card) {
    final data = card.data;
    final title = data.text('title', maxTitle);
    final until = data.time('until');
    if (title.isEmpty || until == null) return null;
    final ways = data.picks('ways', Way.values);
    final urgency = data.pick('urgency', Urgency.values) ?? Urgency.week;
    return Question(
      title: title,
      text: data.text('text', maxText),
      topic: data.pick('topic', Topic.values) ?? Topic.advice,
      urgency: urgency,
      ways: ways.isEmpty ? const {Way.chat} : ways,
      place: placeFrom(data['place']),
      // Niemand kann eine Frage länger offen oder eilig halten als vorgesehen.
      until: until.isAfter(card.at.add(urgency.span))
          ? card.at.add(urgency.span)
          : until,
      solved: data.flag('solved'),
      solution: data.text('solution', maxText),
      helped: Mark.of(data.child('helped')),
      changed: data.flag('changed'),
    );
  }

  static const maxTitle = 120;
  static const maxText = 2000;
  static const maxImages = 4;

  final String title;
  final String text;
  final Topic topic;
  final Urgency urgency;
  final Set<Way> ways;

  /// Nur nötig, wenn jemand vorbeikommen soll.
  final PluginPlace? place;
  final DateTime until;
  final bool solved;

  /// Was am Ende geholfen hat. So findet der Nächste die Antwort gleich.
  final String solution;

  /// Die Antwort, die geholfen hat. Nur ein Verweis: Entfernt sie jemand, ist sie
  /// weg.
  final Mark? helped;

  /// Der Fragende hat sie nach dem Stellen geändert.
  final bool changed;

  /// Was daran zu beantworten ist. Antworten merken sich diesen Stand.
  String fingerprint(List<PluginImage> images) =>
      fingerprintOf([title, text, for (final image in images) image.source]);

  bool isOpen(DateTime now) => !solved && now.isBefore(until);

  Map<String, dynamic> toData() => {
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'topic': topic.name,
    'urgency': urgency.name,
    'ways': [for (final way in ways) way.name],
    if (place != null) 'place': placeToData(place!),
    'until': until.millisecondsSinceEpoch,
    if (solved) 'solved': true,
    if (solution.isNotEmpty) 'solution': solution,
    'helped': ?helped?.toData(),
    if (changed) 'changed': true,
  };

  String get asText => [
    solved ? '$title (gelöst)' : title,
    if (text.isNotEmpty) text,
    if (solution.isNotEmpty) 'Geholfen hat: $solution',
  ].join('\n');

  /// Dieselbe Frage, wieder offen bis [until].
  Question openUntil(DateTime until) => Question(
    title: title,
    text: text,
    topic: topic,
    urgency: urgency,
    ways: ways,
    place: place,
    until: until,
    changed: changed,
  );

  Question copyWith({
    bool? solved,
    String? solution,
    Mark? helped,
    bool? changed,
  }) => Question(
    title: title,
    text: text,
    topic: topic,
    urgency: urgency,
    ways: ways,
    place: place,
    until: until,
    solved: solved ?? this.solved,
    solution: solution ?? this.solution,
    helped: helped ?? this.helped,
    changed: changed ?? this.changed,
  );
}

/// Wobei und wann jemand helfen mag. Bleibt auf dem Gerät: Andere sehen nicht,
/// wer sich wofür gemeldet hat.
class Helper {
  const Helper({
    this.topics = const {},
    this.ways = const {Way.chat, Way.call, Way.screen},
    this.from = 9,
    this.to = 21,
    this.active = true,
    this.home,
    this.km = 10,
  });

  factory Helper.fromJson(Object? json) {
    if (json is! Map) return const Helper();
    return Helper(
      topics: json.picks('topics', Topic.values),
      ways: json.picks('ways', Way.values),
      from: json.whole('from', max: 23) ?? 9,
      to: json.whole('to', min: 1, max: 24) ?? 21,
      active: json['active'] != false,
      home: placeFrom(json['home']),
      km: json.whole('km', min: 1, max: 100) ?? 10,
    );
  }

  final Set<Topic> topics;
  final Set<Way> ways;

  /// Meldungen gibt es nur zwischen diesen Stunden.
  final int from;
  final int to;
  final bool active;

  /// Für Fragen, bei denen jemand vorbeikommen soll.
  final PluginPlace? home;
  final int km;

  Map<String, dynamic> toJson() => {
    'topics': [for (final topic in topics) topic.name],
    'ways': [for (final way in ways) way.name],
    'from': from,
    'to': to,
    'active': active,
    if (home != null) 'home': placeToData(home!),
    'km': km,
  };

  Helper copyWith({
    Set<Topic>? topics,
    Set<Way>? ways,
    int? from,
    int? to,
    bool? active,
    PluginPlace? Function()? home,
    int? km,
  }) => Helper(
    topics: topics ?? this.topics,
    ways: ways ?? this.ways,
    from: from ?? this.from,
    to: to ?? this.to,
    active: active ?? this.active,
    home: home == null ? this.home : home(),
    km: km ?? this.km,
  );

  /// Ob die Frage zu dem passt, was man kann. Vorbeikommen zählt nur in der Nähe.
  bool fits(Question question) {
    if (!topics.contains(question.topic)) return false;
    return question.ways.any((way) {
      if (!ways.contains(way)) return false;
      if (way != Way.meet) return true;
      final (from, to) = (home, question.place);
      return from != null && to != null && from.distanceTo(to) <= km;
    });
  }

  /// Ob [now] in den gewählten Stunden liegt, auch über Mitternacht hinweg.
  bool isAwake(DateTime now) => from == to
      ? true
      : from < to
      ? now.hour >= from && now.hour < to
      : now.hour >= from || now.hour < to;
}
