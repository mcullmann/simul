import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';

const newsKind = 'news';
const teamKind = 'team';
const roleKind = 'role';

/// Eigene Karten der Mitglieder: gelesen und in welchen Gruppen jemand ist.
const ackKind = 'ack';
const selfKind = 'self';

/// Eine Mitteilung der Aufsicht.
class News {
  const News(this.title, this.text, {this.asks = false, required this.since});

  static const maxTitle = 100;
  static const maxText = 4000;

  final String title;
  final String text;

  /// Ob alle bestätigen sollen, dass sie es gelesen haben.
  final bool asks;
  final DateTime since;

  static News? of(PluginCard card) {
    final title = card.data.text('title', maxTitle);
    if (title.isEmpty) return null;
    final since = card.data.time('since');
    return News(
      title,
      card.data.text('text', maxText),
      asks: card.data.flag('asks'),
      since: since == null || since.isAfter(card.at) ? card.at : since,
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    'text': text,
    if (asks) 'asks': true,
    'since': since.millisecondsSinceEpoch,
  };
}

/// Ein Amt, etwa Kassenwart.
class ClubRole {
  const ClubRole(this.userId, this.title);

  final String userId;
  final String title;

  static ClubRole? of(PluginCard card) {
    final (user, title) = (
      card.data.text('user', 255),
      card.data.text('title', 60),
    );
    return user.isEmpty || title.isEmpty ? null : ClubRole(user, title);
  }
}

class ClubStore extends CircleStore {
  ClubStore(super.host);

  static final slot = StoreSlot(ClubStore.new);
  static ClubStore of(PluginHost host) => slot.of(host);

  @override
  Set<String> get sharedKinds => const {
    occasionKind,
    newsKind,
    teamKind,
    roleKind,
  };

  /// Termine, Mitteilungen, Gruppen und Ämter zählen nur von der Aufsicht.
  @override
  bool trusts(String boardId, String userId, String kind) =>
      !sharedKinds.contains(kind) ||
      membersOf(boardId).any((m) => m.user.id == userId && m.moderates);

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    selfKind => true,
    ackKind => news.any((n) => n.key == card.data.text('to', 40)),
    _ => super.keepsAlive(card),
  };

  @override
  String? announce(PluginCard card) => switch (card.kind) {
    newsKind => switch (News.of(card)) {
      final news? => '${board(card.roomId)?.name}: ${news.title}',
      null => null,
    },
    occasionKind => switch (Occasion.of(card.data)) {
      final o? when concerns(o) =>
        '${board(card.roomId)?.name}: ${o.title}, ${showDay(o.day)}',
      _ => null,
    },
    _ => null,
  };

  // Gruppen.

  static String? _name(PluginCard card) {
    final name = card.data.text('name', 40);
    return name.isEmpty ? null : name;
  }

  List<Shared<String>> get _teams => shared(teamKind, _name);

  /// Kennung und Name, nach dem Alphabet.
  Map<String, String> get teams => {
    for (final team
        in _teams.toList()..sort((a, b) => a.value.compareTo(b.value)))
      team.key: team.value,
  };

  static List<String>? _joined(PluginCard card) =>
      card.data.texts('teams', max: 50);

  Iterable<Entry<List<String>>> get _selves =>
      entries(selfKind, _joined).where((e) => e.boardId == circle?.id);

  List<String> teamsOf(String userId) =>
      _selves.where((e) => e.sender.id == userId).firstOrNull?.value ??
      const [];

  Future<void> setTeams(List<String> teams) async {
    final old = _selves.where((e) => e.isOwn).firstOrNull;
    final text =
        'Gruppen: ${teams.map((t) => this.teams[t]).nonNulls.join(', ')}';
    if (old == null) {
      await publish(
        circle!.id,
        selfKind,
        {'teams': teams},
        text: text,
        key: 'self',
      );
    } else {
      await revise(old, {'teams': teams}, text: text);
    }
  }

  Future<void> addTeam(String name) =>
      put(teamKind, {'name': name}, text: 'Gruppe: $name');

  Future<void> dropTeam(String id) =>
      drop(_teams.firstWhere((t) => t.key == id));

  /// Nur, wer in einer der Gruppen ist oder keine gewählt hat.
  @override
  List<Askee> expected(Occasion occasion) {
    final wanted = occasion.groups.where(teams.containsKey).toSet();
    return [
      for (final askee in super.expected(occasion))
        if (teamsOf(askee.userId) case final own
            when wanted.isEmpty || own.isEmpty || own.any(wanted.contains))
          askee,
    ];
  }

  @override
  bool concerns(Occasion occasion) {
    // Eine entfernte Gruppe schränkt nichts mehr ein.
    final wanted = occasion.groups.where(teams.containsKey);
    final mine = teamsOf(host.me.id);
    return wanted.isEmpty || mine.isEmpty || wanted.any(mine.contains);
  }

  // Ämter.

  List<String> rolesOf(String userId) => [
    for (final role in shared(roleKind, ClubRole.of))
      if (role.value.userId == userId) role.value.title,
  ];

  /// Ersetzt die Ämter einer Person. Leer: keins.
  Future<void> setRole(String userId, String title) async {
    final old = shared(
      roleKind,
      ClubRole.of,
    ).where((r) => r.value.userId == userId).firstOrNull;
    if (title.isEmpty) {
      if (old != null) await drop(old);
      return;
    }
    await put(
      roleKind,
      {'user': userId, 'title': title},
      text: 'Amt: $title',
      key: old?.key,
    );
  }

  // Aushang.

  List<Shared<News>> get news =>
      shared(newsKind, News.of)
        ..sort((a, b) => b.value.since.compareTo(a.value.since));

  Shared<News>? newsItem(String key) =>
      news.where((n) => n.key == key).firstOrNull;

  Future<void> saveNews(News news, {String? key}) => put(
    newsKind,
    news.toData(),
    text: '${news.title}\n${news.text}',
    key: key,
  );

  static String? _acked(PluginCard card) {
    final to = card.data.text('to', 40);
    return to.isEmpty ? null : to;
  }

  /// Wer eine Mitteilung bestätigt hat.
  Set<String> readers(String key) => {
    for (final ack in entries(ackKind, _acked))
      if (ack.value == key && ack.boardId == circle?.id) ack.sender.id,
  };

  Future<void> acknowledge(Shared<News> news) async {
    if (readers(news.key).contains(host.me.id)) return;
    await publish(
      circle!.id,
      ackKind,
      {'to': news.key},
      text: 'Gelesen: ${news.value.title}',
      key: 'ack-${news.key}',
    );
  }

  /// Was in den nächsten zwei Wochen auf eine Antwort des eigenen Kontos wartet,
  /// das Nächste zuerst. Von einer Reihe nur der nächste Tag.
  List<Happening> get waiting {
    final seen = <String>{};
    return [
      for (final next in between(dayOf(now), addDays(dayOf(now), 14)))
        if (next.occasion.asks &&
            next.end.isAfter(now) &&
            concerns(next.occasion) &&
            seen.add(next.key) &&
            myAnswer(next.key, next.day) == null)
          next,
    ];
  }
}
