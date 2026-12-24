import 'dart:math' as math;

import '../chat/rich_text.dart';
import '../core/messenger_core.dart';

/// Die Zeichen, mit denen der Kern abstimmt. Andere Clients lassen den Zusatz
/// FE0F manchmal weg, deshalb zählt er beim Vergleich nicht.
const _up = '⬆';
const _down = '⬇';

/// Der Stand der Abstimmung über einen Beitrag oder Kommentar.
class Votes {
  const Votes(this.up, this.down, [this.mine = VoteKind.none]);

  /// Zählt die Stimme von [without] nicht mit.
  factory Votes.of(MessageInfo message, {String? without}) {
    final up = <String>{};
    final down = <String>{};
    var mine = VoteKind.none;
    for (final reaction in message.reactions) {
      switch (reaction.key.replaceAll('\uFE0F', '')) {
        case _up:
          up.addAll(reaction.senders);
          if (reaction.mine) mine = VoteKind.up;
        case _down:
          down.addAll(reaction.senders);
          if (reaction.mine) mine = VoteKind.down;
      }
    }
    up.remove(without);
    down.remove(without);
    // Wer über einen anderen Client beides vergibt, hat sich enthalten.
    final both = up.intersection(down);
    return Votes(up.length - both.length, down.length - both.length, mine);
  }

  final int up;
  final int down;
  final VoteKind mine;

  int get score => up - down;
}

enum PostSort {
  hot('Angesagt'),
  newest('Neu'),
  top('Beste'),
  controversial('Umstritten');

  const PostSort(this.label);

  final String label;

  /// Bei diesen lohnt es sich, nur einen Zeitraum anzusehen.
  bool get hasPeriod => this == top || this == controversial;
}

enum Period {
  day('Heute', 1),
  week('Diese Woche', 7),
  month('Dieser Monat', 31),
  year('Dieses Jahr', 366),
  all('Immer', null);

  const Period(this.label, this.days);

  final String label;
  final int? days;
}

/// Je größer, desto weiter oben.
double rankOf(MessageInfo message, PostSort sort) {
  final votes = Votes.of(message);
  final time = message.timestampMs.toDouble();
  return switch (sort) {
    PostSort.newest => time,
    PostSort.top => _confidence(votes),
    PostSort.controversial => _controversy(votes),
    // Zehnmal so viele Stimmen wiegen so viel wie 12,5 Stunden Vorsprung.
    PostSort.hot =>
      votes.score.sign * math.log(math.max(votes.score.abs(), 1)) / math.ln10 +
          time / 45000000,
  };
}

/// Untere Grenze des wahrscheinlichen Anteils an Zustimmung (Wilson, 80 %).
/// So steht 9 zu 1 vor 1 zu 0, denn eine Stimme allein sagt wenig.
double _confidence(Votes votes) {
  final n = votes.up + votes.down;
  if (n == 0) return 0;
  const z = 1.281551565545;
  final p = votes.up / n;
  final left = p + z * z / (2 * n);
  final right = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n));
  return (left - right) / (1 + z * z / n);
}

/// Viele Stimmen, die sich die Waage halten.
double _controversy(Votes votes) {
  if (votes.up == 0 || votes.down == 0) return 0;
  final balance =
      math.min(votes.up, votes.down) / math.max(votes.up, votes.down);
  return math.pow(votes.up + votes.down, balance).toDouble();
}

/// Eine Reihenfolge, die hält: Stimmen ordnen die Liste erst um, wenn etwas
/// dazukommt oder wegfällt oder jemand anders sortiert. Sonst rutschte einem
/// beim Abstimmen der Beitrag unter dem Finger weg.
class StableOrder {
  Object? _for;
  Map<String, double> _ranks = const {};

  List<MessageInfo> sorted(
    List<MessageInfo> messages,
    PostSort sort, [
    Period? period,
  ]) {
    // Die lokale Kennung gilt nur innerhalb eines Raumes.
    String key(MessageInfo m) => m.eventId ?? m.id;
    final ids = messages.map(key).toList()..sort();
    final now = (sort, period, ids.join(' '));
    if (now != _for) {
      _for = now;
      _ranks = {for (final m in messages) key(m): rankOf(m, sort)};
    }
    return [...messages]..sort((a, b) {
      final byRank = _ranks[key(b)]!.compareTo(_ranks[key(a)]!);
      return byRank != 0 ? byRank : b.timestampMs.compareTo(a.timestampMs);
    });
  }
}

/// Die Beiträge aus dem Verlauf eines Forums. Was jemand mit einem anderen
/// Client einfach hineinschreibt, ist auch einer.
List<MessageInfo> postsIn(List<MessageInfo> messages) => [
  for (final m in messages)
    if (m.threadRoot == null)
      if (switch (m.kind) {
        MessageKind.post ||
        MessageKind.text ||
        MessageKind.image ||
        MessageKind.video ||
        MessageKind.sticker ||
        MessageKind.file ||
        MessageKind.voice ||
        MessageKind.poll ||
        MessageKind.meeting ||
        MessageKind.helpers ||
        MessageKind.location ||
        MessageKind.payment => true,
        _ => false,
      })
        m,
];

/// Wie viele Kommentare jeder Beitrag hat. Der Server kennt auch die, die hier
/// noch nicht geladen sind.
Map<String, int> commentsPerPost(List<MessageInfo> messages) {
  final loaded = <String, int>{};
  for (final m in messages) {
    if (m.threadRoot case final root? when m.kind != MessageKind.redacted) {
      loaded[root] = (loaded[root] ?? 0) + 1;
    }
  }
  return {
    for (final m in messages)
      if (m.threadRoot == null)
        ?m.eventId: math.max(loaded[m.eventId] ?? 0, m.threadReplies),
  };
}

