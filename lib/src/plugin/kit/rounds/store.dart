import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals, protected, setEquals;

import '../../api.dart';
import '../data.dart';
import '../ical.dart';
import '../store.dart';
import 'round.dart';

/// Wie es mit einer eigenen Anfrage steht.
enum AskState { sent, declined, joined }

typedef _Sent = ({
  Round round,
  String text,
  List<CardImage>? images,
  DateTime at,
});

typedef _Asked = ({
  AskState state,
  int at,
  String title,
  String? group,

  /// Wofür angefragt ist.
  int seats,
  Map<dynamic, dynamic> more,
});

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

  /// Eigene Angaben des Plugins, siehe `RoundArea.askFields`.
  final Map<dynamic, dynamic> more;

  String get userId => signal.from;
}

/// Runden mit Anfrage und Zusage: Wer mitmachen will, fragt mit einem
/// verschlüsselten Zeichen an. Bei einer Zusage entsteht eine Gruppe, erst darin
/// steht der genaue Treffpunkt.
class RoundStore extends AreaStore {
  RoundStore(
    super.host, {
    required this.fits,
    this.maxAsk = 1,
    this.groupName,
  }) {
    _signals = host.signals().listen((signals) {
      _inbox = signals;
      _sort();
      notifyListeners();
    }, onError: (Object _) {});
  }

  /// Ob ein Gesuch inhaltlich zu einer Runde passt.
  final bool Function(Round round, Wish wish) fits;

  /// Für so viele Personen darf eine Anfrage gelten, egal was in ihr steht.
  final int maxAsk;

  /// Wie die Gruppe einer Runde auf dem Server heißt. Der Server liest den
  /// Namen, der Titel gehört deshalb nicht hinein. Angezeigt wird [titleOf].
  final String Function(Entry<Round> round)? groupName;

  /// So lange bleibt nach dem Ende einer Runde liegen, was nur dieses Gerät dazu
  /// weiß.
  Duration get keeps => const Duration(days: 30);

  /// Ob Treffpunkt und Hinweis dann auch aus der eigenen Gruppe verschwinden.
  bool get clearsMeet => false;

  /// Ob jemand mehrere Gesuche zugleich auf einer Tafel haben kann.
  bool get manyWishes => false;

  /// Liest eine Runde von der Tafel. `null`: Sie gehört nicht in den Bereich.
  @protected
  Round? readRound(PluginCard card) => Round.of(card);

  /// Welche Teile einer Runde jemand belegt, der mit [more] angefragt hat, ohne
  /// [more] alle Teile. Leer: Es gibt keine, jeder belegt alles.
  Set<String> partsOf(Round round, [Map<dynamic, dynamic>? more]) => const {};

  /// So lange darf eine eigene Bearbeitung unterwegs sein, bevor wieder gilt,
  /// was auf der Tafel steht.
  static const _arrives = Duration(minutes: 1);

  StreamSubscription<Object?>? _signals;
  List<PluginSignal> _inbox = const [];
  Timer? _tick;

  /// Eigene Anfragen, nach Kennung der Runde.
  final _asked = <String, _Asked>{};

  /// Zu eigenen Runden: Treffpunkt, Gruppe, vergebene Plätze je Person und wer
  /// eingeladen wurde.
  final _notes = <String, Map<String, dynamic>>{};
  final _told = <String>{};

  /// Die zuletzt gesendete Fassung eigener Runden. Solange sie unterwegs ist,
  /// kann die Tafel noch die alte zeigen.
  final _sent = <String, _Sent>{};

  /// Titel der Gruppen, solange es sie gibt.
  final _titles = <String, String>{};
  final _learning = <String, StreamSubscription<List<PluginCard>>>{};

  /// Was in einer Kalenderdatei steht, die der Nutzer gespeichert hat, nach
  /// Kennung der Runde.
  final _calendar = <String, Map<String, dynamic>>{};

  /// Geplante Erinnerungen. `null`: aus einem früheren Lauf, Inhalt unbekannt.
  final _planned = <String, (DateTime, String)?>{};

  /// Wann die Runden enden, zu denen hier etwas liegt.
  final _ends = <String, int>{};
  final _people = <String, StreamSubscription<List<PluginMember>>>{};
  final _members = <String, List<PluginMember>>{};
  final _busy = <String>{};

  /// Wer auf den Tafeln mit eigenen Runden ist. Nur diese dürfen anfragen.
  final _readers = <String, Set<String>>{};
  final _reading = <String, StreamSubscription<List<PluginMember>>>{};

  /// Zugesagt, aber noch nicht unter den Mitgliedern der Gruppe.
  final _granted = <String, Set<String>>{};

