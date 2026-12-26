import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../api.dart';
import '../data.dart';
import '../store.dart';
import '../when.dart';
import 'occasion.dart';

/// Hält fest, in welcher Reihenfolge Zusagen Plätze bekommen.
const lineKind = 'line';

/// Bittet um fehlende Antworten.
const nudgeKind = 'nudge';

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
  Happening(Shared<Occasion> this.item, this.day)
    : key = item.key,
      occasion = item.value,
      source = null;

  /// Aus einem eingebundenen fremden Kalender, hier nur zu lesen. [source] nennt
  /// ihn.
  Happening.foreign(this.key, this.occasion, this.day, {required this.source})
    : item = null;

  final String key;

  /// `null` bei Fremdem.
  final Shared<Occasion>? item;
  final Occasion occasion;
  final DateTime day;
  final String? source;

  /// Der Grund, wenn es ausfällt, notfalls leer.
  String? get off => occasion.offOn(day);
  DateTime get start => occasion.startOn(day);
  DateTime get end => occasion.endOn(day);
  String get title => occasion.titleOn(day);
}

/// Jemand, um dessen Antwort gebeten wird: ein Mitglied oder, mit [who], jemand
/// ohne eigenes Konto, für den es antwortet.
class Askee {
  const Askee(this.userId, this.name, [this.who = '']);

  final String userId;
  final String who;
  final String name;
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

  /// Dieser Kreis gilt gerade statt des gewählten, siehe [_inEach].
  String? _viewed;

  /// Erinnert an Termine.
  bool reminds = true;

  /// Was der Host zu melden vorgemerkt hat, siehe [_plan].
  final _planned = <String, (DateTime, String)?>{};
  int _seen = 0;

  /// Was älter ist als der Bereich auf diesem Gerät, meldet sich nicht.
  int _from = 0;

  /// So spät darf eine Karte nach einer jüngeren eintreffen und sich noch
  /// melden, etwa von einem anderen Server.
  static const _late = 10 * 60 * 1000;
  final _told = <String>{};
  final _members = <String, List<PluginMember>>{};
  final _people = <String, StreamSubscription<List<PluginMember>>>{};
  final _shared = <String, Object>{};
  final _busy = <String>{};
  final _won = <(String, String), Map<String, PluginCard>>{};

  /// Fremde Karten, die auf diesem Gerät schon gegolten haben. Nur sie darf die
  /// Aufsicht übernehmen, wenn ihr Absender keine mehr hat.
  final _valid = <String>{};

  /// Neue Karten von jemandem, der (noch) nichts zu sagen hat.
  final _held = <String>{};

  /// Termine, bei denen man auf der Warteliste steht.
  final _waits = <String>{};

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

  /// Arten, von denen jeder nur eigene hat und je Kennung nur die jüngste gilt.
  Set<String> get ownKinds => const {answerKind};

  /// Ob Karten dieser Person auf dieser Tafel zählen.
  bool trusts(String boardId, String userId, String kind) => true;

  /// Ob diese eine Karte zählt. [rivals] sind alle Karten mit derselben Kennung,
  /// auch sie selbst.
  @protected
  bool counts(PluginCard card, List<PluginCard> rivals) =>
      trusts(card.roomId, card.sender.id, card.kind);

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
      : kind == nudgeKind
      ? {'at': data['at']}
      : const {};

  static const _occasionFacts = [
    'title',
    'day',
    'minutes',
    'last',
    'repeat',
    'weekdays',
    'place',
    'groups',
    'off',
  ];

  /// Was vor einer Karte galt, soweit man ihrem Absender das glaubt. Danach
  /// richtet sich, wer von einer Änderung erfährt.
  @protected
  Map<dynamic, dynamic> before(PluginCard card) => card.data.child('was');

  /// Wie eine Meldung einen Termin nennt. Sie steht vielleicht auf einem
  /// gesperrten Bildschirm. `null`: Titel und Ort bleiben ungenannt.
  @protected
  String? spoken(Occasion occasion, DateTime day) => occasion.titleOn(day);

  String _spoken(Occasion occasion, [DateTime? day]) =>
      spoken(occasion, day ?? occasion.day) ?? 'Termin';