/// Wer mit Beiträgen und Kommentaren wie viele Punkte gesammelt hat, die
/// meisten zuerst. Die eigene Stimme für sich selbst zählt nicht.
List<({String userId, String name, int points})> pointsIn(
  List<MessageInfo> messages,
) {
  final names = <String, String>{};
  final points = <String, int>{};
  for (final m in messages) {
    if (m.kind == MessageKind.redacted ||
        m.kind == MessageKind.notice ||
        m.kind == MessageKind.dayDivider) {
      continue;
    }
    names[m.sender] = m.senderName ?? m.sender;
    points[m.sender] =
        (points[m.sender] ?? 0) + Votes.of(m, without: m.sender).score;
  }
  return [
    for (final MapEntry(:key, :value) in points.entries)
      if (value != 0) (userId: key, name: names[key]!, points: value),
  ]..sort((a, b) {
    final byPoints = b.points.compareTo(a.points);
    return byPoints != 0 ? byPoints : a.name.compareTo(b.name);
  });
}

/// Nur was in den Zeitraum fällt.
List<MessageInfo> within(
  List<MessageInfo> posts,
  Period period, {
  required DateTime now,
}) {
  final days = period.days;
  if (days == null) return posts;
  final since = BigInt.from(
    now.subtract(Duration(days: days)).millisecondsSinceEpoch,
  );
  return [
    for (final m in posts)
      if (m.timestampMs >= since) m,
  ];
}

/// Die Überschrift eines Beitrags. Nachrichten aus anderen Clients haben
/// keine, dort steht der Anfang des Textes.
String postTitle(MessageInfo message) {
  final line = oneLine(message);
  if (line.isEmpty) return 'Beitrag';
  return line.length <= 200 ? line : '${line.substring(0, 200).trimRight()}…';
}

/// Ein Kommentar mit allem, was darauf geantwortet wurde.
class Comment {
  Comment(this.message, this.replies);

  final MessageInfo message;
  final List<Comment> replies;

  /// Er selbst und alles darunter. Gelöschtes zählt nicht.
  int get size =>
      (message.kind == MessageKind.redacted ? 0 : 1) +
      replies.fold(0, (sum, reply) => sum + reply.size);
}

/// Baut aus der Unterhaltung zum Beitrag [rootId] den Baum der Kommentare.
/// [sorted] kommt schon in der Reihenfolge, in der Geschwister stehen sollen.
List<Comment> commentTree(List<MessageInfo> sorted, String rootId) {
  final comments = [
    for (final m in sorted)
      if (m.eventId != rootId &&
          m.kind != MessageKind.dayDivider &&
          m.kind != MessageKind.notice)
        m,
  ];
  final known = {for (final m in comments) ?m.eventId: m};
  final replies = <String, List<MessageInfo>>{};
  final top = <MessageInfo>[];
  for (final m in comments) {
    final parent = known[m.replyTo?.eventId];
    // Eine Antwort ist immer jünger. Wer etwas anderes behauptet, baut sonst
    // einen Kreis, in dem niemand oben steht.
    if (parent == null || parent.timestampMs > m.timestampMs || parent == m) {
      top.add(m);
    } else {
      replies.putIfAbsent(parent.eventId!, () => []).add(m);
    }
  }
  final placed = <String>{};
  Comment? build(MessageInfo message) {
    if (!placed.add(message.id)) return null;
    final below = [
      for (final reply in replies[message.eventId] ?? const <MessageInfo>[])
        ?build(reply),
    ];
    // Gelöschtes bleibt nur stehen, solange Antworten daran hängen.
    if (message.kind == MessageKind.redacted && below.isEmpty) return null;
    return Comment(message, below);
  }

  return [
    for (final m in top) ?build(m),
    // Zwei Kommentare mit derselben Zeit, die aufeinander zeigen.
    for (final m in comments)
      if (!placed.contains(m.id)) ?build(m),
  ];
}

/// Wie lange etwas her ist, kurz.
String ago(BigInt ms, {DateTime? now}) {
  final then = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  final past = (now ?? DateTime.now()).difference(then);
  return switch (past) {
    _ when past.inMinutes < 1 => 'gerade eben',
    _ when past.inHours < 1 => 'vor ${past.inMinutes} Min.',
    _ when past.inDays < 1 => 'vor ${past.inHours} Std.',
    _ when past.inDays == 1 => 'vor 1 Tag',
    _ when past.inDays < 31 => 'vor ${past.inDays} Tagen',
    _ when past.inDays < 62 => 'vor 1 Monat',
    _ when past.inDays < 366 => 'vor ${past.inDays ~/ 31} Monaten',
    _ when past.inDays < 731 => 'vor 1 Jahr',
    _ => 'vor ${past.inDays ~/ 366} Jahren',
  };
}

/// Große Zahlen kurz, zum Beispiel „1,2 Tsd.“.
String shortCount(int count) {
  if (count.abs() < 1000) return '$count';
  final thousands = count / 1000;
  final digits = count.abs() < 10000 ? 1 : 0;
  return '${thousands.toStringAsFixed(digits).replaceAll('.', ',')} Tsd.';
}

String commentCount(int count) => switch (count) {
  0 => 'Kommentieren',
  1 => '1 Kommentar',
  _ => '${shortCount(count)} Kommentare',
};
