import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../api.dart';
import '../data.dart';
import '../store.dart';
import '../when.dart';
import 'occasion.dart';

/// Etwas Gemeinsames, das jeder ändern darf, der es darf: Es gilt die jüngste
/// Fassung, egal von wem.
class Shared<T> {
  const Shared(this.card, this.key, this.value, this.stamp);

  final PluginCard card;
  final String key;
  final T value;

  /// Wann es zuletzt geändert wurde.
  final DateTime stamp;

  PluginUser get by => card.sender;
}

/// Ein Tag eines Termins.
class Happening {
  Happening(this.item, this.day);

  final Shared<Occasion> item;
  final DateTime day;

  Occasion get occasion => item.value;
  DateTime get start => occasion.startOn(day);
  DateTime get end => occasion.endOn(day);
  String get title => occasion.titleOn(day);
}

/// Ein fester Kreis, etwa Familie oder Verein: eine Tafel nur für Eingeladene
/// und dazu ein Gruppengespräch. Beides gehört zusammen, wer in den einen Raum
/// eingeladen wird, kommt auch in den anderen.
///
/// Anders als [entries] liefert [shared] Einträge, die alle ändern können. Wer
/// ändert, stellt eine neue Karte mit derselben Kennung ein. Überholte Karten
/// entfernt das Gerät dessen, dem sie gehören.
abstract class CircleStore extends AreaStore {
  CircleStore(super.host);

  String? _chosen;

  /// Erinnert am Abend vorher an Termine.
  bool reminds = true;
  int _seen = 0;
  final _told = <String>{};
  final _members = <String, List<PluginMember>>{};
  final _people = <String, StreamSubscription<List<PluginMember>>>{};
  final _shared = <String, Object>{};
  final _busy = <String>{};

  /// Wann ein gescheitertes Entfernen wieder versucht wird.
  final _again = <String, DateTime>{};
  Timer? _tick;

  // Ein Kreis ist klein und soll sein Gedächtnis behalten.
  @override
  Duration get life => const Duration(days: 365 * 30);
  @override
  int get maxLoads => 400;

  /// Arten, die [shared] verwaltet.
  Set<String> get sharedKinds;

  /// Ob eine Karte dieser Person auf dieser Tafel zählt.
  bool trusts(String boardId, String userId, String kind) => true;

  /// Was eine neue Karte meldet. `null`: nichts. Gerufen wird es für Neues, für
  /// geänderte [facts] und für Gestrichenes (`gone`); was vorher galt, steht
  /// unter `was`.
  String? announce(PluginCard card) => null;

  /// Die Angaben eines Eintrags, deren Änderung sich melden soll. Alles andere
  /// ändert sich still.
  @protected
  Map<String, dynamic> facts(String kind, Map<String, dynamic> data) =>
      kind == occasionKind
      ? {
          for (final name in _occasionFacts)
            if (data.containsKey(name)) name: data[name],
        }
      : const {};

  static const _occasionFacts = [
    'title',
    'day',
    'minutes',
    'last',
    'repeat',
    'place',
    'groups',
  ];

  /// Ein eingetragener, verschobener oder gestrichener Termin in Worten. Was
  /// niemanden mehr betrifft oder nur andere angeht, bleibt still.
  @protected
  String? occasionNews(PluginCard card, {bool all = false}) {
    final old = Occasion.of(card.data.child('was'));
    final next = card.data.flag('gone') ? null : Occasion.of(card.data);
    if (!all &&
        !(next != null && concerns(next)) &&
        !(old != null && concerns(old))) {
      return null;
    }
    bool isOver(Occasion o) =>
        o.repeat == Repeat.none && !o.endOn(o.day).isAfter(now);
    String when(Occasion o) => [
      showDay(o.day, now: now),
      if (o.minutes case final minutes?) showMinutes(minutes),
    ].join(', ');
    final who = shortName(card.sender);
    if (next == null) {
      return old == null || isOver(old)
          ? null
          : '$who hat gestrichen: ${old.title}, ${when(old)}';
    }
    if (isOver(next)) return null;
    if (old == null) {
      return '$who hat eingetragen: ${next.title}, ${when(next)}';
    }
    final changes = [
      if (when(old) != when(next)) '${when(next)} statt ${when(old)}',
      if (old.place != next.place)
        next.place.isEmpty ? 'ohne Ort' : 'Ort: ${next.place}',
    ];
    return '$who hat geändert: ${next.title}, '
        '${changes.isEmpty ? when(next) : changes.join(', ')}';
  }