  /// Ein eingetragener, verschobener oder gestrichener Termin in Worten. Was
  /// niemanden mehr betrifft oder nur andere angeht, bleibt still.
  @protected
  String? occasionNews(PluginCard card, {bool all = false}) {
    final old = Occasion.of(before(card));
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
          : '$who hat gestrichen: ${_spoken(old)}, ${when(old)}';
    }
    if (isOver(next)) return null;
    if (old == null) {
      return next.moved
          ? '$who hat geändert: ${_spoken(next)}, jetzt ${when(next)}'
          : '$who hat eingetragen: ${_spoken(next)}, ${when(next)}';
    }
    final hidden = spoken(next, next.day) == null;
    final today = dayCode(now);
    for (final (from, to, text) in [
      (next, old, 'Fällt aus'),
      (old, next, 'Findet doch statt'),
    ]) {
      for (final MapEntry(key: code, value: reason) in from.off.entries) {
        if (to.off.containsKey(code) || code.compareTo(today) < 0) continue;
        return '$text: ${_spoken(next)}, '
            '${showDay(dayFromCode(code)!, now: now)}'
            '${reason.isEmpty || from == old || hidden ? '' : ' ($reason)'}';
      }
    }
    final changes = [
      if (when(old) != when(next)) '${when(next)} statt ${when(old)}',
      if (old.place != next.place)
        next.place.isEmpty
            ? 'ohne Ort'
            : hidden
            ? 'anderer Ort'
            : 'Ort: ${next.place}',
      if (old.repeatText != next.repeatText) next.repeatText,
    ];
    return '$who hat geändert: ${_spoken(next)}, '
        '${changes.isEmpty ? when(next) : changes.join(', ')}';
  }

  /// Eigene Karten, die sich erledigt haben und verschwinden dürfen.
  bool isStale(PluginCard card) => false;

  @override
  @mustCallSuper
  Future<void> restore() async {
    if (await readKept('circle') case final String id) _chosen = id;
    reminds = await readKept('reminds') != false;
    _seen = switch (await readKept('seen')) {
      final int seen => seen,
      _ => now.millisecondsSinceEpoch,
    };
    _from = switch (await readKept('from')) {
      final int from => from,
      _ => _seen,
    };
    keep('from', _from);
    if (await readKept('told') case final List<dynamic> all) {
      _told.addAll(all.whereType<String>());
    }
    if (await readKept('valid') case final List<dynamic> all) {
      _valid.addAll(all.whereType<String>());
    }
    if (await readKept('waits') case final List<dynamic> all) {
      _waits.addAll(all.whereType<String>());
    }
    if (await readKept('planned') case final List<dynamic> all) {
      for (final id in all.whereType<String>()) {
        _planned[id] = null;
      }
    }
    if (!isClosed) {
      _tick = Timer.periodic(const Duration(minutes: 1), (timer) {
        // Vergangenes verschwindet auch, wenn sich sonst nichts ändert.
        if (timer.tick % 10 == 0) notifyListeners();
        _remind();
      });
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

  /// Vergisst, was aus den Karten berechnet ist.
  @protected
  @mustCallSuper
  void forget() {
    _shared.clear();
    _won.clear();
  }

  @override
  void notifyListeners() {
    forget();
    super.notifyListeners();
  }

  /// Führt [action] für jeden Kreis aus, als wäre er gewählt.
  void _inEach(void Function() action) {
    final all = boards;
    if (all.length < 2) {
      if (all.isNotEmpty) action();
      return;
    }
    try {
      for (final board in all) {
        _viewed = board.id;
        forget();
        action();
      }
    } finally {
      _viewed = null;
      forget();
    }
  }

  void keep(String key, Object? value) =>
      unawaited(writeKept(key, value).catchError((Object _) {}));

  // Der Kreis.

  PluginBoard? get circle =>
      board(_viewed) ?? board(_chosen) ?? boards.firstOrNull;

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
    final chat = await host.createGroup(name);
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

  /// Wer ausgeschlossen war, kommt nur mit [pardon] zurück, siehe
  /// [PluginHost.inviteToBoard].
  Future<void> invite(String userId, {bool pardon = false}) async {
    await host.inviteToBoard(circle!.id, userId, pardon: pardon);
    if (await _loadedChat() case final chat?) {
      // Im Gespräch gilt dieselbe Entscheidung wie auf der Tafel.
      await host.inviteToBoard(chat.id, userId, pardon: true);
    }
  }

  Future<void> exclude(String userId) async {
    // Was jemand eingetragen hat, geht nicht mit ihm.
    await _adopt(userId);
    await host.excludeFromBoard(circle!.id, userId);
    if (await _loadedChat() case final chat?) {
      await host.excludeFromBoard(chat.id, userId);
    }
  }

  Future<void> setLead(String userId, bool leads) async {
    await (leads ? discard(userId) : _adopt(userId));
    await host.setModerator(circle!.id, userId, leads);
    if (await _loadedChat() case final chat?) {
      await host.setModerator(chat.id, userId, leads);
    }
  }

  /// Was jemand eingestellt hat, ohne dass es gilt.
  List<PluginCard> rejected(String userId) {
    final rivals = <(String, String), List<PluginCard>>{};
    for (final card in cards) {
      if (card.roomId != circle!.id || !sharedKinds.contains(card.kind)) {
        continue;
      }
      final key = card.data.text('key', keyLength);
      (rivals[(card.kind, key)] ??= []).add(card);
    }
    return [
      for (final all in rivals.values)
        for (final card in all)
          if (card.sender.id == userId && !counts(card, all)) card,
    ];
  }

  /// Entfernt, was von jemandem nicht gilt. Bekäme die Person danach die
  /// Aufsicht, gälte es sonst rückwirkend.
  @protected
  Future<void> discard(String userId) async {
    for (final card in rejected(userId)) {
      await host.remove(card.roomId, card.id);
    }
  }

  /// Einträge von jemandem ohne Aufsicht zählen vielleicht nicht mehr. Damit
  /// nichts verloren geht, übernimmt sie, wer die Aufsicht nimmt.
  Future<void> _adopt(String userId) async {
    for (final kind in sharedKinds) {
      for (final card in winners(kind).values.toList()) {
        if (card.sender.id != userId || card.data.flag('gone')) continue;
        await _take(card);
      }
    }
  }

  /// Stellt eine fremde Karte unter eigenem Namen neu ein.
  Future<void> _take(PluginCard card) => host.post(
    card.roomId,
    CardDraft(
      kind: card.kind,
      data: {
        ...card.data,
        // Unter eigenem Namen gälte sonst, was dem Absender niemand glaubt.
        if (card.data.containsKey('was')) 'was': before(card),
        'stamp': _nextStamp(card),
        // Nur übernommen, nichts Neues.
        'since': card.at.millisecondsSinceEpoch,
      },
      text: card.text,
      images: card.images,
    ),
  );

  /// Hat jemand die Aufsicht verloren oder ist gegangen, gelten seine Einträge
  /// nicht mehr. Wer die Aufsicht noch hat, übernimmt sie, aber nur, was dieses
  /// Gerät schon als gültig kannte: Was jemand danach einstellt, zählt nicht.
  void _rescue() {
    final own = {
      for (final board in boards)
        if (board.canModerate) board.id,
    };
    final lost = <(String, String, String), PluginCard>{};
    final seen = <String>{};
    for (final card in cards) {
      if (card.isOwn || card.pending || !sharedKinds.contains(card.kind)) {
        continue;
      }
      final key = card.data.text('key', keyLength);
      final winner = winners(card.kind, card.roomId)[key];
      if (winner?.id == card.id) {
        seen.add(card.id);
      } else if (own.contains(card.roomId) &&
          _valid.contains(card.id) &&
          !card.data.flag('gone') &&
          (winner == null || _order(winner, card) < 0)) {
        final place = (card.roomId, card.kind, key);
        final known = lost[place];
        if (known == null || _order(known, card) < 0) lost[place] = card;
        seen.add(card.id);
      }
    }
    for (final card in lost.values) {
      if (!_busy.add('take ${card.id}')) continue;
      unawaited(
        _take(card).catchError((Object _) {
          _busy.remove('take ${card.id}');
        }),
      );
    }
    if (setEquals(seen, _valid)) return;
    _valid
      ..clear()
      ..addAll(seen);
    keep('valid', seen.toList());
  }

  Future<void> leave() async {
    final others = members.where((m) => !m.isOwn && !m.invited);
    if (leads && others.isNotEmpty && !others.any((m) => m.moderates)) {
      throw const PluginException(
        'Gib vorher jemand anderem die Aufsicht, sonst kann niemand mehr '
        'einladen oder etwas ändern.',
      );
    }
    final (board, chat) = (circle!, await _loadedChat());
    if (leads) {
      // Sonst könnte danach niemand mehr die Aufsicht vergeben.
      for (final heir in others.where((m) => m.moderates)) {
        for (final id in [board.id, ?chat?.id]) {
          try {
            await host.setModerator(id, heir.user.id, true, canPassOn: true);
          } on PluginException {
            // Wer sie selbst nicht vergeben darf, hinterlässt auch keine Lücke.
          }
        }
      }
    }
    if (chat != null) await host.leaveChat(chat.id);
    await host.leaveBoard(board.id);
  }

  // Gemeinsame Einträge.

  /// Hier ändert Simul nur mit neuen Karten. Eine bearbeitete behält Kennung
  /// und Zeitpunkt: Damit ließe sich etwas unterschieben, das als längst gültig
  /// durchginge, oder eine Zusage vordatieren.
  @override
  Iterable<PluginCard> get cards => super.cards.where((card) => !card.edited);

  static DateTime _stamp(PluginCard card) {
    final said = card.data.time('stamp');
    return said == null || said.isAfter(card.at) ? card.at : said;
  }

  /// Die jüngste von mehreren Fassungen.
  @protected
  PluginCard? newest(Iterable<PluginCard> all) =>
      all.isEmpty ? null : all.reduce((a, b) => _order(a, b) < 0 ? b : a);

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
  @protected
  Map<String, PluginCard> winners(String kind, [String? boardId]) {
    final id = boardId ?? circle?.id ?? '';
    return _won[(id, kind)] ??= _winners(kind, id);
  }

  Map<String, PluginCard> _winners(String kind, String boardId) {
    final rivals = <String, List<PluginCard>>{};
    for (final card in cards) {
      if (card.roomId != boardId || card.kind != kind) continue;
      final key = card.data.text('key', keyLength);
      if (key.isNotEmpty) (rivals[key] ??= []).add(card);
    }
    final newest = <String, PluginCard>{};
    for (final MapEntry(:key, value: all) in rivals.entries) {
      for (final card in all) {
        if (!counts(card, all)) continue;
        final known = newest[key];
        if (known == null || _order(known, card) < 0) newest[key] = card;
      }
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
          for (final MapEntry(:key, value: card) in winners(kind).entries)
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
    bool quiet = false,
  }) async {
    assert(sharedKinds.contains(kind));
    final board = circle!;
    final id = key ?? newKey();
    final old = winners(kind)[id];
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
          if (quiet) 'since': stamp else ..._news(kind, old?.data, data, stamp),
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
    final was = {...facts(kind, old)};
    if (gone || jsonEncode(was) != jsonEncode(facts(kind, data))) {
      // Was gestrichen ist, soll nicht mehr verraten als die Meldung braucht.
      if (gone) was.removeWhere((name, _) => !_goneFacts.contains(name));
      return {'news': stamp, if (was.isNotEmpty) 'was': was};
    }
    if (_isOldNews(old, DateTime.fromMillisecondsSinceEpoch(stamp))) {
      return const {};
    }
    return {
      for (final name in const ['news', 'was'])
        if (old.containsKey(name)) name: old[name],
    };
  }

  static const _goneFacts = {'title', 'day', 'minutes', 'repeat', 'groups'};

  /// So lange steht in einer Karte, was vorher galt.
  static const _newsLife = Duration(days: 7);

  static bool _isOldNews(Map<dynamic, dynamic> data, DateTime now) =>
      switch (data.time('news')) {
        final news? => now.difference(news) > _newsLife,
        null => false,
      };

  /// Stellt eine eigene Karte ohne das neu ein, was vorher galt. Wer bis dahin
  /// nichts davon mitbekommen hat, sieht nur noch, was jetzt gilt.
  void _dropWas(PluginCard card) {
    if (!_busy.add('was ${card.id}')) return;
    unawaited(
      host
          .post(
            card.roomId,
            CardDraft(
              kind: card.kind,
              data: {
                for (final MapEntry(:key, :value) in card.data.entries)
                  if (key != 'was' && key != 'news') key: value,
                'since': card.at.millisecondsSinceEpoch,
              },
              text: card.text,
              images: card.images,
            ),
          )
          .catchError((Object _) {
            _busy.remove('was ${card.id}');
          }),
    );
  }

  /// Entfernt einen Eintrag für alle, auch einen fremden. Der Vermerk wirkt
  /// sofort und geht auch ohne Netz hinaus, den Inhalt entfernt danach [_tidy].
  Future<void> drop(Shared<Object> item) => put(
    item.card.kind,
    {
      'gone': true,
      // Wer nur eine Gruppe leitet, darf auch nur dort etwas entfernen.
      'groups': ?item.card.data['groups'],
    },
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
    if (!sharedKinds.contains(card.kind) || isStale(card) || _isPast(card)) {
      return false;
    }
    return winners(
          card.kind,
          card.roomId,
        )[card.data.text('key', keyLength)]?.id ==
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
    ...foreign(from, to),
  ]..sort((a, b) => a.start.compareTo(b.start));

  /// Termine aus eingebundenen fremden Kalendern, nur zu lesen.
  Iterable<Happening> foreign(DateTime from, DateTime to) => const [];

  /// Was an [day] stattfindet oder andauert.
  List<Happening> on(DateTime day) => between(day, day);

  /// Eine Seite des Bereichs ist gerade aufgegangen.
  void opened() {}

  /// Mit [quiet] bekommen die anderen keine Meldung, etwa wenn viele auf einmal
  /// dazukommen.
  Future<String> save(Occasion occasion, {String? key, bool quiet = false}) =>
      put(
        occasionKind,
        occasion.toData(),
        text: occasion.asText,
        key: key ?? keyFor(occasion.groups),
        quiet: quiet,
      );

  /// Die Kennung für etwas Neues, das für [groups] gilt.
  @protected
  String keyFor(List<String> groups) => newKey();

  /// Ob das eigene Konto diesen Termin ändern darf.
  bool mayEdit(Shared<Occasion> item) =>
      trusts(circle!.id, host.me.id, occasionKind);

  /// Ändert nur einen Tag einer Reihe: Er wird ein eigener Termin.
  Future<String> saveDay(
    Shared<Occasion> series,
    DateTime day,
    Occasion occasion,
  ) async {
    // Erst das Neue, damit bei einem Fehler nichts fehlt.
    final key = await save(occasion);
    await save(
      series.value.copyWith(skipped: {...series.value.skipped, dayCode(day)}),
      key: series.key,
    );
    return key;
  }

  /// Lässt einen Tag ausfallen oder mit [reason] `null` doch stattfinden.
  Future<void> setOff(Shared<Occasion> item, DateTime day, String? reason) {
    final off = {...item.value.off}..remove(dayCode(day));
    if (reason != null) off[dayCode(day)] = reason;
    return save(item.value.copyWith(off: off), key: item.key);
  }

  // Antworten.

  /// Wer in der Reihe steht. Wo mehrere für dieselbe Person antworten dürfen,
  /// zählt sie nur einmal.
  String idOf(String userId, String who) =>
      who.isEmpty ? userId : '$userId $who';

  String askeeId(Askee askee) => idOf(askee.userId, askee.who);

  /// Um wessen Antwort ein Termin bittet.
  List<Askee> expected(Occasion occasion) => [
    for (final member in members)
      if (!member.invited) Askee(member.user.id, shortName(member.user)),
  ];

  /// Für wen das eigene Konto antwortet.
  List<Askee> mine(Occasion occasion) => [
    for (final askee in expected(occasion))
      if (askee.userId == host.me.id)
        Askee(askee.userId, askee.who.isEmpty ? 'Du' : askee.name, askee.who),
  ];

  /// Wie jemand in einer Antwort heißt.
  String askeeName(PluginUser user, String who) => shortName(user);

  /// Die Antworten für einen Tag, je Person die jüngste.
  List<Entry<Answer>> answers(String key, DateTime day) {
    final seen = <String>{};
    final here = {for (final member in members) member.user.id};
    return [
      for (final answer in entries(answerKind, Answer.of))
        if (answer.value.to == key &&
            dayOf(answer.value.day) == dayOf(day) &&
            answer.boardId == circle?.id &&
            (here.isEmpty || here.contains(answer.sender.id)) &&
            seen.add(answererId(answer)))
          answer,
    ];
  }

  Entry<Answer>? myAnswer(String key, DateTime day, [String who = '']) =>
      answers(
        key,
        day,
      ).where((a) => answererId(a) == idOf(host.me.id, who)).firstOrNull;

  /// Für wen noch eine eigene Antwort fehlt. Leer, wenn nichts zu tun ist.
  List<Askee> missing(Happening next) =>
      !next.occasion.asks ||
          next.item == null ||
          next.off != null ||
          !next.end.isAfter(now) ||
          !concerns(next.occasion)
      ? const []
      : [
          for (final askee in mine(next.occasion))
            if (myAnswer(next.key, next.day, askee.who) == null) askee,
        ];

  Future<void> answer(Occasion occasion, Answer answer) async {
    final old = myAnswer(answer.to, answer.day, answer.who);
    final board = circle!.id;
    // Eine neue Karte statt einer Bearbeitung: Das geht auch ohne Netz. Die alte
    // räumt [_tidy] weg.
    await host.post(
      board,
      CardDraft(
        kind: answerKind,
        data: {
          'v': 1,
          ...answer.toData(),
          'key': Answer.keyOf(answer.to, answer.day, answer.who),
          // Seit wann die Antwort so lautet. Eine Notiz ändert daran nichts.
          'since':
              (old != null && old.value.reply == answer.reply ? old.since : now)
                  .millisecondsSinceEpoch,
        },
        text:
            '${answer.reply.label}: ${occasion.title}, ${showDay(answer.day)}',
      ),
    );
  }

  /// Ob jemand erst nach der Frist geantwortet hat.
  bool isLate(Occasion occasion, Entry<Answer> answer) =>
      occasion.deadlineOn(answer.value.day)?.isBefore(answer.since) ?? false;

  // Plätze. Der Zeitpunkt einer Karte ändert sich, wenn sie für neue Mitglieder
  // erneuert wird, und was ihr Absender behauptet, zählt nicht. Deshalb hält das
  // Gerät einer Person mit Aufsicht die Reihenfolge der Zusagen fest.

  static List<String>? _line(PluginCard card) =>
      card.data.texts('line', max: 1000, length: 300);

  /// Eine Karte fasst 20 KB. Wer in einer sehr langen Reihe dahinter steht, für
  /// den zählt vorerst, wann seine Zusage beim Server war.
  static List<String> _fitting(List<String> ids) {
    var size = 0;
    return ids.takeWhile((id) => (size += id.length + 3) < 15000).toList();
  }

  String answererId(Entry<Answer> answer) =>
      idOf(answer.sender.id, answer.value.who);

  Map<String, List<String>> get _lines => {
    if (sharedKinds.contains(lineKind))
      for (final line in shared(lineKind, _line)) line.key: line.value,
  };

  /// Alle Zusagen in der Reihenfolge, in der sie Plätze bekommen, als
  /// [askeeId].
  List<String> line(String key, DateTime day) =>
      _lineUp(_lines[Answer.keyOf(key, day)] ?? const [], answers(key, day));

  List<String> _lineUp(List<String> known, List<Entry<Answer>> all) {
    final coming = {
      for (final answer in all)
        if (answer.value.reply == Reply.yes) answererId(answer): answer,
    };
    final rest = [
      for (final id in coming.keys)
        if (!known.contains(id)) id,
    ];
    rest.sort((a, b) {
      final byTime = coming[a]!.card.at.compareTo(coming[b]!.card.at);
      return byTime != 0 ? byTime : a.compareTo(b);
    });
    return [
      for (final id in known)
        if (coming.containsKey(id)) id,
      ...rest,
    ];
  }

  /// Der wievielte auf der Warteliste, ab 1. `null`: hat einen Platz oder hat
  /// nicht zugesagt.
  int? waitingAt(Happening next, String askeeId) {
    final places = next.occasion.places;
    if (places == null) return null;
    final at = line(next.key, next.day).indexOf(askeeId);
    return at < places ? null : at - places + 1;
  }

  void _keepLines() {
    if (!sharedKinds.contains(lineKind)) return;
    final today = dayOf(now);
    final waits = <String>{};
    for (final item in occasions) {
      if (item.value.places == null || !item.value.asks) continue;
      final edits = mayEdit(item);
      for (final day in item.value.days(today, addDays(today, 60))) {
        final next = Happening(item, day);
        if (!next.end.isAfter(now)) continue;
        final id = Answer.keyOf(item.key, day);
        for (final askee in mine(item.value)) {
          final place = '$id ${askeeId(askee)}';
          if (waitingAt(next, askeeId(askee)) != null) {
            waits.add(place);
          } else if (_waits.contains(place) &&
              myAnswer(item.key, day, askee.who)?.value.reply == Reply.yes) {
            tellOnce(
              'place $place ${now.millisecondsSinceEpoch}',
              'Platz frei geworden: ${item.value.title}, '
                  '${showDay(day, now: now)}'
                  '${askee.who.isEmpty ? '' : ' (${askee.name})'}',
            );
          }
        }
        if (!edits) continue;
        final known = _lines[id] ?? const [];
        final all = answers(item.key, day);
        final gone = {
          for (final answer in all)
            if (answer.value.reply != Reply.yes) answererId(answer),
        };
        final here = {for (final member in members) member.user.id};
        // Wessen Antwort noch nicht geladen ist, behält seinen Platz.
        final wanted = _fitting([
          for (final id in known)
            if (!gone.contains(id) && here.contains(id.split(' ').first)) id,
          for (final id in _lineUp(known, all))
            if (!known.contains(id)) id,
        ]);
        if (listEquals(known, wanted) || !_busy.add('line $id')) continue;
        unawaited(
          put(
                lineKind,
                {
                  'day': dayCode(day),
                  'line': wanted,
                  if (item.value.groups.isNotEmpty) 'groups': item.value.groups,
                },
                text: 'Reihenfolge der Zusagen',
                key: id,
              )
              .then<void>((_) {})
              .catchError((Object _) {})
              .whenComplete(() => _busy.remove('line $id')),
        );
      }
    }
    if (setEquals(waits, _waits)) return;
    _waits
      ..clear()
      ..addAll(waits);
    keep('waits', waits.toList());
  }

  /// Bittet alle, die noch nicht geantwortet haben, um eine Antwort. Wen es
  /// betrifft, weiß nur deren Gerät, genannt wird niemand.
  Future<void> nudge(Happening next) => put(
    nudgeKind,
    {
      'to': next.key,
      'day': dayCode(next.day),
      'at': now.millisecondsSinceEpoch,
      if (next.occasion.groups.isNotEmpty) 'groups': next.occasion.groups,
    },
    text: 'Bitte antworten: ${next.title}, ${showDay(next.day)}',
    key: Answer.keyOf(next.key, next.day),
  );

  /// Wann zuletzt um Antworten gebeten wurde.
  DateTime? nudged(Happening next) =>
      winners(nudgeKind)[Answer.keyOf(next.key, next.day)]?.at;

  /// Die Bitte um eine Antwort in Worten. `null`: Sie betrifft einen nicht.
  @protected
  String? nudgeNews(PluginCard card) {
    final day = dayFromCode(card.data.text('day', 8));
    if (day == null || card.roomId != circle?.id) return null;
    final item = occasion(card.data.text('to', keyLength));
    if (item == null) return null;
    final next = Happening(item, day);
    return missing(next).isEmpty
        ? null
        : 'Bitte antworte: ${next.title}, ${showDay(day, now: now)}';
  }

  Future<void> setReminds(bool value) {
    reminds = value;
    notifyListeners();
    _remind();
    return writeKept('reminds', value);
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

  /// Ob alles geladen ist, was entscheidet, wessen Karten zählen.
  bool get _settled =>
      !isLoading && boards.every((board) => _members.containsKey(board.id));

  @override
  void changed() {
    if (!restored || !ready) return;
    _watchPeople();
    _joinChats();
    _closeDoors();
    _tell();
    if (_settled) {
      _rescue();
      _tidy();
      _keepLines();
    }
    _remind();
  }

  /// Merkt vor, woran zu erinnern ist. Auf Telefonen und dem Mac erscheint es
  /// auch, wenn Simul zu ist. Verschobenes und Gestrichenes zieht nach.
  void _remind() {
    if (!restored || !ready || !_settled) return;
    final wanted = <String, (DateTime, String)>{};
    _inEach(() {
      final circle = this.circle?.id;
      if (circle == null) return;
      for (final (id, at, text) in reminders()) {
        if (at.isAfter(now)) wanted['$id $circle'] = (at, text);
      }
    });
    // Telefone merken nur begrenzt viel vor. Das Nächste geht vor.
    final soonest = wanted.keys.toList()
      ..sort((a, b) => wanted[a]!.$1.compareTo(wanted[b]!.$1));
    for (final id in soonest.skip(_maxPlans)) {
      wanted.remove(id);
    }
    final before = _planned.keys.toSet();
    for (final id in before.difference(wanted.keys.toSet())) {
      // Was eben fällig war, zeigt der Host vielleicht gerade.
      final at = _planned.remove(id)?.$1;
      if (at != null && !at.isAfter(now)) continue;
      unawaited(host.cancelReminder(id).catchError((Object _) {}));
    }
    for (final MapEntry(key: id, value: note) in wanted.entries) {
      if (_planned[id] == note) continue;
      _planned[id] = note;
      unawaited(
        host.remind(id, note.$1, note.$2).catchError((Object _) {
          if (_planned[id] == note) _planned[id] = null;
        }),
      );
    }
    if (!setEquals(before, _planned.keys.toSet())) {
      keep('planned', _planned.keys.toList());
    }
  }

  static const _maxPlans = 40;

  /// Erinnerungen im gewählten Kreis: Kennung, Zeitpunkt und Text.
  @protected
  @mustCallSuper
  Iterable<(String, DateTime, String)> reminders() sync* {
    final today = dayOf(now);
    for (final next in between(today, addDays(today, 60))) {
      if (next.item == null || next.off != null) continue;
      if (!next.start.isAfter(now) || !concerns(next.occasion)) continue;
      final id = Answer.keyOf(next.key, next.day);
      final title = _spoken(next.occasion, next.day);
      if (next.occasion.deadlineOn(next.day) case final deadline?
          when missing(next).isNotEmpty) {
        final at = deadline.subtract(const Duration(days: 1));
        yield (
          'due $id',
          at,
          'Bitte antworte bis ${showWhen(deadline, at)}: $title',
        );
      }
      if (!reminds || _declined(next)) continue;
      final at = next.occasion.remindAt(next.day);
      if (at == null) continue;
      final time = [
        showDayNear(next.day, at),
        if (next.occasion.minutes != null) '${showTime(next.start)} Uhr',
      ].join(', ');
      yield ('soon $id', at, '${sentence(time)}: $title');
    }
  }

  /// Wer für alle abgesagt hat, will nicht erinnert werden.
  bool _declined(Happening next) {
    if (!next.occasion.asks || next.item == null) return false;
    final who = mine(next.occasion);
    return who.isNotEmpty &&
        who.every(
          (askee) =>
              myAnswer(next.key, next.day, askee.who)?.value.reply == Reply.no,
        );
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

  /// In Kreisen aus der Zeit vor dieser Regel darf jedes Mitglied einladen. Das
  /// Gerät der Aufsicht holt es nach, einmal je Start.
  void _closeDoors() {
    for (final board in boards) {
      if (!board.canModerate) continue;
      final chat = chats
          .where((c) => c.id == _chatId(board) && !c.isRequest)
          .firstOrNull;
      for (final id in [board.id, ?chat?.id]) {
        if (!_busy.add('door $id')) continue;
        unawaited(host.restrictInvites(id).catchError((Object _) {}));
      }
    }
  }

  /// Reihenfolge und Bitten um Antwort gelten nur für einen Tag.
  bool _isPast(PluginCard card) {
    if (card.kind != lineKind && card.kind != nudgeKind) return false;
    final day = dayFromCode(card.data.text('day', 8));
    return day == null || daysBetween(day, now) > 60;
  }

  /// Entfernt eigene Karten, die überholt sind oder sich erledigt haben. Mit
  /// Aufsicht auch fremde, die jemand gestrichen hat.
  void _tidy() {
    (String, String, String) place(PluginCard card) =>
        (card.roomId, card.kind, card.data.text('key', keyLength));
    final latest = <(String, String, String), PluginCard>{};
    for (final card in cards) {
      if (card.isOwn && !card.pending && ownKinds.contains(card.kind)) {
        latest[place(card)] = card;
      }
    }
    for (final card in cards.toList()) {
      if (card.pending || !card.isOwn && !moderates(card.roomId)) continue;
      if (ownKinds.contains(card.kind)) {
        if (!card.isOwn) continue;
        final day = card.kind == answerKind ? Answer.of(card)?.day : null;
        if (latest[place(card)]?.id != card.id ||
            day != null && daysBetween(day, now) > 60) {
          unawaited(_remove(card));
        }
        continue;
      }
      if (!sharedKinds.contains(card.kind)) continue;
      final valid = winners(
        card.kind,
        card.roomId,
      )[card.data.text('key', keyLength)];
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
      if (valid.id != card.id || forgotten || _isPast(card) || isStale(card)) {
        unawaited(_remove(card));
      } else if (card.isOwn &&
          card.data.containsKey('was') &&
          _isOldNews(card.data, now)) {
        _dropWas(card);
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
    // Ohne die Mitglieder ist nicht klar, wessen Karten zählen.
    if (boards.any((board) => !_members.containsKey(board.id))) return;
    var latest = _seen;
    for (final card in cards) {
      final at = card.at.millisecondsSinceEpoch;
      if (at <= max(_seen - _late, _from) && !_held.contains(card.id)) continue;
      latest = max(latest, at);
      if (card.isOwn) continue;
      final name = card.data.text('key', keyLength);
      if (sharedKinds.contains(card.kind)
          ? winners(card.kind, card.roomId)[name]?.id != card.id
          : !trusts(card.roomId, card.sender.id, card.kind)) {
        // Vielleicht lädt noch, was ihn dazu berechtigt.
        _held.add(card.id);
        continue;
      }
      _held.remove(card.id);
      final key = '${card.kind} $name';
      final id = _newsOf(card, key);
      if (id == null) continue;
      if (announce(card) case final text?) tellOnce(id, text);
    }
    // Älteres lädt nach dem Neuesten. Bis es da ist, bleibt die Marke stehen.
    if (isLoading || latest == _seen) return;
    _seen = latest;
    keep('seen', latest);
  }
}