  /// Was an einer Runde nacheinander geschieht.
  final _turns = <String, Future<void>>{};
  final _sending = <String, Future<void>>{};
  final _retries = <String, Timer>{};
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
          group: switch (json.text('group', 255)) {
            '' => null,
            final id => id,
          },
          seats: json.whole('seats', min: 1, max: Round.maxSeats) ?? 1,
          more: json.child('more'),
        );
      }
    }
    if (await host.read('rounds.own') case final Map<dynamic, dynamic> all) {
      for (final key in all.keys.whereType<String>()) {
        _notes[key] = {...all.child(key).cast<String, dynamic>()};
      }
    }
    if (await host.read('rounds.calendar')
        case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        _calendar[id] = {...all.child(id).cast<String, dynamic>()};
      }
    }
    if (await host.read('rounds.titles') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        _titles[id] = all.text(id, Round.maxTitle);
      }
    }
    if (await host.read('rounds.ends') case final Map<dynamic, dynamic> all) {
      for (final MapEntry(:key, :value) in all.entries) {
        if (key is String && value is int) _ends[key] = value;
      }
    }
    if (await host.read('rounds.planned') case final List<dynamic> all) {
      for (final id in all.whereType<String>()) {
        _planned[id] = null;
      }
    }
    if (await host.read('rounds.told') case final List<dynamic> all) {
      _told.addAll(all.whereType<String>());
    }
    if (!isClosed) {
      _tick = Timer.periodic(
        const Duration(minutes: 10),
        // Auch ohne Neues auf den Tafeln: Erinnerungen hängen an der Uhr.
        (_) => notifyListeners(),
      );
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    for (final timer in _retries.values) {
      timer.cancel();
    }
    unawaited(_signals?.cancel());
    for (final subscription in [
      ..._people.values,
      ..._reading.values,
      ..._learning.values,
    ]) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _save(String key, Object value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));

  void _saveAsked() => _save('rounds.asked', {
    for (final MapEntry(:key, :value) in _asked.entries)
      key: {
        'state': value.state.name,
        'at': value.at,
        'title': value.title,
        'group': ?value.group,
        if (value.seats > 1) 'seats': value.seats,
        if (value.more.isNotEmpty) 'more': value.more,
      },
  });

  void _saveOwn() => _save('rounds.own', _notes);

  // Lesen.

  List<Entry<Round>> get allRounds => entries(roundKind, readRound);

  /// Was noch bevorsteht, das Nächste zuerst.
  List<Entry<Round>> get rounds {
    final now = this.now;
    return [
      for (final round in allRounds)
        if (round.value.isOpen(now)) round,
    ]..sort((a, b) => a.value.next(now).compareTo(b.value.next(now)));
  }

  /// Fremde Runden mit Zusage, bis sie vorbei sind, die nächste zuerst. Sie
  /// bleiben hier, auch wenn keine Anfragen mehr angenommen werden, wenn sie
  /// laufen oder abgesagt sind.
  List<Entry<Round>> get attending {
    final now = this.now;
    return [
      for (final round in allRounds)
        if (!round.isOwn &&
            (round.value.isRegular
                ? round.value.until!.isAfter(now)
                : round.value.overAt(round.value.start).isAfter(now)) &&
            groupOf(round) != null)
          round,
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

  /// Zu welcher Runde eine Gruppe gehört. `null`, solange nicht feststeht, dass
  /// sie angelegt hat, wer die Runde anbietet.
  static String? groupId(PluginChat chat) {
    if (!chat.isGroup || chat.isRequest) return null;
    final key = chat.about.text('about', 40);
    final owner = chat.about.text('owner', 255);
    // Die Angaben schreibt, wer die Gruppe anlegt. Nannte sie jemand anderen
    // als Anbieter, könnte er dessen Treffpunkt in seine Gruppe holen oder
    // Gästen eine fremde Runde vortäuschen.
    if (key.isEmpty || owner.isEmpty || owner != chat.founder) return null;
    return entryId(owner, key);
  }

  List<PluginChat> get groups => [
    for (final chat in chats)
      if (groupId(chat) != null) chat,
  ];

  PluginChat? groupOf(Entry<Round> round) =>
      chats.where((c) => groupId(c) == round.id).firstOrNull;

  bool _isOwnGroup(PluginChat chat) => chat.founder == host.me.id;

  /// Der Titel der Runde, zu der [chat] gehört. `null`: noch nicht bekannt.
  String? titleOf(PluginChat chat) =>
      round(groupId(chat))?.value.title ?? _titles[chat.id];

  /// [titleOf], jetzt und bei jeder Änderung.
  Stream<String?> watchTitle(PluginChat chat) => Stream.multi((out) {
    var last = titleOf(chat);
    out.add(last);
    void check() {
      final title = titleOf(chat);
      if (title != last) out.add(last = title);
    }

    addListener(check);
    out.onCancel = () => removeListener(check);
  });

  /// Ob die eigene Anfrage auf einen freien Platz wartet.
  bool isWaiting(Entry<Round> round) =>
      asked(round) == AskState.sent &&
      round.value.freeIn(partsOf(round.value, ownAsk(round))) <
          _asked[round.id]!.seats;

  /// Eigene Angaben des Plugins in der eigenen Anfrage.
  Map<dynamic, dynamic> ownAsk(Entry<Round> round) =>
      _asked[round.id]?.more ?? const {};

  /// Eigene Zusagen und Angebote, die mit [what] zusammenfallen könnten. Nur
  /// aus diesem Bereich, den Kalender des Geräts liest Simul nicht.
  List<Entry<Round>> clashes(Scheduled what, {String? except}) => [
    for (final other in [...attending, ...mine])
      if (other.id != except &&
          !other.value.cancelled &&
          overlap(other.value, what, now))
        other,
  ];

  /// Offene Anfragen an eigene Runden, die älteste zuerst. Es zählt nur, wer
  /// die Tafel lesen darf.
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
              when _readers[round.boardId]?.contains(signal.from) == true &&
                  seen.add('${signal.from} ${round.key}'))
            Request(
              signal,
              round,
              signal.data.text('note', 300),
              (signal.data.whole('seats', min: 1) ?? 1).clamp(1, maxAsk),
              more: signal.data.child('more'),
            ),
    ];
  }

  /// Ob für [request] gerade Platz ist. Sonst steht sie auf der Warteliste.
  bool hasRoom(Request request) => _fits(request, _current(request.round));

  bool _fits(Request request, Round round) =>
      round.freeIn(partsOf(round, request.more)) >= request.seats;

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
    List<CardImage> images = const [],
  }) async {
    final key = newKey();
    _notes[key] = {'spot': spot, 'note': note};
    _saveOwn();
    await publish(
      boardId,
      roundKind,
      round.toData(),
      text: text,
      images: images,
      key: key,
    );
    return this.round(entryId(host.me.id, key));
  }

  Future<void> change(
    Entry<Round> entry,
    Round round, {
    required String text,
    String? spot,
    String? note,
    List<CardImage>? images,
  }) async {
    final before = _current(entry);
    // Fällt ein Teil weg, etwa die Rückfahrt, zählen die Plätze neu.
    round = partsOf(round).isEmpty
        ? round.copyWith(taken: before.taken)
        : _counted(entry, round);
    await _edit(entry, round, text: text, images: images);
    final own = _notes[entry.key] ??= {};
    if (!round.startsLike(before)) {
      own['was'] = Slot.of(before).toData();
      own['ask'] = _guests(entry).toList();
    }
    if (spot != null) own['spot'] = spot;
    if (note != null) own['note'] = note;
    _saveOwn();
    await _tell(entry, round, isMove: !round.startsLike(before));
  }

  /// Wer bei einer eigenen Runde zugesagt hat.
  Set<String> _guests(Entry<Round> entry) => switch (_members[_ownGroup(
    entry,
  )]) {
    final members? => {
      for (final member in members)
        if (!member.isOwn) member.user.id,
      ...?_granted[entry.key],
    },
    // Die Mitglieder sind noch nicht geladen.
    null => {...?_notes[entry.key]?.child('seats').keys.whereType<String>()},
  };

  /// Merkt vor, was in die Gruppe gehört, bis es dort steht. Gelingt es jetzt
  /// nicht, versucht es [_catchUp] wieder, auch wenn die Runde inzwischen von
  /// der Tafel verschwunden ist.
  Future<void> _tell(
    Entry<Round> entry,
    Round round, {
    bool isMove = false,
  }) async {
    // Kurz nach dem Start sind die Gespräche noch nicht da. Dann holt es
    // [_catchUp] nach.
    final there = _ownGroup(entry);
    final group = there ?? _notes[entry.key]?.text('group', 255) ?? '';
    if (group.isEmpty) return;
    final own = _notes[entry.key] ??= {};
    final meet = Meet.from(
      entry.key,
      round,
      spot: round.cancelled ? '' : spotOf(entry.key),
      note: round.cancelled ? '' : noteOf(entry.key),
      was: Slot.read(own.child('was')),
      ask: own.texts('ask', max: Round.maxSeats * 2, length: 255).toSet(),
      // Eine noch nicht zugestellte Verlegung geht nicht verloren.
      isMove: isMove || own.child('untold').child('meet').flag('move'),
    );
    own['untold'] = {'group': group, 'meet': meet.toDraft(now).data};
    _saveOwn();
    if (there != null) await _deliver(entry.key);
  }

  /// Sendet, was vorgemerkt ist, und wartet auf ein laufendes Senden. Dessen
  /// Echo ruft [_catchUp], und die Gruppe bekäme sonst alles doppelt.
  Future<void> _deliver(String key) {
    final before = _sending[key] ?? Future<void>.value();
    final now = before.catchError((Object _) {}).then((_) => _send(key));
    _sending[key] = now.catchError((Object _) {});
    return now;
  }

  Future<void> _send(String key) async {
    final untold = _notes[key]?['untold'];
    if (untold is! Map) return;
    final meet = Meet.read(untold.child('meet'));
    final group = untold.text('group', 255);
    if (meet != null && group.isNotEmpty) await _post(group, meet);
    // Solange gesendet wurde, kann schon wieder etwas Neueres anstehen.
    if (identical(_notes[key]?['untold'], untold)) {
      _notes[key]!.remove('untold');
      _saveOwn();
    }
  }

  /// Holt nach, was vorhin nicht zu senden war: Absagen an Anfragende und den
  /// Stand in den Gruppen.
  void _catchUp() {
    for (final MapEntry(:key, value: own) in _notes.entries) {
      if (own['untold'] case final Map<dynamic, dynamic> untold
          when chats.any((c) => c.id == untold.text('group', 255))) {
        _attempt('tell $key', () => _inTurn(key, () => _deliver(key)));
      }
    }
    for (final signal in _inbox) {
      final key = signal.data.text('round', 40);
      if (signal.kind != 'ask' || !(_notes[key]?.flag('cancelled') ?? false)) {
        continue;
      }
      _attempt('no ${signal.id}', () => _refuse(signal, key, cancelled: true));
    }
  }

  /// Versucht etwas von selbst und nach einem Fehler in einer Minute wieder.
  void _attempt(String id, Future<void> Function() work) {
    if (!_busy.add(id)) return;
    unawaited(
      work().then((_) => _busy.remove(id)).catchError((Object _) {
        if (isClosed) return false;
        _retries[id] = Timer(const Duration(minutes: 1), () {
          _busy.remove(id);
          _retries.remove(id);
          notifyListeners();
        });
        return false;
      }),
    );
  }

  /// Schreibt den gültigen Stand in die Gruppe. Er wird neu gesendet, nicht
  /// bearbeitet, damit ihn auch lesen kann, wer gerade dazugekommen ist.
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

  /// Sagt ab: Die Runde verschwindet, in der Gruppe steht es, und wer
  /// angefragt hat, bekommt eine Antwort. Was davon jetzt nicht hinausgeht,
  /// wird nachgeholt.
  Future<void> cancel(Entry<Round> entry, {required String text}) async {
    final cancelled = _current(entry).copyWith(cancelled: true);
    await _edit(entry, cancelled, text: text);
    // Was jemand über sich geschrieben hat, braucht nun niemand mehr.
    (_notes[entry.key] ??= {})
      ..['cancelled'] = true
      ..remove('spot')
      ..remove('note')
      ..remove('asks');
    _saveOwn();
    try {
      await _tell(entry, cancelled);
    } on PluginException {
      // Steht in 'untold'.
    }
    // Antwortet auch allen, die angefragt haben.
    notifyListeners();
  }

  /// Nimmt eine eigene Runde von der Tafel. Was noch bevorsteht, wird vorher
  /// abgesagt, sonst stünden die anderen vor der Tür.
  Future<void> discard(Entry<Round> entry, {required String text}) async {
    if (_shown(entry.value)) await cancel(entry, text: text);
    await removeEntry(entry);
  }

  /// Führt [work] aus, sobald nichts anderes mehr an dieser Runde arbeitet.
  /// Zwei Zusagen zugleich gäben sonst denselben Platz zweimal her.
  Future<void> _inTurn(String key, Future<void> Function() work) {
    final before = _turns[key] ?? Future<void>.value();
    final turn = before.catchError((Object _) {}).then((_) => work());
    _turns[key] = turn.catchError((Object _) {});
    return turn;
  }

  Future<void> accept(Request request) =>
      _inTurn(request.round.key, () => _accept(request));

  Future<void> _accept(Request request) async {
    if (isClosed) return;
    final entry = round(request.round.id) ?? request.round;
    final user = request.userId;
    if (_isCancelled(entry.key)) {
      throw const PluginException('Das ist schon abgesagt.');
    }
    if (!_fits(request, _counted(entry, _current(entry), without: user))) {
      throw const PluginException('Es ist nicht mehr genug Platz.');
    }
    final own = _notes[entry.key] ??= {};
    var group = _ownGroup(entry);
    if (group == null) {
      group = await host.createGroup(
        groupName?.call(entry) ?? 'Runde',
        about: aboutRound(entry),
        invite: [user],
      );
      own['group'] = group;
    } else if (!(_members[group]?.any((m) => m.user.id == user) ?? false)) {
      await host.inviteToGroup(group, user);
    }
    own['seats'] = {
      ...(own['seats'] as Map<dynamic, dynamic>? ?? const {}),
      user: request.seats,
    };
    // Bei einer Absage inzwischen braucht die Angaben niemand mehr.
    if (!_isCancelled(entry.key) &&
        (request.more.isNotEmpty || request.note.isNotEmpty)) {
      own['asks'] = {
        ...own.child('asks'),
        user: {'note': request.note, 'more': request.more},
      };
    }
    // Eine Einladung gilt einmal.
    _dropInvitation(entry.key, user);
    (_granted[entry.key] ??= {}).add(user);
    _saveOwn();
    try {
      await host.sendSignal(user, 'yes', {'round': entry.key, 'group': group});
    } on PluginException {
      // Die Einladung steht dann im Postfach und lässt sich dort annehmen.
    }
    await host.forgetSignal(request.signal.id);
    try {
      await _tell(entry, _current(entry));
    } on PluginException {
      // Steht in 'untold'.
    }
    await _count(entry);
  }

  /// Die Gruppe einer eigenen Runde. Eben angelegte stehen noch nicht unter den
  /// Gesprächen.
  String? _ownGroup(Entry<Round> entry) {
    if (groupOf(entry) case final chat?) return chat.id;
    final known = _notes[entry.key]?.text('group', 255) ?? '';
    if (known.isEmpty) return null;
    final fresh = _granted[entry.key]?.isNotEmpty ?? false;
    return fresh || chats.any((c) => c.id == known && !c.isRequest)
        ? known
        : null;
  }

  Future<void> decline(Request request) =>
      _refuse(request.signal, request.round.key);

  Future<void> _refuse(
    PluginSignal ask,
    String key, {
    bool cancelled = false,
  }) async {
    await host.sendSignal(ask.from, 'no', {
      'round': key,
      if (cancelled) 'cancelled': true,
    });
    await host.forgetSignal(ask.id);
  }

  /// Schließt jemanden aus der Gruppe aus. Eine frühere Einladung gilt danach
  /// nicht mehr, sonst wäre die Person mit der nächsten Anfrage wieder dabei.
  Future<void> exclude(Entry<Round> entry, String userId) async {
    final group = _ownGroup(entry);
    if (group == null) return;
    _dropInvitation(entry.key, userId);
    _granted[entry.key]?.remove(userId);
    await host.excludeFromBoard(group, userId);
  }

  /// Ob etwas Regelmäßiges bald von der Tafel verschwindet.
  bool expires(Entry<Round> round) =>
      round.value.isRegular &&
      round.value.until!.difference(now) < const Duration(days: 14);

  /// Stellt etwas Regelmäßiges für die volle Zeit neu ein.
  Future<void> extend(Entry<Round> round) => repost(
    round,
    round.value.copyWith(until: now.add(Round.regularLife)).toData(),
    text: round.card.text,
  );

  /// Lädt jemanden mit passendem Gesuch ein. Fragt er an, ist er dabei.
  Future<void> invite(Entry<Round> round, String userId) async {
    await host.sendSignal(userId, 'invite', {'round': round.key});
    final own = _notes[round.key] ??= {};
    // Wer schon einmal dabei war, ist damit ausdrücklich wieder willkommen.
    if (own['seats'] case final Map<dynamic, dynamic> seats) {
      own['seats'] = {...seats}..remove(userId);
    }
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

  void _dropInvitation(String key, String userId) {
    final own = _notes[key] ??= {};
    own['invited'] = [
      for (final id in own.texts('invited', max: 200, length: 255))
        if (id != userId) id,
    ];
    _saveOwn();
  }

  /// Ob eine Einladung noch gilt: einmal und nur, solange Anfragen offen sind.
  bool _isExpected(Request request) =>
      request.round.value.isOpen(now) &&
      isInvited(request.round, request.userId) &&
      !(_notes[request.round.key]?.child('seats').containsKey(request.userId) ??
          false);

  int seatsOf(String key, String userId) =>
      _notes[key]?.child('seats').whole(userId, min: 1, max: Round.maxSeats) ??
      1;

  /// Was jemand, der dabei ist, in seiner Anfrage geschrieben hat.
  ({String note, Map<dynamic, dynamic> more}) askOf(String key, String userId) {
    final ask = _notes[key]?.child('asks').child(userId) ?? const {};
    return (note: ask.text('note', 300), more: ask.child('more'));
  }

  /// Wer bei einer eigenen Runde zugesagt hat.
  List<PluginUser> guestsOf(Entry<Round> round) => [
    for (final id in _guests(round)) person(id),
  ];

  /// [round] mit den vergebenen Plätzen, [without] nicht mitgezählt.
  Round _counted(Entry<Round> entry, Round round, {String? without}) {
    final group = _ownGroup(entry);
    final members = _members[group];
    var taken = 0;
    final used = <String, int>{};
    if (group != null && members == null) {
      // Nach einem Neustart, bevor die Mitglieder da sind.
      final known = _current(this.round(entry.id) ?? entry);
      taken = known.taken;
      used.addAll(known.used);
    }
    for (final user in {
      for (final member in members ?? const <PluginMember>[])
        if (!member.isOwn) member.user.id,
      ...?_granted[entry.key],
    }) {
      if (user == without) continue;
      final seats = seatsOf(entry.key, user);
      taken += seats;
      for (final part in partsOf(round, askOf(entry.key, user).more)) {
        used[part] = (used[part] ?? 0) + seats;
      }
    }
    final parts = partsOf(round);
    used.removeWhere((part, _) => !parts.contains(part));
    if (parts.isNotEmpty) taken = parts.map((p) => used[p] ?? 0).reduce(min);
    return round.copyWith(taken: taken.clamp(0, Round.maxSeats), used: used);
  }

  /// Eine eigene Runde, wie sie zuletzt gesendet wurde.
  Round _current(Entry<Round> entry) => _onTheWay(entry)?.round ?? entry.value;

  _Sent? _onTheWay(Entry<Round> entry) {
    final sent = _sent[entry.key];
    return sent == null || now.difference(sent.at) > _arrives ? null : sent;
  }

  /// Ob eine eigene Runde abgesagt ist, auch wenn die Tafel es noch nicht
  /// zeigt. Wer sie danach neu sendet, machte sie sonst wieder auf.
  bool _isCancelled(String key) =>
      (_sent[key]?.round.cancelled ?? false) ||
      (_notes[key]?.flag('cancelled') ?? false);

  /// Ändert eine eigene Runde auf der Tafel.
  Future<void> _edit(
    Entry<Round> entry,
    Round round, {
    required String text,
    List<CardImage>? images,
  }) async {
    final last = _onTheWay(entry);
    images ??= last?.images;
    final sent = (round: round, text: text, images: images, at: now);
    _sent[entry.key] = sent;
    try {
      await revise(entry, round.toData(), text: text, images: images);
    } on PluginException {
      if (_sent[entry.key] == sent) {
        last == null ? _sent.remove(entry.key) : _sent[entry.key] = last;
      }
      rethrow;
    }
  }

  /// Führt auf der Tafel nach, wie viele Plätze vergeben sind. Wer die Gruppe
  /// verlässt, macht seinen wieder frei.
  Future<void> _count(Entry<Round> entry) async {
    final current = round(entry.id);
    if (current == null || isClosed || _isCancelled(entry.key)) return;
    final before = _current(current);
    final value = _counted(current, before);
    if (before.taken == value.taken && mapEquals(before.used, value.used)) {
      return;
    }
    try {
      await _edit(
        current,
        value,
        text: _onTheWay(current)?.text ?? current.card.text,
      );
      if (value.isOpen(now)) _tellWaiting(current, before, value);
    } on PluginException {
      // Beim nächsten Wechsel in der Gruppe stimmt es wieder.
    }
  }

  /// Sagt, dass ein Platz frei ist und wer darauf wartet. Wer nachrückt,
  /// entscheidet, wer anbietet.
  void _tellWaiting(Entry<Round> entry, Round before, Round round) {
    final all = requestsFor(entry);
    bool isFreer(Request request) {
      final parts = partsOf(round, request.more);
      return round.freeIn(parts) > before.freeIn(parts);
    }

    final waiting = all.where((r) => !_fits(r, before) && isFreer(r));
    if (waiting.isEmpty) return;
    final names = waiting.map((r) => shortName(person(r.userId))).join(', ');
    host.notify('Ein Platz ist frei: ${round.title}. Es warten: $names');
  }

  // Kalender.

  bool inCalendar(Entry<Round> entry) => _calendar.containsKey(entry.id);

  /// Ob der Treffpunkt in der gespeicherten Kalenderdatei steht.
  bool spotInCalendar(Entry<Round> entry) =>
      _calendar[entry.id]?.text('spot', Meet.maxSpot).isNotEmpty ?? false;

  /// Ob die gespeicherte Kalenderdatei nicht mehr stimmt. [spot] ist der
  /// jetzige Treffpunkt.
  bool calendarIsOld(Entry<Round> entry, {String spot = ''}) =>
      inCalendar(entry) &&
      (_calendar[entry.id]!['state'] != _calendarState(entry) ||
          !_isOff(entry) &&
              spot.isNotEmpty &&
              spotInCalendar(entry) &&
              _calendar[entry.id]!['spot'] != spot);

  bool _isOff(Entry<Round> entry) =>
      entry.value.cancelled || !entry.isOwn && groupOf(entry) == null;

  String _calendarState(Entry<Round> entry) => jsonEncode([
    entry.value.title,
    Slot.of(entry.value).toData(),
    _isOff(entry),
  ]);

  /// Lässt den Termin als Kalenderdatei speichern. Sie nennt Titel und Zeit,
  /// den Treffpunkt nur mit [spot], und niemals Personen oder Kennungen von
  /// Matrix. `false`: abgebrochen.
  Future<bool> saveCalendar(
    Entry<Round> entry, {
    required String fileName,
    String spot = '',
  }) async {
    final old = _calendar[entry.id];
    final uid = switch (old?.text('uid', 40) ?? '') {
      '' => newKey(),
      final known => known,
    };
    final sequence = old == null ? 0 : (old.whole('sequence') ?? 0) + 1;
    final value = entry.value;
    final off = _isOff(entry);
    // In Weltzeit gäbe eine Wiederholung nach der Zeitumstellung die falsche
    // Stunde. Regelmäßiges steht deshalb einzeln darin, bis es ausläuft.
    final starts = {
      if (value.isRegular)
        for (final start in value.between(now, value.until!))
          icsDay(start): start
      else
        '': value.start,
    };
    final events = {
      for (final MapEntry(:key, :value) in (old?.child('starts') ?? {}).entries)
        if (key is String && value is int && !starts.containsKey(key))
          if (DateTime.fromMillisecondsSinceEpoch(value) case final start
              when key.isEmpty || start.isAfter(now))
            key: (start, true),
      for (final MapEntry(:key, :value) in starts.entries) key: (value, off),
    };
    final file = writeIcs('', [
      for (final MapEntry(:key, value: (start, cancelled)) in events.entries)
        IcsDraft(
          uid: key.isEmpty ? uid : '$uid-$key',
          title: value.title,
          start: start,
          end: value.endOf(start),
          place: cancelled ? '' : spot,
          cancelled: cancelled,
          sequence: sequence,
          utc: true,
        ),
    ], now: now);
    if (await host.saveFile(fileName, utf8.encode(file)) == null) return false;
    _calendar[entry.id] = {
      'uid': uid,
      'sequence': sequence,
      'state': _calendarState(entry),
      if (spot.isNotEmpty) 'spot': spot,
      'starts': {
        for (final MapEntry(:key, :value) in starts.entries)
          key: value.millisecondsSinceEpoch,
      },
    };
    _save('rounds.calendar', _calendar);
    notifyListeners();
    return true;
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
    _mark(round.id, AskState.sent, round.value.title, seats: seats, more: more);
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

  void _mark(
    String id,
    AskState state,
    String title, {
    String? group,
    int? seats,
    Map<dynamic, dynamic>? more,
  }) {
    final known = _asked[id];
    _asked[id] = (
      state: state,
      at: now.millisecondsSinceEpoch,
      title: title,
      group: group,
      seats: seats ?? known?.seats ?? 1,
      // Nach einer Absage hat es keinen Zweck mehr.
      more: state == AskState.declined
          ? const {}
          : more ?? known?.more ?? const {},
    );
    _saveAsked();
    notifyListeners();
  }

  // Suchen.

  /// Mit [entry] wird ein Gesuch geändert. Ohne ersetzt es das frühere auf
  /// dieser Tafel, außer bei [manyWishes].
  Future<void> seek(
    String boardId,
    Wish wish, {
    required String text,
    Entry<Wish>? entry,
  }) async {
    final old =
        entry ??
        (manyWishes
            ? null
            : myWishes.where((w) => w.boardId == boardId).firstOrNull);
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
              signal.data.flag('cancelled')
                  ? 'Abgesagt: ${known.title}'
                  : 'Diesmal klappt es nicht: ${known.title}',
            );
          }
          return true;
        }(),
        // Die Zusage nennt die Gruppe. Nur in diese tritt Simul selbst ein.
        'yes' => () {
          final id = entryId(signal.from, key);
          final group = signal.data.text('group', 255);
          if (_asked[id] case final known?
              when known.state == AskState.sent && group.isNotEmpty) {
            _mark(id, AskState.sent, known.title, group: group);
          }
          return true;
        }(),
        'out' => () {
          _granted[key]?.remove(signal.from);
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
    _watchReaders();
    _watchGroups();
    _answerInvited();
    _catchUp();
    _learnTitles();
    _tidy();
    for (final request in requests) {
      if (_isExpected(request)) continue;
      _notify(
        'ask ${request.signal.id}',
        '${shortName(person(request.userId))} '
            '${hasRoom(request) ? 'möchte mitmachen' : 'steht auf der Warteliste'}: '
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
    _remind();
  }

  /// Tritt in die Gruppe ein, die eine Zusage genannt hat. Jede andere
  /// Einladung bleibt eine Anfrage, auch von derselben Person.
  void _join() {
    final expected = {
      for (final MapEntry(:key, :value) in _asked.entries)
        if (value.state == AskState.sent && value.group != null)
          value.group!: (key.split(' ').first, value.title),
    };
    for (final chat in chats) {
      if (!chat.isGroup || !chat.isRequest) continue;
      final (from, title) = expected[chat.id] ?? (null, '');
      if (from == null || chat.peer != from || !_busy.add(chat.id)) continue;
      unawaited(
        host
            .acceptChat(chat.id)
            .then((_) => _notify('in ${chat.id}', 'Du bist dabei: $title'))
            .catchError((Object _) {})
            .whenComplete(() => _busy.remove(chat.id)),
      );
    }
  }

  void _answerInvited() {
    for (final request in requests) {
      if (!_isExpected(request)) continue;
      if (!hasRoom(request)) {
        // Es warten vielleicht schon andere. Wer nachrückt, entscheidet dann
        // wieder, wer anbietet.
        _dropInvitation(request.round.key, request.userId);
        continue;
      }
      _attempt(
        'auto ${request.signal.id}',
        () => _inTurn(request.round.key, () async {
          // Bis dahin kann sich die Runde geändert haben.
          final current = round(request.round.id);
          if (current != null && _current(current).isOpen(now)) {
            await _accept(request);
          }
        }),
      );
    }
  }

  /// Merkt sich, wie die Gruppen heißen. Ist die Runde schon von der Tafel
  /// verschwunden, steht der Titel noch in der Gruppe.
  void _learnTitles() {
    final before = {..._titles};
    if (chats.isNotEmpty) {
      final there = {for (final chat in chats) chat.id};
      _titles.removeWhere((id, _) => !there.contains(id));
    }
    for (final group in groups) {
      if (round(groupId(group)) case final entry?) {
        _titles[group.id] = entry.value.title;
      } else if (!_titles.containsKey(group.id) &&
          !_learning.containsKey(group.id)) {
        _learning[group.id] = host.cards(group.id).listen((cards) {
          final meet = Meet.latest(cards, group.founder)?.$2;
          if (meet == null || _titles[group.id] == meet.title) return;
          _titles[group.id] = meet.title;
          _save('rounds.titles', _titles);
          notifyListeners();
        }, onError: (Object _) {});
        unawaited(host.loadOlder(group.id).catchError((Object _) => true));
      }
    }
    for (final id in _learning.keys.toList()) {
      if (_titles.containsKey(id)) unawaited(_learning.remove(id)?.cancel());
    }
    if (!mapEquals(before, _titles)) _save('rounds.titles', _titles);
  }

  /// Entfernt, was zu einer Runde hier liegt, [keeps] nach ihrem Ende:
  /// Treffpunkt, Hinweise, wer angefragt hat und die Angaben zum Kalender.
  void _tidy() {
    final ids = {
      for (final key in _notes.keys) entryId(host.me.id, key),
      ..._asked.keys,
      ..._calendar.keys,
    };
    final known = {for (final round in allRounds) round.id: round.value};
    final before = {..._ends};
    _ends.removeWhere((id, _) => !ids.contains(id));
    for (final id in ids) {
      final end = switch (known[id]) {
        final round? => round.until ?? round.overAt(round.start),
        // Wann sie zu Ende war, lässt sich nicht mehr feststellen.
        null when !_ends.containsKey(id) => now,
        null => null,
      };
      if (end != null) _ends[id] = end.millisecondsSinceEpoch;
    }
    if (!isLoading) {
      final limit = now.subtract(keeps).millisecondsSinceEpoch;
      final gone = {
        for (final MapEntry(:key, :value) in _ends.entries)
          if (value < limit) key,
      };
      if (clearsMeet) {
        for (final MapEntry(:key, value: own) in _notes.entries) {
          final id = entryId(host.me.id, key);
          final group = own.text('group', 255);
          if (group.isEmpty || own.flag('cleared') || !gone.contains(id)) {
            continue;
          }
          // Wer die Gruppe verlassen hat, kann dort nichts mehr entfernen.
          final left = chats.isNotEmpty && !chats.any((c) => c.id == group);
          if (left) continue;
          // Erst wenn es aus der Gruppe weg ist, vergisst es auch das Gerät.
          gone.remove(id);
          if (chats.any((c) => c.id == group && _isOwnGroup(c))) {
            _attempt('clear $key', () => _clear(group, own));
          }
        }
      }
      if (gone.isNotEmpty) {
        _notes.removeWhere((key, _) => gone.contains(entryId(host.me.id, key)));
        _asked.removeWhere((id, _) => gone.contains(id));
        _calendar.removeWhere((id, _) => gone.contains(id));
        _ends.removeWhere((id, _) => gone.contains(id));
        _saveOwn();
        _saveAsked();
        _save('rounds.calendar', _calendar);
      }
    }
    if (!mapEquals(before, _ends)) _save('rounds.ends', _ends);
  }

  /// Nimmt Treffpunkt und Hinweis aus einer Gruppe, deren Runde vorbei ist.
  Future<void> _clear(String group, Map<String, dynamic> own) async {
    for (final card in await host.cards(group).first) {
      if (!card.isOwn || card.kind != meetKind || card.pending) continue;
      final meet = Meet.of(card);
      if (meet == null || meet.spot.isEmpty && meet.note.isEmpty) continue;
      await _post(group, meet.bare);
      break;
    }
    own['cleared'] = true;
    _saveOwn();
    notifyListeners();
  }

  /// Verfolgt, wer auf Tafeln mit eigenen Runden ist.
  void _watchReaders() {
    final wanted = {
      for (final round in allRounds)
        if (round.isOwn && _shown(round.value)) round.boardId,
    };
    for (final id in _reading.keys.toList()) {
      if (wanted.contains(id)) continue;
      unawaited(_reading.remove(id)?.cancel());
      _readers.remove(id);
    }
    for (final id in wanted) {
      if (_reading.containsKey(id)) continue;
      _reading[id] = host.members(id).listen((members) {
        final readers = {
          for (final member in members)
            if (!member.invited) member.user.id,
        };
        if (setEquals(readers, _readers[id])) return;
        _readers[id] = readers;
        notifyListeners();
      }, onError: (Object _) {});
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
        final entry = round(groupId(chat));
        if (entry == null) return;
        // Ab jetzt sagt die Liste der Mitglieder, ob jemand noch dabei ist.
        final there = members.map((m) => m.user.id).toSet();
        final granted = _granted[entry.key]?..removeAll(there);
        // Wer gegangen ist, hinterlässt nichts.
        final asks = _notes[entry.key]?.child('asks') ?? const {};
        final left = {
          for (final MapEntry(:key, :value) in asks.entries)
            if (there.contains(key) || (granted?.contains(key) ?? false))
              key: value,
        };
        if (left.length < asks.length) {
          _notes[entry.key]!['asks'] = left;
          _saveOwn();
        }
        if (entry.value.isOpen(now)) {
          unawaited(_inTurn(entry.key, () => _count(entry)));
        }
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  /// Plant Erinnerungen für den Abend vorher und eine Stunde vorher. Auf
  /// Telefonen kommen sie auch, wenn Simul zu ist.
  void _remind() {
    final now = this.now;
    final wanted = <String, (DateTime, String)>{};
    // Was schon hätte erscheinen sollen, zeigt Simul selbst noch.
    final current = <String>{};
    for (final group in groups) {
      final entry = round(groupId(group));
      if (entry == null || entry.value.cancelled) continue;
      final value = entry.value;
      final start = value.next(now);
      final (evening, soon) = ('evening ${entry.id}', 'soon ${entry.id}');
      current.addAll([evening, soon]);
      wanted[evening] = (
        DateTime(start.year, start.month, start.day - 1, 18),
        'Morgen um ${showTime(start)}: ${value.title}. '
                '${entry.isOwn ? _lacking(value) : 'Kommst du?'}'
            .trim(),
      );
      wanted[soon] = (
        start.subtract(const Duration(hours: 1)),
        'Um ${showTime(start)}: ${value.title}',
      );
    }
    wanted.removeWhere((_, note) => !note.$1.isAfter(now));
    // Beim Start sind die Tafeln noch leer. Dann nichts absagen.
    final gone = isLoading
        ? const <String>{}
        : _planned.keys.where((id) => !current.contains(id)).toSet();
    for (final id in gone) {
      unawaited(host.cancelReminder(id).catchError((Object _) {}));
    }
    var changed = gone.isNotEmpty;
    _planned.removeWhere((id, _) => gone.contains(id));
    for (final MapEntry(key: id, value: note) in wanted.entries) {
      if (_planned[id] == note) continue;
      changed = changed || !_planned.containsKey(id);
      _planned[id] = note;
      unawaited(host.remind(id, note.$1, note.$2).catchError((Object _) {}));
    }
    if (changed) _save('rounds.planned', _planned.keys.toList());
  }

  static String _lacking(Round round) => switch (round.lacking) {
    0 => '',
    1 => 'Bis zur Mindestzahl fehlt noch eine Person.',
    final n => 'Bis zur Mindestzahl fehlen noch $n Personen.',
  };
}

/// Der Server kann das lesen: nur die zufällige Kennung und wem sie gehört.
Map<String, dynamic> aboutRound(Entry<Round> round) => {
  'about': round.key,
  'owner': round.sender.id,
};