  /// Eigene Karten, die sich erledigt haben und verschwinden dürfen.
  bool isStale(PluginCard card) => false;

  @override
  @mustCallSuper
  Future<void> restore() async {
    if (await host.read('circle') case final String id) _chosen = id;
    reminds = await host.read('reminds') != false;
    _seen = switch (await host.read('seen')) {
      final int seen => seen,
      _ => now.millisecondsSinceEpoch,
    };
    if (await host.read('told') case final List<dynamic> all) {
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
    for (final subscription in _people.values) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    _shared.clear();
    super.notifyListeners();
  }

  void keep(String key, Object? value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));

  // Der Kreis.

  PluginBoard? get circle => board(_chosen) ?? boards.firstOrNull;

  void choose(String boardId) {
    _chosen = boardId;
    keep('circle', boardId);
    notifyListeners();
  }

  String _chatId(PluginBoard board) => board.data.text('chat', 255);

  /// Das Gespräch des Kreises. `null`: noch nicht beigetreten oder verlassen.
  PluginChat? get chat {
    final id = circle == null ? '' : _chatId(circle!);
    return chats.where((c) => c.id == id && !c.isRequest).firstOrNull;
  }

  List<PluginMember> get members => _members[circle?.id] ?? const [];

  List<PluginMember> membersOf(String boardId) => _members[boardId] ?? const [];

  PluginMember? member(String userId) =>
      members.where((m) => m.user.id == userId).firstOrNull;

  /// Ob das eigene Konto die Aufsicht hat.
  bool get leads => circle?.canModerate ?? false;

  Future<void> found(String name, {String about = ''}) async {
    final chat = await host.createGroup(name, membersInvite: true);
    final board = await host.createBoard(
      name,
      about: about,
      data: {'v': 1, 'chat': chat},
      access: BoardAccess.closed,
    );
    choose(board);
  }

