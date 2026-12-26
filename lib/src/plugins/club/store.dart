import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'desk.dart';

const newsKind = 'news';
const teamKind = 'team';
const roleKind = 'role';

/// In welche Gruppen die Aufsicht jemanden eingeteilt hat.
const rosterKind = 'roster';

/// Welche Tafel zur Aufsicht dieses Vereins gehört, siehe [DeskStore].
const deskKind = 'desk';

/// Eigene Karten der Mitglieder: gelesen und in welchen Gruppen jemand ist.
const ackKind = 'ack';
const selfKind = 'self';

/// Eine Mitteilung der Aufsicht oder einer Gruppenleitung.
class News {
  const News(
    this.title,
    this.text, {
    this.asks = false,
    this.groups = const [],
    this.pinned = false,
    this.edition = 1,
    this.images = const [],
    required this.since,
  });

  static const maxTitle = 100;
  static const maxText = 4000;
  static const maxImages = 10;

  final String title;
  final String text;

  /// Ob alle bestätigen sollen, dass sie es gelesen haben.
  final bool asks;

  /// Für welche Gruppen. Leer: für alle.
  final List<String> groups;

  /// Steht oben, bis es jemand löst.
  final bool pinned;

  /// Steigt mit jeder Änderung, die alle erfahren sollen. Bestätigt ist nur die
  /// Fassung, die jemand gelesen hat.
  final int edition;
  final List<CardImage> images;
  final DateTime since;

