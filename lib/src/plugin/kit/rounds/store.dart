import 'dart:async';
import 'dart:math';

import '../../api.dart';
import '../data.dart';
import '../store.dart';
import '../when.dart';
import 'round.dart';

/// Wie es mit einer eigenen Anfrage steht.
enum AskState { sent, declined, joined }

/// Eine Anfrage an eine eigene Runde.
class Request {
  const Request(
    this.signal,
    this.round,
    this.note,
    this.seats, {
    this.more = const {},
  });

  final PluginSignal signal;
  final Entry<Round> round;
  final String note;
  final int seats;

  /// Eigene Angaben des Plugins.
  final Map<dynamic, dynamic> more;

  String get userId => signal.from;
}

/// Runden mit Anfrage und Zusage: Wer mitmachen will, fragt mit einem
/// verschlüsselten Zeichen an. Bei einer Zusage entsteht eine Gruppe, erst darin
/// steht der genaue Treffpunkt.
class RoundStore extends AreaStore {
  RoundStore(super.host, {required this.fits, this.groupName}) {
    _signals = host.signals().listen((signals) {
      _inbox = signals;
      _sort();
      notifyListeners();
    }, onError: (Object _) {});
  }

  /// Ob ein Gesuch inhaltlich zu einer Runde passt.
  final bool Function(Round round, Wish wish) fits;

  /// Wie die Gruppe nach einer Zusage heißt, sonst wie die Runde. Der Server
  /// kann den Namen lesen.
  final String Function(Entry<Round> round)? groupName;

  StreamSubscription<Object?>? _signals;
  List<PluginSignal> _inbox = const [];
  Timer? _tick;

  /// Eigene Anfragen, nach Kennung der Runde.
  final _asked = <String, ({AskState state, int at, String title})>{};

  /// Zu eigenen Runden: Treffpunkt, vergebene Plätze je Person und wer
  /// eingeladen wurde.
  final _notes = <String, Map<String, dynamic>>{};
  final _told = <String>{};
  final _people = <String, StreamSubscription<List<PluginMember>>>{};
  final _members = <String, List<PluginMember>>{};
  final _busy = <String>{};
  bool _sorted = false;

