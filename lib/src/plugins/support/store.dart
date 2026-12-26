import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'meet.dart';
import 'post.dart';

/// Eine Meldung an die Begleitung einer Gruppe.
class Report {
  const Report(this.signal, this.board, this.card, this.reason);

  final PluginSignal signal;
  final PluginBoard board;

  /// `null`: schon entfernt oder nicht geladen.
  final PluginCard? card;

  /// Text des Mitglieds, das meldet.
  final String reason;
}

/// Ein Treffen an einem bestimmten Tag.
typedef MeetDay = ({Entry<Meet> meet, DateTime day});

class SupportStore extends AreaStore {
  SupportStore(super.host) {
    _signals = host.signals().listen((all) {
      _all = all;
      notifyListeners();
    }, onError: (Object _) {});
  }

  static final slot = StoreSlot(SupportStore.new);
  static SupportStore of(PluginHost host) => slot.of(host);

  /// So lange bleibt ein Beitrag nach der letzten Antwort oder Änderung.
  static const quiet = Duration(days: 90);

  late final StreamSubscription<List<PluginSignal>> _signals;
  List<PluginSignal> _all = const [];
  final _people = <String, List<PluginMember>>{};
  final _watchedPeople = <String, StreamSubscription<List<PluginMember>>>{};

  /// Je Gruppe der Name, unter dem man dort schreibt.
  final aliases = <String, String>{};
  HelpCountry country = HelpCountry.ofRegion(
    PlatformDispatcher.instance.locale.countryCode,
  );
  String? _group;

  /// Beiträge, bei denen man „Ich denke an dich“ schon gesendet hat.
  final _near = <String>{};

  /// Themen, die man nicht sehen möchte.
  var hidden = <Topic>{};

  /// Gruppen, bei denen auch neue Beiträge gemeldet werden, nicht nur Antworten.
  var loud = <String>{};

  /// Ob das Gerät eigene alte Beiträge auch vom Server entfernt.
  bool sweeps = true;

  /// Angefangenes, je Gruppe oder Beitrag.
  final _drafts = <String, Map<String, dynamic>>{};

  /// Je Gruppe, wer beim letzten Mal schon mitlas.
  final _known = <String, List<String>>{};

  /// Schon Gemeldetes mit Zeitpunkt, dazu seit wann überhaupt gemeldet wird.
  final _told = <String, int>{};
  int? _tellFrom;

  /// Geplante Erinnerungen an Treffen.
  final _reminded = <String, ({int at, String board})>{};

  /// Unter welcher Kennung ein Treffen im Kalender steht. Sie ist gewürfelt und
  /// sagt außerhalb von Simul nichts.
  final _calendar = <String, ({String uid, int sequence, String board})>{};

  /// Gruppen, die es seit dem Start gab. Fehlt eine davon, ist man nicht mehr
  /// dabei. Eine nie gesehene kann auch nur noch nicht geladen sein.
  final _seen = <String>{};

  /// Meldungen, die ein Mitglied geschickt hat. Sie bleiben bis „Erledigt“, auch
  /// wenn die Person danach geht.
  final _accepted = <String>{};

  /// Wann eine Gruppe zuletzt ganz durchgesehen wurde.
  final _sweptAt = <String, int>{};
  final _tidied = <String>{};
  final _removing = <String>{};

  /// Der Beitrag, der gerade offen ist. Zu ihm wird nichts gemeldet.
  String? reading;

  @override
  Duration get life => quiet * 2;