  /// Welches Gespräch dazugehört, lädt Simul nach dem Start erst nach.
  Future<PluginChat?> _loadedChat() async {
    for (var i = 0; i < 50 && chat == null && !isClosed; i++) {
      if (circle?.data.isNotEmpty ?? true) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return chat;
  }

  Future<void> invite(String userId) async {
    final board = circle!;
    await host.inviteToBoard(board.id, userId);
    if (await _loadedChat() case final chat?) {
      await host.inviteToGroup(chat.id, userId);
    }
  }

  Future<void> exclude(String userId) async {
    await host.excludeFromBoard(circle!.id, userId);
    if (await _loadedChat() case final chat?) {
      await host.excludeFromBoard(chat.id, userId);
    }
  }

  Future<void> setLead(String userId, bool leads) async {
    if (!leads) await _adopt(userId);
    await host.setModerator(circle!.id, userId, leads);
    if (await _loadedChat() case final chat?) {
      await host.setModerator(chat.id, userId, leads);
    }
  }

  /// Einträge von jemandem ohne Aufsicht zählen vielleicht nicht mehr. Damit
  /// nichts verloren geht, übernimmt sie, wer die Aufsicht nimmt.
  Future<void> _adopt(String userId) async {
    for (final kind in sharedKinds) {
      for (final card in _winners(kind).values.toList()) {
        if (card.sender.id != userId || card.data.flag('gone')) continue;
        await host.post(
          card.roomId,
          CardDraft(
            kind: kind,
            data: {
              ...card.data,
              'stamp': _nextStamp(card),
              // Nur übernommen, nichts Neues.
              'since': card.at.millisecondsSinceEpoch,
            },
            text: card.text,
            images: card.images,
          ),
        );
      }
    }
  }

  Future<void> leave() async {
    final (board, chat) = (circle!, await _loadedChat());
    if (chat != null) await host.leaveChat(chat.id);
    await host.leaveBoard(board.id);
  }

  // Gemeinsame Einträge.

  static DateTime _stamp(PluginCard card) {
    final said = card.data.time('stamp');
    return said == null || said.isAfter(card.at) ? card.at : said;
  }

  /// Bei gleicher Zeit entscheidet die Kennung, damit alle dasselbe sehen.
  static int _order(PluginCard a, PluginCard b) {
    final byTime = _stamp(a).compareTo(_stamp(b));
    if (byTime != 0) return byTime;
    final byArrival = a.at.compareTo(b.at);
    return byArrival != 0 ? byArrival : a.id.compareTo(b.id);
  }

  int _nextStamp(PluginCard? old) => max(
    now.millisecondsSinceEpoch,
    old == null ? 0 : _stamp(old).millisecondsSinceEpoch + 1,
  );

  /// Je Kennung die gültige Karte, auch gelöschte.
  Map<String, PluginCard> _winners(String kind, [String? boardId]) {
    final id = boardId ?? circle?.id;
    final newest = <String, PluginCard>{};
    for (final card in cards) {
      if (card.roomId != id || card.kind != kind) continue;
      if (!trusts(card.roomId, card.sender.id, kind)) continue;
      final key = card.data.text('key', 40);
      if (key.isEmpty) continue;
      final known = newest[key];
      if (known == null || _order(known, card) < 0) newest[key] = card;
    }
    return newest;
  }

  /// Alle gültigen Einträge der Art [kind], das zuletzt Geänderte zuerst.
  List<Shared<T>> shared<T extends Object>(
    String kind,
    T? Function(PluginCard card) parse,
  ) {
    assert(sharedKinds.contains(kind));
    return (_shared[kind] ??= [
          for (final MapEntry(:key, value: card) in _winners(kind).entries)
            if (!card.data.flag('gone'))
              if (parse(card) case final value?)
                Shared<T>(card, key, value, _stamp(card)),
        ]..sort((a, b) => b.stamp.compareTo(a.stamp)))
        as List<Shared<T>>;
  }

  /// Legt etwas an oder ersetzt, was unter [key] steht, und liefert die Kennung.
  Future<String> put(
    String kind,
    Map<String, dynamic> data, {
    required String text,
    String? key,
    List<CardImage> images = const [],
  }) async {
    assert(sharedKinds.contains(kind));
    final board = circle!;
    final id = key ?? newKey();
    final old = _winners(kind)[id];
    final stamp = _nextStamp(old);
    // Eigene ältere Fassungen räumt [_tidy] weg, sobald diese angekommen ist.
    await host.post(
      board.id,
      CardDraft(
        kind: kind,
        data: {
          'v': 1,
          ...data,
          'key': id,
          'stamp': stamp,
          ..._news(kind, old?.data, data, stamp),
        },
        text: text,
        images: images,
      ),
    );
    return id;
  }

  /// Seit wann die [facts] so sind und was davor galt. Wer später nur eine Notiz
  /// ändert, reicht beides weiter: Vielleicht hat jemand das Neue noch nicht
  /// gesehen.
  Map<String, dynamic> _news(
    String kind,
    Map<String, dynamic>? old,
    Map<String, dynamic> data,
    int stamp,
  ) {
    final gone = data['gone'] == true;
    if (old == null || old.flag('gone')) return {if (!gone) 'news': stamp};
    final was = facts(kind, old);
    if (gone || jsonEncode(was) != jsonEncode(facts(kind, data))) {
      return {'news': stamp, if (was.isNotEmpty) 'was': was};
    }
    return {
      for (final name in const ['news', 'was'])
        if (old.containsKey(name)) name: old[name],
    };
  }

  /// Entfernt einen Eintrag für alle, auch einen fremden. Der Vermerk wirkt
  /// sofort und geht auch ohne Netz hinaus, den Inhalt entfernt danach [_tidy].
  Future<void> drop(Shared<Object> item) => put(
    item.card.kind,
    const {'gone': true},
    text: 'Entfernt',
    key: item.key,
  );

  Future<void> _remove(PluginCard card) async {
    final wait = _again[card.id];
    if (wait != null && now.isBefore(wait) || !_busy.add(card.id)) return;
    try {
      await host.remove(card.roomId, card.id);
    } on PluginException {
      _busy.remove(card.id);
      _again[card.id] = now.add(const Duration(minutes: 5));
    }
  }

  @override
  bool keepsAlive(PluginCard card) {
    if (card.kind == answerKind) {
      final answer = Answer.of(card);
      return answer != null && !answer.day.isBefore(dayOf(now));
    }
    if (!sharedKinds.contains(card.kind) || isStale(card)) return false;
    return _winners(card.kind, card.roomId)[card.data.text('key', 40)]?.id ==
        card.id;
  }

  // Kalender.

  List<Shared<Occasion>> get occasions =>
      shared(occasionKind, (card) => Occasion.of(card.data));

  Shared<Occasion>? occasion(String key) =>
      occasions.where((o) => o.key == key).firstOrNull;

  /// Alles zwischen zwei Tagen, das Früheste zuerst. Ganztägiges steht vorn.
  List<Happening> between(DateTime from, DateTime to) => [
    for (final item in occasions)
      for (final day in item.value.days(from, to)) Happening(item, day),
  ]..sort((a, b) => a.start.compareTo(b.start));

  /// Was an [day] stattfindet oder andauert.
  List<Happening> on(DateTime day) => between(day, day);

  Future<String> save(Occasion occasion, {String? key}) =>
      put(occasionKind, occasion.toData(), text: occasion.asText, key: key);

  /// Die Antworten für einen Tag, je Person die jüngste.
  List<Entry<Answer>> answers(String key, DateTime day) {
    final seen = <String>{};
    return [
      for (final answer in entries(answerKind, Answer.of))
        if (answer.value.to == key &&
            dayOf(answer.value.day) == dayOf(day) &&
            answer.boardId == circle?.id &&
            seen.add(answer.sender.id))
          answer,
    ];
  }

  Entry<Answer>? myAnswer(String key, DateTime day) =>
      answers(key, day).where((a) => a.isOwn).firstOrNull;

  Future<void> answer(Occasion occasion, Answer answer) async {
    final text =
        '${answer.reply.label}: ${occasion.title}, ${showDay(answer.day)}';
    final old = myAnswer(answer.to, answer.day);
    if (old != null) {
      await revise(old, answer.toData(), text: text);
      return;
    }
    await publish(
      circle!.id,
      answerKind,
      answer.toData(),
      text: text,
      key: Answer.keyOf(answer.to, answer.day),
    );
  }

  Future<void> setReminds(bool value) {
    reminds = value;
    notifyListeners();
    return host.write('reminds', value);
  }

  // Von selbst.

  /// Meldet [text], je [id] nur einmal, auch über einen Neustart hinweg.

  @protected
  void tellOnce(String id, String text) {
    if (!_told.add(id)) return;
    keep('told', _told.skip(max(0, _told.length - 300)).toList());
    host.notify(text);
  }

  /// Ob ein Termin die eigene Person angeht.
  bool concerns(Occasion occasion) => true;

  @override
  void changed() {
    if (!restored || !ready) return;
    _watchPeople();
    _joinChats();
    _tidy();
    _tell();
    if (reminds && now.hour >= 17) {
      for (final next in on(addDays(dayOf(now), 1))) {
        if (dayOf(next.day) != addDays(dayOf(now), 1)) continue;
        if (!concerns(next.occasion)) continue;
        final time = next.occasion.minutes == null
            ? 'Morgen'
            : 'Morgen, ${showTime(next.start)} Uhr';
        tellOnce(
          'soon ${Answer.keyOf(next.item.key, next.day)}',
          '$time: ${next.title}',
        );
      }
    }
  }

  void _watchPeople() {
    final ids = {for (final board in boards) board.id};
    for (final id in _people.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_people.remove(id)?.cancel());
      _members.remove(id);
    }
    for (final id in ids) {
      _people[id] ??= host.members(id).listen((members) {
        _members[id] = members;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  /// Wer der Tafel beigetreten ist, will auch in ihr Gespräch.
  void _joinChats() {
    final wanted = {for (final board in boards) _chatId(board)};
    for (final chat in chats) {
      if (!chat.isRequest || !chat.isGroup || !wanted.contains(chat.id)) {
        continue;
      }
      if (!_busy.add('join ${chat.id}')) continue;
      unawaited(
        host
            .acceptChat(chat.id)
            .catchError((Object _) {})
            .whenComplete(() => _busy.remove('join ${chat.id}')),
      );
    }
  }

  /// Entfernt eigene Karten, die überholt sind oder sich erledigt haben. Mit
  /// Aufsicht auch fremde, die jemand gestrichen hat.
  void _tidy() {
    final winners = <(String, String), Map<String, PluginCard>>{};
    for (final card in cards.toList()) {
      if (card.pending || !card.isOwn && !moderates(card.roomId)) continue;
      if (card.kind == answerKind) {
        if (!card.isOwn) continue;
        final day = Answer.of(card)?.day;
        if (day != null && daysBetween(day, now) > 60) {
          unawaited(_remove(card));
        }
        continue;
      }
      if (!sharedKinds.contains(card.kind)) continue;
      final valid = (winners[(card.kind, card.roomId)] ??= _winners(
        card.kind,
        card.roomId,
      ))[card.data.text('key', 40)];
      // Was noch nicht beim Server ist, ersetzt für die anderen nichts.
      if (valid == null || valid.pending) continue;
      if (!card.isOwn && (valid.id == card.id || !valid.data.flag('gone'))) {
        continue;
      }
      final forgotten =
          card.data.flag('gone') &&
          !isLoading &&
          !hasOlder &&
          now.difference(card.at) > const Duration(days: 60);
      if (valid.id != card.id || forgotten || isStale(card)) {
        unawaited(_remove(card));
      }
    }
  }

  /// Wofür eine Karte sich melden darf, einmal je Neuigkeit. `null`: Sie bringt
  /// nichts Neues.
  String? _newsOf(PluginCard card, String key) {
    final data = card.data;
    // Für neue Mitglieder erneuert Simul Älteres und vermerkt, seit wann es das
    // gibt.
    final renewed = sharedKinds.contains(card.kind)
        ? data.containsKey('since')
        : card.at.difference(_stamp(card)) > const Duration(minutes: 10);
    if (data.time('news') case final news?) {
      final first = !renewed && data['news'] == data['stamp'];
      final unseen = news.millisecondsSinceEpoch > _seen;
      return first || unseen ? 'new $key ${data['news']}' : null;
    }
    return renewed || data.flag('gone') ? null : 'new $key';
  }

  void _tell() {
    var latest = _seen;
    for (final card in cards) {
      final at = card.at.millisecondsSinceEpoch;
      if (at <= _seen) continue;
      latest = max(latest, at);
      if (card.isOwn || !trusts(card.roomId, card.sender.id, card.kind)) {
        continue;
      }
      final key = '${card.kind} ${card.data.text('key', 40)}';
      final id = _newsOf(card, key);
      if (id == null) continue;
      if (announce(card) case final text?) tellOnce(id, text);
    }
    if (latest == _seen) return;
    _seen = latest;
    keep('seen', latest);
  }
}