  @override
  Duration get life => const Duration(days: 120);
  @override
  int get maxLoads => 30;

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    roundKind => Round.of(card)?.isOpen(now) ?? false,
    wishKind => Wish.of(card)?.isOpen(now) ?? false,
    _ => false,
  };

  @override
  Future<void> restore() async {
    if (await host.read('rounds.asked') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        final json = all.child(id);
        final state = json.pick('state', AskState.values);
        if (state == null) continue;
        _asked[id] = (
          state: state,
          at: json.whole('at') ?? 0,
          title: json.text('title', Round.maxTitle),
        );
      }
    }
    if (await host.read('rounds.own') case final Map<dynamic, dynamic> all) {
      for (final key in all.keys.whereType<String>()) {
        _notes[key] = {...all.child(key).cast<String, dynamic>()};
      }
    }
    if (await host.read('rounds.told') case final List<dynamic> all) {
      _told.addAll(all.whereType<String>());
    }
    if (!isClosed) {
      _tick = Timer.periodic(
        const Duration(minutes: 10),
        (_) => notifyListeners(),
      );
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_signals?.cancel());
    for (final subscription in _people.values) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _save(String key, Object value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));

  void _saveAsked() => _save('rounds.asked', {
    for (final MapEntry(:key, :value) in _asked.entries)
      key: {'state': value.state.name, 'at': value.at, 'title': value.title},
  });

  void _saveOwn() => _save('rounds.own', _notes);

  // Lesen.

  List<Entry<Round>> get allRounds => entries(roundKind, Round.of);

  /// Was noch bevorsteht, das Nächste zuerst.
  List<Entry<Round>> get rounds {
    final now = this.now;
    return [
      for (final round in allRounds)
        if (round.value.isOpen(now)) round,
    ]..sort((a, b) => a.value.next(now).compareTo(b.value.next(now)));
  }

  List<Entry<Round>> get mine => [
    for (final round in allRounds)
      if (round.isOwn && _shown(round.value)) round,
  ];

  /// Eigenes bleibt nach dem Beginn noch einen Tag in der Übersicht.
  bool _shown(Round round) =>
      !round.cancelled &&
      (round.isRegular
          ? round.until!.isAfter(now)
          : round.start.add(const Duration(days: 1)).isAfter(now));

  Entry<Round>? round(String? id) =>
      allRounds.where((r) => r.id == id).firstOrNull;

  /// Gesuche, das neueste zuerst.
  List<Entry<Wish>> get wishes => [
    for (final wish in entries(wishKind, Wish.of))
      if (wish.value.isOpen(now)) wish,
  ];

  List<Entry<Wish>> get myWishes => [
    for (final wish in wishes)
      if (wish.isOwn) wish,
  ];

  Entry<Wish>? wish(String? id) => wishes.where((w) => w.id == id).firstOrNull;

  bool matches(Round round, Wish wish) =>
      wish.suits(round, now) && fits(round, wish);

  /// Wer etwas sucht, das zu [round] passt.
  List<Entry<Wish>> wishesFor(Entry<Round> round) => [
    for (final wish in wishes)
      if (!wish.isOwn &&
          wish.boardId == round.boardId &&
          matches(round.value, wish.value))
        wish,
  ];

  /// Runden anderer, die zu einem eigenen Gesuch passen.
  List<Entry<Round>> roundsFor(Entry<Wish> wish) => [
    for (final round in rounds)
      if (!round.isOwn &&
          round.boardId == wish.boardId &&
          matches(round.value, wish.value))
        round,
  ];

  AskState? asked(Entry<Round> round) => groupOf(round) != null && !round.isOwn
      ? AskState.joined
      : switch (_asked[round.id]?.state) {
          // Die Gruppe ist verlassen, neu anfragen geht.
          AskState.joined => null,
          final state => state,
        };

  static String? groupId(PluginChat chat) {
    if (!chat.isGroup || chat.isRequest) return null;
    final key = chat.about.text('about', 40);
    final owner = chat.about.text('owner', 255);
    return key.isEmpty || owner.isEmpty ? null : entryId(owner, key);
  }

  List<PluginChat> get groups => [
    for (final chat in chats)
      if (groupId(chat) != null) chat,
  ];

  PluginChat? groupOf(Entry<Round> round) =>
      chats.where((c) => groupId(c) == round.id).firstOrNull;

  bool _isOwnGroup(PluginChat chat) =>
      chat.about.text('owner', 255) == host.me.id;

  /// Offene Anfragen an eigene Runden, die älteste zuerst.
  List<Request> get requests {
    final own = {
      for (final round in allRounds)
        if (round.isOwn && _shown(round.value)) round.key: round,
    };
    final seen = <String>{};
    return [
      for (final signal in _inbox)
        if (signal.kind == 'ask')
          if (own[signal.data.text('round', 40)] case final round?
              when seen.add('${signal.from} ${round.key}'))
            Request(
              signal,
              round,
              signal.data.text('note', 300),
              signal.data.whole('seats', min: 1, max: Round.maxSeats) ?? 1,
              more: signal.data.child('more'),
            ),
    ];
  }

  List<Request> requestsFor(Entry<Round> round) => [
    for (final request in requests)
      if (request.round.id == round.id) request,
  ];

  /// Runden, zu denen jemand ausdrücklich einlädt.
  List<Entry<Round>> get invitedTo {
    final ids = {
      for (final signal in _inbox)
        if (signal.kind == 'invite')
          entryId(signal.from, signal.data.text('round', 40)),
    };
    return [
      for (final round in rounds)
        if (ids.contains(round.id) && asked(round) == null) round,
    ];
  }

  /// Wie jemand auf der Tafel heißt, sonst nach der Matrix-ID.
  PluginUser person(String userId) =>
      cards.where((c) => c.sender.id == userId).firstOrNull?.sender ??
      _members.values
          .expand((m) => m)
          .where((m) => m.user.id == userId)
          .firstOrNull
          ?.user ??
      PluginUser(id: userId, name: '');

  // Anbieten.

  String spotOf(String key) => _notes[key]?.text('spot', Meet.maxSpot) ?? '';
  String noteOf(String key) => _notes[key]?.text('note', 500) ?? '';

  Future<Entry<Round>?> offer(
    String boardId,
    Round round, {
    required String text,
    String spot = '',
    String note = '',
  }) async {
    final key = newKey();
    _notes[key] = {'spot': spot, 'note': note};
    _saveOwn();
    await publish(boardId, roundKind, round.toData(), text: text, key: key);
    return this.round(entryId(host.me.id, key));
  }

  Future<void> change(
    Entry<Round> entry,
    Round round, {
    required String text,
    String? spot,
    String? note,
  }) async {
    await revise(entry, round.toData(), text: text);
    final own = _notes[entry.key] ??= {};
    if (spot != null) own['spot'] = spot;
    if (note != null) own['note'] = note;
    _saveOwn();
    if (groupOf(entry) case final group?) await _tell(group.id, entry, round);
  }

  /// Schreibt den gültigen Stand in die Gruppe. Er wird neu gesendet, nicht
  /// bearbeitet, damit ihn auch lesen kann, wer gerade dazugekommen ist.
  Future<void> _tell(String groupId, Entry<Round> entry, Round round) => _post(
    groupId,
    Meet.from(
      entry.key,
      round,
      spot: spotOf(entry.key),
      note: noteOf(entry.key),
    ),
  );

  Future<void> _post(String groupId, Meet meet) async {
    final old = [
      for (final card in await host.cards(groupId).first)
        if (card.isOwn && card.kind == meetKind && !card.pending) card,
    ];
    await host.post(groupId, meet.toDraft(now));
    for (final card in old) {
      await host.remove(groupId, card.id);
    }
  }

  /// Sagt ab: Die Runde verschwindet, und in der Gruppe steht es.
  Future<void> cancel(Entry<Round> entry, {required String text}) async {
    await change(entry, entry.value.copyWith(cancelled: true), text: text);
    for (final request in requestsFor(entry)) {
      await decline(request);
    }
  }

  Future<void> accept(Request request) async {
    final entry = round(request.round.id) ?? request.round;
    final own = _notes[entry.key] ??= {};
    var group = groupOf(entry)?.id;
    if (group == null) {
      group = await host.createGroup(
        groupName?.call(entry) ?? entry.value.title,
        about: aboutRound(entry),
        invite: [request.userId],
      );
    } else {
      await host.inviteToGroup(group, request.userId);
    }
    own['seats'] = {
      ...(own['seats'] as Map<dynamic, dynamic>? ?? const {}),
      request.userId: request.seats,
    };
    own['asks'] = {
      ...own.child('asks'),
      request.userId: {'note': request.note, 'more': request.more},
    };
    _saveOwn();
    await host.forgetSignal(request.signal.id);
    await _tell(group, entry, entry.value);
    await _count(entry, plus: request);
  }

  Future<void> decline(Request request) async {
    await host.sendSignal(request.userId, 'no', {'round': request.round.key});
    await host.forgetSignal(request.signal.id);
  }

  /// Lädt jemanden mit passendem Gesuch ein. Fragt er an, ist er dabei.
  Future<void> invite(Entry<Round> round, String userId) async {
    await host.sendSignal(userId, 'invite', {'round': round.key});
    final own = _notes[round.key] ??= {};
    own['invited'] = {
      ...own.texts('invited', max: 200, length: 255),
      userId,
    }.toList();
    _saveOwn();
    notifyListeners();
  }

  bool isInvited(Entry<Round> round, String userId) =>
      _notes[round.key]
          ?.texts('invited', max: 200, length: 255)
          .contains(userId) ??
      false;

  int seatsOf(String key, String userId) =>
      _notes[key]?.child('seats').whole(userId, min: 1, max: Round.maxSeats) ??
      1;

  /// Was jemand bei seiner Anfrage geschrieben hat, für eigene Runden.
  ({String note, Map<dynamic, dynamic> more}) askOf(String key, String userId) {
    final ask = _notes[key]?.child('asks').child(userId) ?? const {};
    return (note: ask.text('note', 300), more: ask.child('more'));
  }

  /// Wer bei einer eigenen Runde zugesagt ist, ohne einen selbst.
  List<PluginUser> guestsOf(Entry<Round> round) => [
    for (final member in _members[groupOf(round)?.id] ?? const <PluginMember>[])
      if (!member.isOwn) member.user,
  ];

  /// Führt nach, wie viele Plätze vergeben sind. Wer die Gruppe verlässt, macht
  /// seinen wieder frei.
  Future<void> _count(Entry<Round> entry, {Request? plus}) async {
    final group = groupOf(entry);
    if (group == null || !_busy.add(entry.key)) return;
    try {
      final users = {
        for (final member in _members[group.id] ?? const <PluginMember>[])
          if (!member.isOwn) member.user.id,
        ?plus?.userId,
      };
      var taken = 0;
      for (final user in users) {
        taken += seatsOf(entry.key, user);
      }
      taken = taken.clamp(0, Round.maxSeats);
      final current = round(entry.id);
      if (current == null || current.value.taken == taken) return;
      final value = current.value.copyWith(taken: taken);
      await revise(current, value.toData(), text: current.card.text);
    } on PluginException {
      // Beim nächsten Wechsel in der Gruppe stimmt es wieder.
    } finally {
      _busy.remove(entry.key);
    }
  }

  // Mitmachen.

  Future<void> ask(
    Entry<Round> round, {
    String note = '',
    int seats = 1,
    Map<String, dynamic> more = const {},
  }) async {
    await host.sendSignal(round.sender.id, 'ask', {
      'round': round.key,
      if (note.isNotEmpty) 'note': note,
      if (seats > 1) 'seats': seats,
      if (more.isNotEmpty) 'more': more,
    });
    _mark(round.id, AskState.sent, round.value.title);
  }

  /// Zieht eine Anfrage zurück oder sagt nach einer Zusage wieder ab.
  Future<void> withdraw(Entry<Round> round) async {
    await host.sendSignal(round.sender.id, 'out', {'round': round.key});
    if (groupOf(round) case final group?) await host.leaveChat(group.id);
    _asked.remove(round.id);
    _saveAsked();
    notifyListeners();
  }

  Future<void> dismissInvitation(Entry<Round> round) async {
    for (final signal in [..._inbox]) {
      if (signal.kind == 'invite' &&
          entryId(signal.from, signal.data.text('round', 40)) == round.id) {
        await host.forgetSignal(signal.id);
      }
    }
  }

  void _mark(String id, AskState state, String title) {
    _asked[id] = (state: state, at: now.millisecondsSinceEpoch, title: title);
    _saveAsked();
    notifyListeners();
  }

  // Suchen.

  Future<void> seek(String boardId, Wish wish, {required String text}) async {
    final old = myWishes.where((w) => w.boardId == boardId).firstOrNull;
    if (old == null) {
      await publish(boardId, wishKind, wish.toData(), text: text);
    } else {
      await revise(old, wish.toData(), text: text);
    }
  }

  // Von selbst.

  /// Zeichen, die nichts mehr bedeuten, verschwinden.
  void _sort() {
    if (!restored) return;
    for (final signal in _inbox) {
      final key = signal.data.text('round', 40);
      final forget = switch (signal.kind) {
        'no' => () {
          final id = entryId(signal.from, key);
          final known = _asked[id];
          if (known?.state == AskState.sent) {
            _mark(id, AskState.declined, known!.title);
            _notify(
              'no ${signal.id}',
              'Diesmal klappt es nicht: ${known.title}',
            );
          }
          return true;
        }(),
        'out' => () {
          for (final other in [..._inbox]) {
            if (other.kind == 'ask' &&
                other.from == signal.from &&
                other.data.text('round', 40) == key) {
              unawaited(host.forgetSignal(other.id));
            }
          }
          return true;
        }(),
        'ask' ||
        'invite' => now.difference(signal.at) > const Duration(days: 60),
        _ => true,
      };
      if (forget) unawaited(host.forgetSignal(signal.id));
    }
  }

  void _notify(String id, String text) {
    if (!_told.add(id)) return;
    _save('rounds.told', _told.skip(max(0, _told.length - 300)).toList());
    host.notify(text);
  }

  @override
  void changed() {
    if (!restored || !ready) return;
    if (!_sorted) {
      _sorted = true;
      _sort();
    }
    _join();
    _watchGroups();
    _answerInvited();
    for (final request in requests) {
      if (isInvited(request.round, request.userId)) continue;
      _notify(
        'ask ${request.signal.id}',
        '${shortName(person(request.userId))} möchte mitmachen: '
            '${request.round.value.title}',
      );
    }
    for (final round in invitedTo) {
      _notify(
        'invite ${round.id}',
        '${shortName(round.sender)} lädt dich ein: ${round.value.title}',
      );
    }
    for (final group in groups) {
      final id = groupId(group)!;
      if (_asked[id]?.state == AskState.sent) {
        _mark(id, AskState.joined, _asked[id]!.title);
      }
    }
    if (now.hour >= 17) _remind();
  }

  /// Eine Einladung in die Gruppe von jemandem, den man gefragt hat, ist die
  /// Zusage.
  void _join() {
    final hosts = {
      for (final MapEntry(:key, :value) in _asked.entries)
        if (value.state == AskState.sent) key.split(' ').first: value.title,
    };
    for (final chat in chats) {
      if (!chat.isGroup || !chat.isRequest) continue;
      final title = hosts[chat.peer];
      if (title == null || !_busy.add(chat.id)) continue;
      unawaited(
        host
            .acceptChat(chat.id)
            .then(
              (_) => _notify('in ${chat.id}', 'Du bist dabei: ${chat.name}'),
            )
            .catchError((Object _) {})
            .whenComplete(() => _busy.remove(chat.id)),
      );
    }
  }

  void _answerInvited() {
    for (final request in requests) {
      if (!isInvited(request.round, request.userId)) continue;
      if (request.round.value.free < request.seats) continue;
      if (!_busy.add('auto ${request.signal.id}')) continue;
      unawaited(accept(request).catchError((Object _) {}));
    }
  }

  void _watchGroups() {
    final own = {
      for (final chat in groups)
        if (_isOwnGroup(chat)) chat.id: chat,
    };
    for (final id in _people.keys.toList()) {
      if (own.containsKey(id)) continue;
      unawaited(_people.remove(id)?.cancel());
      _members.remove(id);
    }
    for (final MapEntry(:key, value: chat) in own.entries) {
      if (_people.containsKey(key)) continue;
      _people[key] = host.members(key).listen((members) {
        _members[key] = members;
        notifyListeners();
        final entry = round(groupId(chat));
        if (entry != null && entry.value.isOpen(now)) {
          unawaited(_count(entry));
        }
      }, onError: (Object _) {});
    }
  }

  /// Am Abend vorher, einmal.
  void _remind() {
    for (final group in groups) {
      final entry = round(groupId(group));
      if (entry == null || entry.value.isRegular || entry.value.cancelled) {
        continue;
      }
      if (daysBetween(now, entry.value.start) != 1) continue;
      _notify(
        'soon ${entry.id}',
        'Morgen um ${showTime(entry.value.start)}: ${entry.value.title}',
      );
    }
  }
}

/// Der Server kann das lesen: nur die zufällige Kennung und wem sie gehört.
Map<String, dynamic> aboutRound(Entry<Round> round) => {
  'about': round.key,
  'owner': round.sender.id,
};