  static News? of(PluginCard card) {
    final title = card.data.text('title', maxTitle);
    if (title.isEmpty) return null;
    // Früher stand der Zeitpunkt unter „since“.
    final since = card.data.time('posted') ?? card.data.time('since');
    return News(
      title,
      card.data.text('text', maxText),
      asks: card.data.flag('asks'),
      groups: card.data.texts('groups', max: 50),
      pinned: card.data.flag('pinned'),
      edition: card.data.whole('edition', min: 1, max: 100000) ?? 1,
      images: card.images,
      since: since == null || since.isAfter(card.at) ? card.at : since,
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    'text': text,
    if (asks) 'asks': true,
    if (groups.isNotEmpty) 'groups': groups,
    if (pinned) 'pinned': true,
    'edition': edition,
    'posted': since.millisecondsSinceEpoch,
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

/// Eine Gruppe mit denen, die sie leiten.
class Team {
  const Team(this.name, [this.leads = const []]);

  final String name;

  /// Matrix-IDs. Sie tragen Termine und Mitteilungen für die Gruppe ein.
  final List<String> leads;

  static Team? of(PluginCard card) {
    final name = card.data.text('name', 40);
    return name.isEmpty
        ? null
        : Team(name, card.data.texts('leads', max: 20, length: 255));
  }
}

/// Ein Kind ohne eigenes Konto. Es trägt ein, wer für es antwortet.
class Kid {
  const Kid(this.id, this.name, this.teams);

  static const maxName = 30;

  final String id;
  final String name;
  final List<String> teams;
}

/// Was jemand über sich angibt.
class Self {
  const Self(this.teams, this.kids, this.at);

  static const maxKids = 8;

  final List<String> teams;
  final List<Kid> kids;
  final DateTime at;

  static Self of(PluginCard card) {
    final at = card.data.time('set') ?? card.data.time('since');
    final ids = <String>{};
    return Self(card.data.texts('teams', max: 50), [
      for (final kid in card.data.maps('kids', max: maxKids))
        if ((kid.text('id', 20), kid.text('name', Kid.maxName))
            case (final id, final name)
            when id.isNotEmpty && name.isNotEmpty && ids.add(id))
          Kid(id, name, kid.texts('teams', max: 50)),
    ], at == null || at.isAfter(card.at) ? card.at : at);
  }
}

class ClubStore extends CircleStore with ForeignCalendars {
  ClubStore(super.host);

  static final slot = StoreSlot(ClubStore.new);
  static ClubStore of(PluginHost host) => slot.of(host);

  @override
  Set<String> get sharedKinds => const {
    occasionKind,
    newsKind,
    teamKind,
    roleKind,
    rosterKind,
    deskKind,
    lineKind,
    nudgeKind,
  };

  @override
  Set<String> get ownKinds => const {answerKind, selfKind, ackKind};

  /// Was eine Gruppenleitung für ihre Gruppen einstellen darf.
  static const _teamKinds = {occasionKind, newsKind, lineKind, nudgeKind};

  /// Die Tafel der Aufsicht gehört zu [DeskStore].
  @override
  bool takes(PluginBoard board) => board.kind == null;

  bool _moderates(String boardId, String userId) =>
      membersOf(boardId).any((m) => m.user.id == userId && m.moderates);

  /// Was für alle gilt, zählt nur von der Aufsicht.
  @override
  bool trusts(String boardId, String userId, String kind) =>
      !sharedKinds.contains(kind) || _moderates(boardId, userId);

  /// Eine Gruppenleitung darf einstellen, was nur ihre Gruppen betrifft. Damit
  /// sie nichts Fremdes ersetzen kann, beginnt die Kennung mit der ihrer Gruppe,
  /// und was die Aufsicht unter derselben Kennung für andere bestimmt hat, geht
  /// vor.
  @override
  bool counts(PluginCard card, List<PluginCard> rivals) {
    if (super.counts(card, rivals)) return true;
    if (!_teamKinds.contains(card.kind)) return false;
    final led = teamsLedBy(card.sender.id, card.roomId);
    if (led.isEmpty) return false;
    bool within(PluginCard card) => _within(card.data, led);
    final key = card.data.text('key', keyLength);
    final ruled = newest([
      for (final rival in rivals)
        if (_moderates(rival.roomId, rival.sender.id)) rival,
    ]);
    return led.any((team) => key.startsWith('$team.')) &&
        within(card) &&
        (ruled == null || within(ruled));
  }

  /// Wer nur Gruppen leitet, könnte sonst über eine erfundene frühere Fassung
  /// alle erreichen.
  @override
  Map<dynamic, dynamic> before(PluginCard card) {
    final was = super.before(card);
    return _moderates(card.roomId, card.sender.id) ||
            _within(was, teamsLedBy(card.sender.id, card.roomId))
        ? was
        : const {};
  }

  static bool _within(Map<dynamic, dynamic> data, Set<String> led) {
    final groups = data.texts('groups', max: 50, length: 255);
    return groups.isNotEmpty && groups.every(led.contains);
  }

  /// Welche Gruppen jemand leitet, der dabei ist.
  Set<String> teamsLedBy(String userId, [String? boardId]) {
    final id = boardId ?? circle?.id ?? '';
    final here = membersOf(id).any((m) => m.user.id == userId && !m.invited);
    return {
      if (here)
        for (final MapEntry(:key, value: card) in winners(teamKind, id).entries)
          if (!card.data.flag('gone'))
            if (Team.of(card)?.leads.contains(userId) ?? false) key,
    };
  }

  /// Welche Gruppen das eigene Konto leitet.
  Set<String> get led => teamsLedBy(host.me.id);

  /// Ob das eigene Konto Termine und Mitteilungen einstellen darf.
  bool get writes => leads || led.isNotEmpty;

  bool _mayEdit(Shared<Object> item) =>
      leads ||
      _within(item.card.data, led) &&
          led.any((team) => item.key.startsWith('$team.'));

  @override
  bool mayEdit(Shared<Occasion> item) => _mayEdit(item);

  bool mayEditNews(Shared<News> news) => _mayEdit(news);

  @override
  String keyFor(List<String> groups) {
    final own = led;
    final team = groups.where(own.contains).firstOrNull ?? groups.firstOrNull;
    return team == null ? newKey() : '$team.${newKey()}';
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    selfKind => true,
    ackKind => news.any((n) => n.key == card.data.text('to', keyLength)),
    _ => super.keepsAlive(card),
  };

  @override
  String? announce(PluginCard card) => switch (card.kind) {
    newsKind => switch (News.of(card)) {
      final news? when _touches(host.me.id, news.groups) =>
        '${board(card.roomId)?.name}: '
            '${news.edition > 1 ? 'Geändert: ' : ''}${news.title}',
      _ => null,
    },
    occasionKind => _named(card, occasionNews(card)),
    nudgeKind => _named(card, nudgeNews(card)),
    _ => null,
  };

  String? _named(PluginCard card, String? text) =>
      text == null ? null : '${board(card.roomId)?.name}: $text';

  @override
  Map<String, dynamic> facts(String kind, Map<String, dynamic> data) =>
      kind == newsKind
      ? {'edition': data['edition'] ?? 1}
      : super.facts(kind, data);

  // Gruppen.

  List<Shared<Team>> get _teams => shared(teamKind, Team.of);

  /// Kennung und Name, nach dem Alphabet.
  Map<String, String> get teams => {
    for (final team
        in _teams.toList()
          ..sort((a, b) => a.value.name.compareTo(b.value.name)))
      team.key: team.value.name,
  };

  /// Die Gruppen, die das eigene Konto leitet, mit Namen.
  Map<String, String> get ledTeams {
    final own = led;
    return {
      for (final MapEntry(:key, :value) in teams.entries)
        if (own.contains(key)) key: value,
    };
  }

  String teamNames(List<String> ids) {
    final all = teams;
    return [for (final id in ids) ?all[id]].join(', ');
  }

  Team? team(String id) => _teams.where((t) => t.key == id).firstOrNull?.value;

  /// Was jemand über sich angegeben hat.
  Self? selfOf(String userId) => entries(selfKind, Self.of)
      .where((e) => e.boardId == circle?.id && e.sender.id == userId)
      .firstOrNull
      ?.value;

  static (String, List<String>, DateTime)? _assigned(PluginCard card) {
    final user = card.data.text('user', 255);
    // Der eigene Zeitpunkt bleibt, wenn jemand anderes die Karte übernimmt.
    final at = card.data.time('set') ?? card.data.time('since');
    return user.isEmpty
        ? null
        : (
            user,
            card.data.texts('teams', max: 50),
            at == null || at.isAfter(card.at) ? card.at : at,
          );
  }

  /// Selbst gewählt oder von der Aufsicht eingeteilt, das Jüngere gilt.
  List<String> teamsOf(String userId) {
    final self = selfOf(userId);
    final assigned = shared(
      rosterKind,
      _assigned,
    ).where((r) => r.value.$1 == userId).firstOrNull;
    if (assigned != null &&
        (self == null || assigned.value.$3.isAfter(self.at))) {
      return assigned.value.$2;
    }
    return self?.teams ?? const [];
  }

  List<Kid> kidsOf(String userId) => selfOf(userId)?.kids ?? const [];

  /// Eine neue Karte statt einer Bearbeitung, das geht auch ohne Netz. Die alte
  /// räumt der Kreis weg.
  Future<void> _setSelf(List<String> teams, List<Kid> kids) => publish(
    circle!.id,
    selfKind,
    {
      'teams': teams,
      if (kids.isNotEmpty)
        'kids': [
          for (final kid in kids)
            {'id': kid.id, 'name': kid.name, 'teams': kid.teams},
        ],
      'set': now.millisecondsSinceEpoch,
    },
    text: [
      'Gruppen: ${teams.map((t) => this.teams[t]).nonNulls.join(', ')}',
      if (kids.isNotEmpty) 'Kinder: ${kids.map((k) => k.name).join(', ')}',
    ].join('\n'),
    key: 'self',
  );

  Future<void> setTeams(List<String> teams) =>
      _setSelf(teams, kidsOf(host.me.id));

  /// Trägt ein eigenes Kind ein oder ändert es.
  Future<void> saveKid(Kid kid) {
    final kids = kidsOf(host.me.id);
    final known = kids.any((k) => k.id == kid.id);
    if (!known && kids.length >= Self.maxKids) {
      throw const PluginException('Mehr Kinder gehen nicht.');
    }
    return _setSelf(teamsOf(host.me.id), [
      for (final old in kids) old.id == kid.id ? kid : old,
      if (!known) kid,
    ]);
  }

  Future<void> dropKid(String id) async {
    await _setSelf(teamsOf(host.me.id), [
      for (final kid in kidsOf(host.me.id))
        if (kid.id != id) kid,
    ]);
    // Auch die Antworten für das Kind sollen nicht stehen bleiben.
    for (final answer in entries(answerKind, Answer.of)) {
      if (answer.isOwn && answer.value.who == id) await removeEntry(answer);
    }
  }

  /// Die Aufsicht teilt jemanden ein. Wer später selbst wählt, geht vor.
  Future<void> assign(String userId, List<String> teams) => put(
    rosterKind,
    {'user': userId, 'teams': teams, 'set': now.millisecondsSinceEpoch},
    text: 'Einteilung: ${teams.map((t) => this.teams[t]).nonNulls.join(', ')}',
    key: shared(
      rosterKind,
      _assigned,
    ).where((r) => r.value.$1 == userId).firstOrNull?.key,
  );

  Future<void> saveTeam(Team team, {String? id}) async {
    final known = _teams.where((t) => t.key == id).firstOrNull?.value.leads;
    for (final lead in team.leads) {
      if (!(known ?? const []).contains(lead)) await discard(lead);
    }
    await put(
      teamKind,
      {'name': team.name, if (team.leads.isNotEmpty) 'leads': team.leads},
      text: 'Gruppe: ${team.name}',
      // Ohne Punkt, damit keine Kennung mit einer anderen beginnt.
      key: id ?? newKey(),
    );
  }

  Future<void> dropTeam(String id) =>
      drop(_teams.firstWhere((t) => t.key == id));

  /// Wen etwas für [groups] angeht. Leer steht für die Person selbst, sonst die
  /// Kennung ihres Kindes. Ohne Angabe einer Gruppe gilt jemand als betroffen,
  /// damit niemand etwas verpasst; für Kinder ist das die Angabe der Eltern.
  List<String> _whoOf(String userId, List<String> groups) {
    // Eine entfernte Gruppe schränkt nichts mehr ein.
    final wanted = groups.where(teams.containsKey).toSet();
    bool fits(List<String> own) => own.any(wanted.contains);
    final own = teamsOf(userId).where(teams.containsKey).toList();
    final kids = kidsOf(userId);
    return [
      if (wanted.isEmpty || fits(own) || own.isEmpty && kids.isEmpty) '',
      for (final kid in kids)
        if (kid.teams.where(teams.containsKey).toList() case final theirs
            when wanted.isEmpty || theirs.isEmpty || fits(theirs))
          kid.id,
    ];
  }

  bool _touches(String userId, List<String> groups) =>
      _whoOf(userId, groups).isNotEmpty;

  @override
  List<Askee> expected(Occasion occasion) => [
    for (final member in members)
      if (!member.invited)
        for (final who in _whoOf(member.user.id, occasion.groups))
          Askee(member.user.id, askeeName(member.user, who), who),
  ];

  @override
  List<Askee> mine(Occasion occasion) => [
    for (final who in _whoOf(host.me.id, occasion.groups))
      Askee(
        host.me.id,
        who.isEmpty
            ? 'Du'
            : kidsOf(host.me.id).firstWhere((k) => k.id == who).name,
        who,
      ),
  ];

  /// Ein Kind steht immer mit dem da, der für es antwortet.
  @override
  String askeeName(PluginUser user, String who) {
    if (who.isEmpty) return shortName(user);
    final kid = kidsOf(user.id).where((k) => k.id == who).firstOrNull;
    return '${kid?.name ?? 'Kind'} (${shortName(user)})';
  }

  /// Für ein Kind, das niemand (mehr) angibt, zählt keine Antwort.
  @override
  List<Entry<Answer>> answers(String key, DateTime day) => [
    for (final answer in super.answers(key, day))
      if (answer.value.who.isEmpty ||
          kidsOf(answer.sender.id).any((k) => k.id == answer.value.who))
        answer,
  ];

  @override
  bool concerns(Occasion occasion) => _touches(host.me.id, occasion.groups);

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

  /// Angeheftetes zuerst, dann das Neueste.
  List<Shared<News>> get news => shared(newsKind, News.of)
    ..sort(
      (a, b) => a.value.pinned != b.value.pinned
          ? (a.value.pinned ? -1 : 1)
          : b.value.since.compareTo(a.value.since),
    );

  bool newsConcerns(News news) => _touches(host.me.id, news.groups);

  /// Wer eine Mitteilung lesen soll.
  List<PluginMember> audience(News news) => [
    for (final member in members)
      if (!member.invited && _touches(member.user.id, news.groups)) member,
  ];

  Shared<News>? newsItem(String key) =>
      news.where((n) => n.key == key).firstOrNull;

  Future<String> saveNews(News news, {String? key}) => put(
    newsKind,
    news.toData(),
    text: '${news.title}\n${news.text}',
    key: key ?? keyFor(news.groups),
    images: news.images,
  );

  static (String, int)? _acked(PluginCard card) {
    final to = card.data.text('to', keyLength);
    return to.isEmpty
        ? null
        : (to, card.data.whole('edition', min: 1, max: 100000) ?? 1);
  }

  /// Wer die jetzige Fassung einer Mitteilung bestätigt hat.
  Set<String> readers(String key) {
    final edition = newsItem(key)?.value.edition ?? 1;
    return {
      for (final ack in entries(ackKind, _acked))
        if (ack.value.$1 == key &&
            ack.value.$2 >= edition &&
            ack.boardId == circle?.id)
          ack.sender.id,
    };
  }

  Future<void> acknowledge(Shared<News> news) async {
    if (readers(news.key).contains(host.me.id)) return;
    await publish(
      circle!.id,
      ackKind,
      {'to': news.key, 'edition': news.value.edition},
      text: 'Gelesen: ${news.value.title}',
      // Kürzer als mit Vorsatz, sonst passte die Kennung nicht.
      key: news.key,
    );
  }

  /// Was in den nächsten zwei Wochen auf eine Antwort des eigenen Kontos wartet,
  /// das Nächste zuerst. Von einer Reihe nur der nächste Tag.
  List<Happening> get waiting {
    final seen = <String>{};
    return [
      for (final next in between(dayOf(now), addDays(dayOf(now), 14)))
        if (next.item != null &&
            next.off == null &&
            next.end.isAfter(now) &&
            seen.add(next.key) &&
            missing(next).isNotEmpty)
          next,
    ];
  }

  // Tafel der Aufsicht.

  static String? _desk(PluginCard card) {
    final id = card.data.text('board', 255);
    return id.isEmpty ? null : id;
  }

  /// Ihre Kennung, wie die Aufsicht sie festgelegt hat. `null`: noch keine.
  String? get deskId => shared(deskKind, _desk).firstOrNull?.value;

  Future<void> setDesk(String boardId) => put(
    deskKind,
    {'board': boardId},
    text: 'Tafel der Aufsicht',
    key: shared(deskKind, _desk).firstOrNull?.key ?? 'desk',
  );

  @override
  Future<void> setLead(String userId, bool leads) async {
    // Erst die engere Tafel: Scheitert das, bleibt alles, wie es war.
    final desk = DeskStore.of(host);
    if (!leads) await desk.dismiss(userId);
    await super.setLead(userId, leads);
    if (leads) await desk.admit(userId);
  }

  @override
  Future<void> exclude(String userId) async {
    await DeskStore.of(host).dismiss(userId);
    await super.exclude(userId);
  }

  @override
  Future<void> leave() async {
    final desk = DeskStore.of(host);
    final inside = desk.circle != null;
    await super.leave();
    if (inside) await desk.leave();
  }
}