  // Beiträge werden nie erneuert: Wer neu dazukommt, soll nicht lesen, was die
  // Gruppe sich vorher anvertraut hat. Treffen und Wissenswertes schon.
  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    infoKind => true,
    meetKind => Meet.of(card.data)?.isAhead(now) ?? false,
    _ => false,
  };

  @override
  Future<void> restore() async {
    Future<Map<dynamic, dynamic>> map(String key) async =>
        switch (await host.read(key)) {
          final Map<dynamic, dynamic> all => all,
          _ => const {},
        };
    Map<String, int> times(Map<dynamic, dynamic> all) => {
      for (final MapEntry(:key, :value) in all.entries)
        if (key is String && value is int) key: value,
    };
    for (final MapEntry(:key, :value) in (await map('aliases')).entries) {
      if (key is String && value is String) aliases[key] = value;
    }
    country =
        {'country': await host.read('country')}
            .pick('country', HelpCountry.values) ??
        country;
    if (await host.read('near') case final List<dynamic> all) {
      _near.addAll(all.whereType<String>());
    }
    for (final MapEntry(:key, :value) in (await map('drafts')).entries) {
      if (key is String && value is Map) {
        _drafts[key] = Map<String, dynamic>.from(value);
      }
    }
    for (final MapEntry(:key, :value) in (await map('known')).entries) {
      if (key is String && value is List) {
        _known[key] = value.whereType<String>().toList();
      }
    }
    final choices = await map('choices');
    hidden = choices.picks('hidden', Topic.values);
    loud = choices.texts('loud', max: 200, length: 255).toSet();
    sweeps = choices['sweeps'] != false;
    _told.addAll(times(await map('told')));
    final reminded = await map('reminded');
    for (final id in reminded.keys.whereType<String>()) {
      final data = reminded.child(id);
      if (data.whole('at') case final at?) {
        _reminded[id] = (at: at, board: data.text('board', 255));
      }
    }
    final calendar = await map('calendar');
    for (final id in calendar.keys.whereType<String>()) {
      final data = calendar.child(id);
      if (data.text('uid', 40) case final uid when uid.isNotEmpty) {
        _calendar[id] = (
          uid: uid,
          sequence: data.whole('sequence') ?? 0,
          board: data.text('board', 255),
        );
      }
    }
    if (await host.read('accepted') case final List<dynamic> all) {
      _accepted.addAll(all.whereType<String>());
    }
    _sweptAt.addAll(times(await map('swept')));
    _tellFrom = switch (await host.read('tellFrom')) {
      final int ms => ms,
      _ => null,
    };
    if (_tellFrom == null) {
      _tellFrom = now.millisecondsSinceEpoch;
      await host.write('tellFrom', _tellFrom);
    }
  }

  @override
  void dispose() {
    unawaited(_signals.cancel());
    for (final subscription in _watchedPeople.values) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _put(String key, Object? value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));

  // Gruppen und Leute.

  /// Die gerade gezeigte Gruppe. Gruppen werden nie vermischt.
  PluginBoard? get group => board(_group) ?? boards.firstOrNull;

  void show(String boardId) {
    _group = boardId;
    notifyListeners();
  }

  /// Offen lesbare Gruppen legt Simul nicht an. Kommt so eine von anderswo,
  /// schreibt man dort nichts.
  bool canWrite(PluginBoard board) => board.access != BoardAccess.open;

  List<PluginMember> people(String boardId) => _people[boardId] ?? const [];

  /// Ob jemand in der Gruppe ist. Solange die Liste fehlt, gilt niemand als
  /// Mitglied.
  bool isMember(String boardId, String userId) =>
      people(boardId).any((m) => m.user.id == userId && !m.invited);

  /// Begleitung sind die beim Gründen Genannten und wem sie die Aufsicht
  /// gegeben haben. Beides steht im Raum und lässt sich nicht vortäuschen.
  bool isCarer(PluginBoard board, String userId) {
    final carer = Carer.of(board);
    return carer != null &&
        (carer.people.contains(userId) ||
            people(board.id).any((m) => m.user.id == userId && m.moderates));
  }

  /// Ob jemand Treffen und Wissenswertes einstellen darf: mit Träger nur die
  /// Begleitung, in einem Kreis auf Einladung alle.
  bool mayLead(PluginBoard board, String userId) => !Carer.isKnown(board)
      ? false
      : Carer.of(board) == null
      ? board.access == BoardAccess.closed
      : isCarer(board, userId);

  /// Wer seit dem letzten Bestätigen dazugekommen ist, ohne Namen.
  int newcomers(String boardId) {
    final known = _known[boardId];
    if (known == null) return 0;
    return people(boardId)
        .where((m) => !m.invited && !m.isOwn && !known.contains(m.user.id))
        .length;
  }

  void welcome(String boardId) {
    _meet(boardId);
    notifyListeners();
  }

  void _meet(String boardId) {
    _known[boardId] = [
      for (final member in people(boardId))
        if (!member.invited) member.user.id,
    ];
    _put('known', _known);
  }

  void _watchPeople() {
    final ids = {for (final board in boards) board.id};
    for (final id in _watchedPeople.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_watchedPeople.remove(id)?.cancel());
      _people.remove(id);
    }
    for (final id in ids) {
      _watchedPeople[id] ??= host.members(id).listen((all) {
        _people[id] = all;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  // Zeit. Die Uhr des Geräts kann falsch gehen, deshalb zählt für alles, was
  // etwas entfernt, höchstens der jüngste Zeitpunkt vom Server.

  DateTime? get _serverNow {
    DateTime? last;
    void see(DateTime? at) {
      if (at != null && (last == null || at.isAfter(last!))) last = at;
    }

    for (final card in cards) {
      if (!card.pending) see(card.at);
    }
    for (final chat in chats) {
      see(chat.lastAt);
    }
    final here = now;
    return last == null || last!.isAfter(here) ? here : last;
  }

  // Beiträge.

  List<Entry<Post>> _posts(String boardId) => [
    for (final post in entries(postKind, Post.of))
      if (post.boardId == boardId) post,
  ];

  /// Alle Antworten je Beitrag, die älteste zuerst.
  Map<String, List<Entry<Reply>>> _answers(String boardId) {
    final all = <String, List<Entry<Reply>>>{};
    for (final reply in entries(replyKind, Reply.of).reversed) {
      if (reply.boardId == boardId) (all[reply.value.post] ??= []).add(reply);
    }
    return all;
  }

  /// Wann zuletzt etwas dazu geschrieben wurde.
  DateTime _lastWord(Entry<Post> post, List<Entry<Reply>> replies) => [
    post.card.at,
    ?post.value.changed,
    for (final reply in replies) reply.card.at,
  ].reduce((a, b) => a.isAfter(b) ? a : b);

  /// Beiträge, zu denen in den letzten 90 Tagen etwas kam, das Neueste zuerst.
  List<Entry<Post>> posts(String boardId) {
    final (oldest, answers) = (now.subtract(quiet), _answers(boardId));
    return [
      for (final post in _posts(boardId))
        if (_lastWord(post, answers[post.id] ?? const []).isAfter(oldest)) post,
    ];
  }

  /// Ob jemand das Thema ausgeblendet hat. Eigenes bleibt sichtbar.
  bool isHidden(Entry<Post> post) =>
      !post.isOwn && post.value.topics.any(hidden.contains);

  List<Entry<Reply>> replies(Entry<Post> post) =>
      _answers(post.boardId)[post.id] ?? const [];

  /// Beiträge anderer, auf die noch niemand geantwortet hat. Das sieht nur die
  /// Begleitung, damit niemand sich übersehen fühlt.
  List<Entry<Post>> waiting(String boardId) => [
    for (final post in posts(boardId))
      if (!post.isOwn && replies(post).isEmpty) post,
  ];

  /// Der Name, mit Kennzeichen, falls sich in der Gruppe noch jemand so nennt
  /// oder er nach einem Amt klingt, das die Person nicht hat.
  String nameOf(String boardId, String userId, String alias) {
    final group = board(boardId);
    final same = alias.toLowerCase();
    bool clash(PluginUser user, String other) =>
        user.id != userId && other.toLowerCase() == same;
    final doubled =
        entries(
          postKind,
          Post.of,
        ).any((p) => p.boardId == boardId && clash(p.sender, p.value.alias)) ||
        entries(
          replyKind,
          Reply.of,
        ).any((r) => r.boardId == boardId && clash(r.sender, r.value.alias)) ||
        entries(
          comingKind,
          Coming.of,
        ).any((c) => c.boardId == boardId && clash(c.sender, c.value.alias));
    final official =
        group != null &&
        !isCarer(group, userId) &&
        soundsOfficial(alias, Carer.of(group));
    return doubled || official ? '$alias (${markOf(userId)})' : alias;
  }

  /// Unter welchem Namen jemand in einer Gruppe zuletzt geschrieben hat.
  String? aliasOf(String boardId, String userId) {
    for (final post in _posts(boardId)) {
      if (post.sender.id == userId) return post.value.alias;
    }
    for (final reply in entries(replyKind, Reply.of)) {
      if (reply.boardId == boardId && reply.sender.id == userId) {
        return reply.value.alias;
      }
    }
    return null;
  }

  /// Der Name, unter dem jemand in einer gemeinsamen Gruppe geschrieben hat.
  /// `null`: Dort ist die Person nicht bekannt, auch wenn sie es behauptet.
  String? knownAs(String userId, String alias) {
    final same = alias.toLowerCase();
    for (final board in boards) {
      if (!isMember(board.id, userId)) continue;
      final names = [
        for (final post in _posts(board.id))
          if (post.sender.id == userId) post.value.alias,
        for (final reply in entries(replyKind, Reply.of))
          if (reply.boardId == board.id && reply.sender.id == userId)
            reply.value.alias,
      ];
      if (names.any((n) => n.toLowerCase() == same)) {
        return nameOf(board.id, userId, alias);
      }
    }
    return null;
  }

  Future<void> setAlias(String boardId, String alias) {
    final group = board(boardId);
    if (group != null &&
        !isCarer(group, host.me.id) &&
        soundsOfficial(alias, Carer.of(group))) {
      throw const PluginException(
        'Der Name klingt nach der Begleitung oder dem Träger. Nimm einen '
        'anderen, damit sich niemand täuscht.',
      );
    }
    aliases[boardId] = alias;
    notifyListeners();
    return host.write('aliases', aliases);
  }

  Future<void> setCountry(HelpCountry value) {
    country = value;
    notifyListeners();
    return host.write('country', value.name);
  }

  Future<void> choose({Set<Topic>? hidden, Set<String>? loud, bool? sweeps}) {
    this.hidden = hidden ?? this.hidden;
    if (loud != null) {
      // Gemeldet wird ab jetzt, nicht was schon dasteht.
      _markTold([
        for (final id in loud.difference(this.loud))
          for (final post in _posts(id)) post.id,
      ]);
      this.loud = loud;
    }
    this.sweeps = sweeps ?? this.sweeps;
    if (sweeps ?? false) _tidied.clear();
    notifyListeners();
    return host.write('choices', {
      'hidden': [for (final topic in this.hidden) topic.name],
      'loud': this.loud.toList(),
      'sweeps': this.sweeps,
    });
  }

  // Entwürfe.

  Map<String, dynamic>? draft(String key) => _drafts[key];

  /// `null` verwirft den Entwurf.
  void keepDraft(String key, Map<String, dynamic>? data) {
    if (data == null ? _drafts.remove(key) == null : false) return;
    if (data != null) _drafts[key] = data;
    _put('drafts', _drafts);
  }

  // Schreiben. Der Klartext der Karte bleibt allgemein, damit andere Clients
  // und Vorschauen nichts verraten.

  Future<void> write(String boardId, Post post) =>
      publish(boardId, postKind, post.toData(), text: 'Neuer Beitrag');

  Future<void> change(Entry<Post> entry, Post post) => revise(entry, {
    ...post.toData(),
    'changed': now.millisecondsSinceEpoch,
  }, text: 'Neuer Beitrag');

  Map<String, dynamic> _reply(Entry<Post> post, String text) => {
    'alias': aliases[post.boardId],
    'text': text,
    'post': post.key,
    'owner': post.sender.id,
  };

  Future<void> answer(Entry<Post> post, String text) => publish(
    post.boardId,
    replyKind,
    _reply(post, text),
    text: 'Neue Antwort',
  );

  Future<void> changeReply(Entry<Post> post, Entry<Reply> reply, String text) =>
      revise(reply, {
        ..._reply(post, text),
        'alias': reply.value.alias,
      }, text: 'Neue Antwort');

  /// Entfernt alles Eigene aus einer Gruppe, auch was Simul nicht mehr zeigt.
  Future<int> removeMine(String boardId) async {
    var count = 0;
    for (final card in await _everything(boardId)) {
      if (!card.isOwn || card.pending) continue;
      await host.remove(boardId, card.id);
      count++;
    }
    // Mit den Zusagen entfallen auch die Erinnerungen.
    for (final id in _reminded.keys.toList()) {
      if (_reminded[id]!.board != boardId) continue;
      _reminded.remove(id);
      await host.cancelReminder('meet $id');
    }
    _putReminded();
    _calendar.removeWhere((_, entry) => entry.board == boardId);
    _putCalendar();
    return count;
  }

  Future<List<PluginCard>> _everything(String boardId) async {
    await settled(boardId);
    for (var i = 0; i < 500 && !await host.loadOlder(boardId); i++) {
      if (isClosed) return const [];
    }
    // Was gerade geladen wurde, kommt erst mit der nächsten Meldung an.
    return host.cards(boardId).first;
  }

  // Aufräumen.

  /// Ob eine eigene Karte weg kann. [alive] sind die Beiträge, zu denen nach
  /// [oldest] noch etwas kam.
  bool _isOver(PluginCard card, DateTime oldest, Set<String> alive) {
    if (!card.at.isBefore(oldest)) return false;
    switch (card.kind) {
      // Was diese Fassung nicht versteht, bleibt stehen.
      case postKind:
        return Post.of(card) != null &&
            !alive.contains(entryId(card.sender.id, card.data.text('key', 40)));
      case replyKind:
        final reply = Reply.of(card);
        return reply != null && !alive.contains(reply.post);
      case comingKind:
        return Coming.of(card) != null;
      case meetKind:
        final meet = Meet.of(card.data);
        return meet != null && !meet.isAhead(oldest);
      default:
        return false;
    }
  }

  /// Entfernt Eigenes vom Server, zu dem seit 90 Tagen nichts mehr kam. Jede
  /// Karte höchstens einmal je Start. Liefert, wie viele es waren.
  Future<int> sweep(String boardId) async {
    final last = _sweptAt[boardId];
    final here = now.millisecondsSinceEpoch;
    // Einmal im Monat ganz bis zum Anfang, sonst reicht das Geladene.
    final deep =
        last == null ||
        last > here ||
        here - last > const Duration(days: 30).inMilliseconds;
    final all = deep
        ? await _everything(boardId)
        : [
            for (final card in cards)
              if (card.roomId == boardId) card,
          ];
    final server = _serverNow;
    if (server == null || isClosed) return 0;
    final oldest = server.subtract(quiet);
    // Was hier noch lebt, richtet sich nach allen Karten, auch den nicht mehr
    // gezeigten: Jede Antwort hält einen Beitrag am Leben.
    final alive = <String>{};
    for (final card in all) {
      // Den Zeitpunkt einer Änderung nennt der Absender, also zählt nur der
      // eigene.
      final said = card.isOwn ? card.data.time('changed') : null;
      final fresh =
          !card.at.isBefore(oldest) || said != null && !said.isBefore(oldest);
      if (!fresh) continue;
      if (card.kind == postKind) {
        alive.add(entryId(card.sender.id, card.data.text('key', 40)));
      } else if (Reply.of(card) case final reply? when card.kind == replyKind) {
        alive.add(reply.post);
      }
    }
    var count = 0;
    for (final card in all) {
      if (!card.isOwn || card.pending) continue;
      if (isClosed || !sweeps) return count;
      if (!_isOver(card, oldest, alive) || !_removing.add(card.id)) continue;
      await host.remove(boardId, card.id);
      count++;
    }
    if (deep) {
      _sweptAt[boardId] = here;
      _put('swept', _sweptAt);
    }
    return count;
  }

  /// Stellt eigene Treffen und Wissenswertes neu ein, bevor sie aus dem
  /// Geladenen fallen. Tun das zwei Geräte zugleich, stehen danach zwei frische
  /// Fassungen da, und keines hat noch einen Grund, es zu wiederholen.
  Future<void> _refresh(String boardId) async {
    final server = _serverNow;
    if (server == null) return;
    final newest = <String, PluginCard>{};
    for (final card in cards) {
      if (!card.isOwn || card.pending || card.roomId != boardId) continue;
      if (!keepsAlive(card)) continue;
      final key = '${card.kind} ${card.data.text('key', 40)}';
      final known = newest[key];
      if (known == null || known.at.isBefore(card.at)) newest[key] = card;
    }
    for (final card in newest.values) {
      if (isClosed || server.difference(card.at) < quiet) continue;
      final key = card.data.text('key', 40);
      if (key.isEmpty) continue;
      await repost(Entry(card, key, card.data, card.at), {
        ...card.data,
      }, text: card.text);
    }
  }

  Future<void> _tidy(String boardId) async {
    try {
      await _refresh(boardId);
      if (sweeps) await sweep(boardId);
    } on PluginException {
      // Beim nächsten Start wieder.
    }
  }

  // Treffen.

  /// Treffen der Gruppe. Bearbeitete Karten zählen nicht, denn beim Bearbeiten
  /// behält eine alte Karte Kennung und Zeitpunkt. Simul stellt deshalb neu ein.
  List<Entry<Meet>> meets(String boardId) => _led(
    boardId,
    entries(meetKind, (card) => card.edited ? null : Meet.of(card.data)),
  );

  List<Entry<Info>> infos(String boardId) => _led(
    boardId,
    entries(infoKind, (card) => card.edited ? null : Info.of(card)),
  );

  List<Entry<T>> _led<T>(String boardId, List<Entry<T>> all) {
    final group = board(boardId);
    return group == null
        ? const []
        : [
            for (final entry in all)
              if (entry.boardId == boardId && mayLead(group, entry.sender.id))
                entry,
          ];
  }

  /// Die nächsten Treffen, das früheste zuerst.
  List<MeetDay> nextMeets(String boardId, {int days = 62}) =>
      [
        for (final meet in meets(boardId))
          for (final day in meet.value.days(now, addDays(dayOf(now), days)))
            if (meet.value.endOn(day).isAfter(now)) (meet: meet, day: day),
      ]..sort(
        (a, b) =>
            a.meet.value.startOn(a.day).compareTo(b.meet.value.startOn(b.day)),
      );

  Future<void> saveMeet(String boardId, Meet meet, [Entry<Meet>? old]) =>
      old == null
      ? publish(boardId, meetKind, meet.toData(), text: 'Neues Treffen')
      : repost(old, meet.toData(), text: 'Treffen geändert');

  /// Lässt ein Treffen als Kalenderdatei speichern, eine Reihe ab [when].
  /// Noch einmal gespeichert, ersetzt es im Kalender das frühere. Liefert, wo
  /// die Datei liegt, oder `null`, wenn der Nutzer abbricht.
  Future<String?> saveCalendar(MeetDay when) async {
    final id = when.meet.id;
    final entry = switch (_calendar[id]) {
      final old? => (
        uid: old.uid,
        sequence: old.sequence + 1,
        board: old.board,
      ),
      null => (uid: newKey(), sequence: 0, board: when.meet.boardId),
    };
    final file = writeIcs('', [
      when.meet.value.toIcs(when.day, uid: entry.uid, sequence: entry.sequence),
    ], now: now);
    final path = await host.saveFile('Termin.ics', utf8.encode(file));
    if (path == null) return null;
    _calendar[id] = entry;
    _putCalendar();
    return path;
  }

  void _putCalendar() => _put('calendar', {
    for (final MapEntry(:key, :value) in _calendar.entries)
      key: {'uid': value.uid, 'sequence': value.sequence, 'board': value.board},
  });

  Future<void> saveInfo(String boardId, Info info, [Entry<Info>? old]) =>
      old == null
      ? publish(boardId, infoKind, info.toData(), text: 'Neuer Eintrag')
      : repost(old, info.toData(), text: 'Eintrag geändert');

  /// Wer an dem Tag kommt oder nicht. Nach einer Verlegung gilt Früheres nicht.
  List<Entry<Coming>> coming(MeetDay when) => [
    for (final answer in entries(comingKind, Coming.of))
      if (answer.boardId == when.meet.boardId &&
          answer.value.meet == when.meet.id &&
          answer.value.day == dayCode(when.day) &&
          answer.value.minutes == when.meet.value.minutes)
        answer,
  ];

  bool? comes(MeetDay when) =>
      coming(when).where((a) => a.isOwn).firstOrNull?.value.yes;

  Future<void> setComing(MeetDay when, bool yes) async {
    final meet = when.meet;
    final key =
        '${markOf(meet.id)}${meet.key.substring(0, meet.key.length.clamp(0, 20))}'
        '${dayCode(when.day)}';
    final data = {
      'alias': aliases[meet.boardId],
      'to': meet.key,
      'owner': meet.sender.id,
      'day': dayCode(when.day),
      'minutes': meet.value.minutes,
      'yes': yes,
    };
    final old = entries(comingKind, Coming.of)
        .where((a) => a.isOwn && a.boardId == meet.boardId && a.key == key)
        .firstOrNull;
    if (old == null) {
      await publish(
        meet.boardId,
        comingKind,
        data,
        text: 'Antwort zu einem Treffen',
        key: key,
      );
    } else {
      await revise(old, data, text: 'Antwort zu einem Treffen');
    }
  }

  /// Hält die Erinnerungen an Treffen auf dem Stand der eigenen Zusagen. Nach
  /// einem Start ohne Netz fehlen Gruppen oder Karten, deshalb sagt es nur ab,
  /// was nachweislich entfällt.
  void _planReminders() {
    _seen.addAll([for (final board in boards) board.id]);
    if (isFilling) return;
    final here = now.millisecondsSinceEpoch;
    final wanted = <String, ({int at, String board})>{};
    for (final board in boards) {
      for (final when in nextMeets(board.id, days: 21)) {
        if (when.meet.value.isOff(when.day) || comes(when) != true) continue;
        final at = when.meet.value
            .startOn(when.day)
            .subtract(const Duration(hours: 2))
            .millisecondsSinceEpoch;
        if (at > here) {
          wanted['${when.meet.id} ${dayCode(when.day)}'] = (
            at: at,
            board: board.id,
          );
        }
      }
    }
    var changed = false;
    for (final MapEntry(key: id, value: known) in _reminded.entries.toList()) {
      if (wanted.containsKey(id)) continue;
      if (known.at > here && !_isObsolete(id, known.board)) continue;
      _reminded.remove(id);
      changed = true;
      unawaited(host.cancelReminder('meet $id').catchError((Object _) {}));
    }
    for (final MapEntry(:key, :value) in wanted.entries) {
      if (_reminded[key] == value) continue;
      _reminded[key] = value;
      changed = true;
      unawaited(
        host
            .remind(
              'meet $key',
              DateTime.fromMillisecondsSinceEpoch(value.at),
              'In zwei Stunden ist euer Treffen',
            )
            .catchError((Object _) {}),
      );
    }
    if (changed) {
      _putReminded();
    }
  }

  void _putReminded() => _put('reminded', {
    for (final MapEntry(:key, :value) in _reminded.entries)
      key: {'at': value.at, 'board': value.board},
  });

  /// Ob feststeht, dass eine Erinnerung nicht mehr gilt.
  bool _isObsolete(String id, String boardId) {
    final group = board(boardId);
    if (group == null) return _seen.contains(boardId);
    final cut = id.lastIndexOf(' ');
    final (meetId, code) = (id.substring(0, cut), id.substring(cut + 1));
    final answer = entries(comingKind, Coming.of)
        .where(
          (a) =>
              a.isOwn &&
              a.boardId == boardId &&
              a.value.meet == meetId &&
              a.value.day == code,
        )
        .firstOrNull;
    // Die eigene Absage steht fest, egal was sonst noch fehlt.
    if (answer != null && !answer.value.yes) return true;
    final meet = meets(boardId).where((m) => m.id == meetId).firstOrNull;
    if (meet == null) {
      // Entfernt ist ein Treffen erst, wenn alles geladen ist und nur es fehlt.
      return answer != null &&
          !hasOlder &&
          Carer.isKnown(group) &&
          people(boardId).isNotEmpty;
    }
    final day = dayFromCode(code);
    return day == null ||
        meet.value.isOff(day) ||
        meet.value.days(day, day).isEmpty ||
        answer != null && answer.value.minutes != meet.value.minutes;
  }

  // Zeichen.

  bool wasNear(Entry<Post> post) => _near.contains(post.id);

  Future<void> beNear(Entry<Post> post) async {
    await host.sendSignal(post.sender.id, nearSignal, {'post': post.key});
    _near.add(post.id);
    notifyListeners();
    await host.write('near', _near.toList());
  }

  /// Ob jemand aus der Gruppe an einen eigenen Beitrag gedacht hat. Wie viele es
  /// sind, zeigt Simul nicht.
  bool someoneNear(Entry<Post> post) =>
      post.isOwn &&
      _all.any(
        (s) =>
            s.kind == nearSignal &&
            s.data.text('post', 40) == post.key &&
            isMember(post.boardId, s.from),
      );

  /// Ob eine Meldung über [senderId] an die Begleitung geht und nicht an den
  /// Betreiber des Servers.
  bool reportsToCarers(String boardId, String senderId) =>
      _reportTo(boardId, senderId).isNotEmpty;

  List<String> _reportTo(String boardId, String senderId) {
    final group = board(boardId);
    if (group == null || Carer.of(group) == null) return const [];
    final carers = {
      ...Carer.of(group)!.people,
      for (final member in people(boardId))
        if (member.moderates && !member.invited) member.user.id,
    };
    // Über die Begleitung selbst entscheidet nicht sie.
    return carers.contains(senderId) ? const [] : carers.toList();
  }

  /// Sendet eine Meldung an die Begleitung, sonst an den Betreiber des Servers.
  Future<void> report(PluginCard card, String reason) async {
    // Kurz nach dem Start ist der Träger noch unbekannt. Ohne zu warten ginge
    // die Meldung an ihm vorbei.
    for (var i = 0; i < 50; i++) {
      final group = board(card.roomId);
      if (group == null || Carer.isKnown(group) || isClosed) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final carers = _reportTo(card.roomId, card.sender.id);
    if (carers.isEmpty) return host.report(card.roomId, card.id, reason);
    for (final carer in carers) {
      await host.sendSignal(carer, reportSignal, {
        'board': card.roomId,
        'card': card.id,
        'reason': reason,
      });
    }
  }

  /// Ob jemand dabei ist oder es war: Wer dort etwas geschrieben hat, war drin.
  bool _wasMember(String boardId, String userId) =>
      isMember(boardId, userId) ||
      cards.any((c) => c.roomId == boardId && c.sender.id == userId);

  void _acceptReports() {
    final fresh = [
      for (final signal in _all)
        if (signal.kind == reportSignal && !_accepted.contains(signal.id))
          if (_wasMember(signal.data.text('board', 255), signal.from))
            signal.id,
    ];
    if (fresh.isEmpty) return;
    _accepted.addAll(fresh);
    _put('accepted', _accepted.toList());
  }

  Future<void> finishReport(Report report) async {
    await host.forgetSignal(report.signal.id);
    if (_accepted.remove(report.signal.id)) {
      _put('accepted', _accepted.toList());
    }
  }

  /// Meldungen aus Gruppen, die man begleitet, nur von Mitgliedern.
  List<Report> get reports => [
    for (final signal in _all)
      if (signal.kind == reportSignal)
        if (board(signal.data.text('board', 255)) case final group?
            when group.canModerate && _accepted.contains(signal.id))
          Report(
            signal,
            group,
            cards
                .where(
                  (c) =>
                      c.roomId == group.id &&
                      c.id == signal.data.text('card', 255),
                )
                .firstOrNull,
            signal.data.text('reason', 500),
          ),
  ];

  Future<String> writeTo(Entry<Post> post, String text) => host.startChat(
    post.sender.id,
    first: CardDraft(
      kind: helloKind,
      data: {'v': 1, 'alias': aliases[post.boardId] ?? '', 'text': text},
      text: text,
    ),
  );

  // Melden.

  @override
  void changed() {
    _watchPeople();
    if (!restored) return;
    for (final board in boards) {
      // Wer beim ersten Mal schon da ist, gilt nicht als neu.
      if (_known[board.id] == null && people(board.id).isNotEmpty) {
        _meet(board.id);
      }
    }
    _acceptReports();
    _tell();
    _planReminders();
    if (isFilling) return;
    for (final board in boards) {
      if (_tidied.add(board.id)) unawaited(_tidy(board.id));
    }
  }

  /// Ob Simul gerade vorn ist. Offen im Hintergrund liest niemand mit.
  bool get _isLooking => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };

  void _tell() {
    final from = _tellFrom;
    if (from == null) return;
    // Kennung, Zeitpunkt, Text. Inhalte stehen nie darin.
    final news = <(String, DateTime, String)>[
      for (final board in boards) ...[
        for (final MapEntry(key: post, value: replies) in _answers(
          board.id,
        ).entries)
          for (final reply in replies)
            if (!reply.isOwn && post.startsWith('${host.me.id} '))
              if (post != reading || !_isLooking)
                (reply.id, reply.card.at, 'Jemand hat dir geantwortet'),
        if (loud.contains(board.id))
          for (final post in _posts(board.id))
            if (!post.isOwn && !isHidden(post))
              (post.id, post.since, 'Es gibt einen neuen Beitrag'),
        for (final meet in meets(board.id))
          if (!meet.isOwn && meet.value.isAhead(now))
            (meet.id, meet.since, 'Es gibt ein neues Treffen'),
        for (final request in board.requests)
          (
            'ask ${board.id} ${request.user.id}',
            now,
            'Jemand möchte in deine Gruppe',
          ),
        for (final post in _posts(board.id))
          if (post.isOwn && someoneNear(post))
            ('near ${post.id}', now, 'Jemand denkt an dich'),
      ],
      for (final report in reports)
        (
          'report ${report.signal.id}',
          report.signal.at,
          'Eine Meldung wartet auf dich',
        ),
    ];
    final fresh = [
      for (final item in news)
        if (item.$2.millisecondsSinceEpoch > from &&
            !_told.containsKey(item.$1))
          item,
    ];
    if (fresh.isEmpty) return;
    final here = now.millisecondsSinceEpoch;
    _told
      ..addAll({for (final item in fresh) item.$1: here})
      ..removeWhere((_, at) => here - at > (life * 2).inMilliseconds);
    _put('told', _told);
    host.notify(
      fresh.length == 1 ? fresh.single.$3 : 'Es gibt Neues in deiner Gruppe',
    );
  }

  /// Was in einem offenen Beitrag zu lesen war, wird nicht mehr gemeldet.
  void read(Entry<Post> post) {
    if (!_isLooking) return;
    _markTold([for (final reply in replies(post)) reply.id]);
  }

  void _markTold(List<String> ids) {
    final fresh = ids.where((id) => !_told.containsKey(id)).toList();
    if (fresh.isEmpty) return;
    final here = now.millisecondsSinceEpoch;
    _told.addAll({for (final id in fresh) id: here});
    _put('told', _told);
  }
}
