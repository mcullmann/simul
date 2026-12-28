/// Die eigenen Profile an den Treffpunkten: einstellen, erneuern, entfernen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'model.dart';

/// Sorgt dafür, dass an jedem Treffpunkt steht, was dort stehen soll.
///
/// Was von diesem Gerät stammt, erkennt es an einem zufälligen Kennzeichen in
/// der Karte. Auf die Uhr des Geräts verlässt es sich dabei nicht: Ginge sie
/// vor oder nach, blieben zurückgezogene Profile stehen, oder ein neueres vom
/// Telefon verschwände.
class Postings {
  Postings(this._dating);

  final DatingController _dating;

  PluginHost get _host => _dating.host;

  /// Je Treffpunkt und Art, was dieses Gerät zuletzt eingestellt hat.
  final Map<String, Map<String, dynamic>> _published = {};

  /// Kennzeichen aller Karten von diesem Gerät, das jüngste zuletzt.
  final List<String> _sent = [];

  /// Arten, die an einem Treffpunkt nicht stehen sollen, als „Treffpunkt Art“.
  final Set<String> _hidden = {};

  /// Zurückgezogenes, als „Treffpunkt Art“. Bis zu diesem Zeitpunkt des Servers
  /// wird alles Eigene entfernt, später nur noch, was von diesem Gerät
  /// nachkommt.
  final Map<String, int> _withdrawn = {};

  /// Zurückgezogenes, dessen Zeitpunkt noch offen ist, weil der Verlauf fehlte.
  final Set<String> _unsettled = {};

  /// Arten, die seit der letzten Änderung hier auch dann hinausgehen, wenn ein
  /// anderes eigenes Gerät dort inzwischen etwas eingestellt hat.
  final Set<Mode> _claimed = {};

  /// Arten, die es an allen Treffpunkten nicht mehr gab, ohne dass dieses Gerät
  /// sie entfernt hätte.
  final Set<Mode> vanished = {};

  /// Wo ein Profil so verschwunden ist, dass es dort allein wegblieb.
  final Set<String> _lost = {};

  /// Treffpunkte, die der Nutzer trotz eigener Kontakte dort gewählt hat, und
  /// alle ohne Kontakte.
  final Set<String> _cleared = {};
  final Map<String, int> _contacts = {};

  final Map<String, List<PluginCard>> _cards = {};
  final Set<String> _loaded = {};
  final Set<String> _leaving = {};
  final Set<String> _removing = {};
  final Map<String, Future<bool>> _checks = {};
  final Set<String> _counting = {};

  Timer? _later;
  DateTime? _dueAt;
  Future<void>? _publishing;
  bool _again = false;
  bool _closed = false;

  static final _random = Random.secure();
  static String _newKey() => [
    for (var i = 0; i < 4; i++)
      _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
  ].join();

  static String _at(String boardId, Mode mode) => '$boardId ${mode.name}';

  void close() {
    _closed = true;
    _later?.cancel();
  }

  void restore(Map<dynamic, dynamic> json) {
    Map<dynamic, dynamic> section(String key) =>
        json[key] is Map ? json[key] as Map : const {};
    Iterable<String> texts(String key) =>
        json[key] is List ? (json[key] as List).whereType<String>() : const [];
    for (final MapEntry(:key, :value) in section('published').entries) {
      if (value is Map) _published['$key'] = Map<String, dynamic>.from(value);
    }
    for (final MapEntry(:key, :value) in section('withdrawn').entries) {
      if (value is int) _withdrawn['$key'] = value;
    }
    _sent.addAll(texts('sent'));
    _unsettled.addAll(texts('unsettled'));
    _hidden.addAll(texts('hidden'));
    _lost.addAll(texts('lost'));
    _cleared.addAll([...texts('cleared'), ..._published.keys]);
    _claimed.addAll(texts('claimed').map(Mode.parse).nonNulls);
    vanished.addAll(texts('vanished').map(Mode.parse).nonNulls);
  }

  Map<String, dynamic> toJson() => {
    'published': _published,
    'withdrawn': _withdrawn,
    'unsettled': _unsettled.toList(),
    'sent': _sent.skip(max(0, _sent.length - 60)).toList(),
    'hidden': _hidden.toList(),
    'lost': _lost.toList(),
    'cleared': _cleared.toList(),
    'claimed': [for (final mode in _claimed) mode.name],
    'vanished': [for (final mode in vanished) mode.name],
  };

  // Was an den Treffpunkten steht.

  Iterable<PluginCard> _own(String boardId, Mode mode) =>
      (_cards[boardId] ?? const []).where(
        (c) =>
            c.isOwn &&
            !c.pending &&
            c.kind == 'profile' &&
            c.data['mode'] == mode.name,
      );

  /// Das eigene Profil, wie es an einem Treffpunkt steht.
  PluginCard? ownCard(Mode mode) =>
      _dating.boards.expand((b) => _own(b.id, mode)).lastOrNull;

  Map<String, dynamic>? _known(String boardId, Mode mode) =>
      switch (_published[boardId]?[mode.name]) {
        final Map<dynamic, dynamic> known => known.cast<String, dynamic>(),
        _ => null,
      };

  bool _isMine(PluginCard card) => _sent.contains(card.data['key']);

  /// Ob ein anderes eigenes Gerät dort etwas Neueres eingestellt hat.
  bool _isElsewhere(String boardId, Mode mode) {
    final known = _known(boardId, mode);
    // Früher trugen Karten kein Kennzeichen.
    final legacy = known != null && known['key'] == null;
    final seen = known?['seen'];
    return _own(boardId, mode).any(
      (c) =>
          !_isMine(c) &&
          !(legacy && c.data['key'] == null) &&
          (seen is! int || c.at.millisecondsSinceEpoch > seen),
    );
  }

  /// Ob das Profil gerade von einem anderen eigenen Gerät stammt. Von selbst
  /// ersetzt dieses es dann nicht.
  bool isElsewhere(Mode mode) =>
      !_claimed.contains(mode) &&
      _dating.boards.any((b) => _isElsewhere(b.id, mode));

  void onCards(String boardId, List<PluginCard> cards) {
    _cards[boardId] = cards;
    var changed = false;
    for (final mode in Mode.values) {
      final known = _known(boardId, mode);
      if (known == null || known['key'] == null) continue;
      final card = _own(
        boardId,
        mode,
      ).where((c) => c.data['key'] == known['key']).firstOrNull;
      final at = card?.at.millisecondsSinceEpoch;
      if (at != null && known['seen'] != at) {
        known['seen'] = at;
        _published[boardId]![mode.name] = known;
        changed = true;
      }
      if (at == null && known['seen'] != null) {
        unawaited(_isGone(boardId, mode));
      }
    }
    if (changed) unawaited(_dating.save());
    unawaited(sweep(boardId));
  }

  /// Der Verlauf ist so weit geladen, wie Profile gelten.
  Future<void> onLoaded(String boardId) async {
    if (_unsettled.any((at) => at.startsWith('$boardId '))) {
      // Der Strom meldet sich vielleicht erst später.
      _cards[boardId] = await _host.cards(boardId).first;
      if (_closed) return;
      for (final mode in Mode.values) {
        final at = _at(boardId, mode);
        if (_unsettled.remove(at) && _withdrawn.containsKey(at)) {
          _withdrawn[at] = _border(boardId, mode);
        }
      }
      await _dating.save();
      await sweep(boardId);
    }
    _loaded.add(boardId);
  }

  void forgetBoard(String boardId) {
    _cards.remove(boardId);
    _loaded.remove(boardId);
    _published.remove(boardId);
    _contacts.remove(boardId);
    _cleared.remove(boardId);
    for (final set in [_hidden, _lost, _unsettled]) {
      set.removeWhere((at) => at.startsWith('$boardId '));
    }
    _withdrawn.removeWhere((at, _) => at.startsWith('$boardId '));
  }

  // Auf einem anderen Gerät entfernt.

  /// Ob das hier eingestellte Profil fehlt, obwohl es zu sehen war. Nach einer
  /// Lücke im Abgleich fehlen Karten nur vorübergehend, deshalb lädt es erst
  /// den Verlauf bis zu der Stelle, an der es stand.
  Future<bool> _isGone(String boardId, Mode mode) =>
      _checks[_at(boardId, mode)] ??= _findOut(boardId, mode).whenComplete(() {
        // Ohne Klammern wartete es auf sich selbst.
        _checks.remove(_at(boardId, mode));
      });

  Future<bool> _findOut(String boardId, Mode mode) async {
    final before = _known(boardId, mode);
    final seen = before?['seen'];
    if (seen is! int) return false;
    bool isMissing(List<PluginCard> cards) => !cards.any(
      (c) =>
          c.isOwn &&
          c.kind == 'profile' &&
          c.data['mode'] == mode.name &&
          c.at.millisecondsSinceEpoch >= seen,
    );
    try {
      for (var page = 0; ; page++) {
        final cards = await _host.cards(boardId).first;
        if (!isMissing(cards)) {
          _cards[boardId] = cards;
          return false;
        }
        final oldest = cards.firstOrNull?.at.millisecondsSinceEpoch;
        if (oldest != null && oldest < seen) break;
        if (page >= 40 || _closed) return false;
        if (!await _host.loadOlder(boardId)) continue;
        final all = await _host.cards(boardId).first;
        if (!isMissing(all)) {
          _cards[boardId] = all;
          return false;
        }
        break;
      }
    } on PluginException {
      // Ohne Verbindung bleibt es offen. Die nächste Änderung fragt wieder.
      return false;
    }
    // Inzwischen hier geändert oder verlassen.
    if (_closed || _known(boardId, mode)?['key'] != before!['key']) {
      return false;
    }
    if (_leaving.contains(boardId)) return false;
    _published[boardId]?.remove(mode.name);
    _lost.add(_at(boardId, mode));
    final elsewhere = _published.values.any((b) => b.containsKey(mode.name));
    if (!elsewhere) {
      _lost.removeWhere((at) => at.endsWith(' ${mode.name}'));
      vanished.add(mode);
    }
    _dating.refresh();
    await _dating.save();
    return true;
  }

  // Wo ein Profil stehen soll.

  bool isShownAt(String boardId, Mode mode) =>
      !_hidden.contains(_at(boardId, mode)) &&
      !_lost.contains(_at(boardId, mode));

  Future<void> setShownAt(String boardId, Mode mode, bool shown) async {
    final at = _at(boardId, mode);
    if (shown) {
      _hidden.remove(at);
      _lost.remove(at);
      _withdrawn.remove(at);
      _claimed.add(mode);
      _dating.refresh();
      await _dating.save();
      return publish();
    }
    _hidden.add(at);
    _dating.refresh();
    await withdraw(mode, only: boardId);
  }

  /// Der Nutzer hat die Art geändert oder wieder eingeschaltet: Ab jetzt gilt,
  /// was auf diesem Gerät steht.
  void claim(Mode mode) {
    _claimed.add(mode);
    vanished.remove(mode);
    _lost.removeWhere((at) => at.endsWith(' ${mode.name}'));
    _withdrawn.removeWhere(
      (at, _) => at.endsWith(' ${mode.name}') && !_hidden.contains(at),
    );
  }

  /// Andere Bilder sind ein anderes Profil, auch wenn der Text gleich ist.
  void outdate(Mode mode) {
    for (final board in _published.values) {
      if (board[mode.name] case final Map<dynamic, dynamic> known) {
        known['data'] = '';
      }
    }
  }

  // Eigene Kontakte an einem neuen Treffpunkt.

  /// Treffpunkte, an denen private Kontakte sind und die noch auf eine
  /// Entscheidung warten, mit deren Zahl.
  Map<String, int> get waiting => {
    for (final MapEntry(:key, :value) in _contacts.entries)
      if (value > 0 && !_cleared.contains(key)) key: value,
  };

  int contactsAt(String boardId) => _contacts[boardId] ?? 0;

  Future<void> confirm(String boardId) async {
    _cleared.add(boardId);
    _dating.refresh();
    await _dating.save();
    await publish();
  }

  /// Zählt einmal je Treffpunkt und Start.
  Future<void> _count(String boardId) async {
    if (_contacts.containsKey(boardId) || !_counting.add(boardId)) return;
    try {
      final count = await _host.contactsOn(boardId);
      _contacts[boardId] = count;
      if (count == 0) _cleared.add(boardId);
      if (count > 0) _dating.refresh();
    } on PluginException {
      // Ohne Zahl geht auch kein Profil hinaus.
      _retryIn(const Duration(minutes: 1));
    } finally {
      _counting.remove(boardId);
    }
  }

  // Einstellen.

  /// Stellt die eigenen Profile an alle Treffpunkte, wo sie fehlen, veraltet
  /// sind oder jemand Neues sie noch nicht lesen kann.
  Future<void> publish() async {
    if (_publishing case final running?) {
      _again = true;
      return running;
    }
    final done = Completer<void>();
    // Fehler gehen an den Aufrufer, wer nur wartet, bekommt sie nicht noch mal.
    _publishing = done.future;
    try {
      do {
        _again = false;
        await _publishAll();
      } while (_again && !_closed);
    } finally {
      _publishing = null;
      done.complete();
    }
  }

  bool _wants(Mode mode) =>
      _dating.isLive(mode) &&
      !_dating.profile(mode).isInvisible &&
      !vanished.contains(mode);

  Future<void> _publishAll() async {
    if (!_dating.isOpen) return;
    final claimed = {..._claimed};
    for (final board in [..._dating.boards]) {
      // Ein Profil gehört nur auf verschlüsselte Tafeln.
      if (board.access == BoardAccess.open || !board.joined) continue;
      if (_leaving.contains(board.id)) continue;
      if (Mode.values.any(_wants)) await _count(board.id);
      if (!_cleared.contains(board.id)) continue;
      for (final mode in Mode.values) {
        if (_closed || !_wants(mode)) continue;
        if (_leaving.contains(board.id)) break;
        if (!isShownAt(board.id, mode)) continue;
        await _publishOne(board, mode);
      }
    }
    // Was währenddessen dazukam, gilt weiter.
    if (!_again && claimed.isNotEmpty) {
      _claimed.removeAll(claimed);
      await _dating.save();
    }
  }

  Future<void> _publishOne(PluginBoard board, Mode mode) async {
    final data = _dating.profile(mode).toCard();
    final known = _known(board.id, mode);
    if (!_claimed.contains(mode)) {
      if (_isElsewhere(board.id, mode)) return;
      if (known != null &&
          known['seen'] != null &&
          _own(board.id, mode).isEmpty) {
        if (await _isGone(board.id, mode)) return;
        // Offen, etwa ohne Verbindung.
        if (_own(board.id, mode).isEmpty) return;
      }
    }
    final wait = _untilDue(board, known, jsonEncode(data));
    if (wait > Duration.zero) {
      if (known != null && _isNewcomer(board, known)) _retryIn(wait);
      return;
    }
    final old = _own(board.id, mode).toList();
    final key = _newKey();
    _sent.add(key);
    await _host.post(
      board.id,
      CardDraft(
        kind: 'profile',
        data: {...data, 'key': key},
        text: 'Profil von ${_dating.profile(mode).name.trim()}',
        // Verdeckte Bilder verlassen das Gerät nicht.
        images: [
          if (_dating.profile(mode).effectiveRule == PhotoRule.open)
            for (final p in _dating.photos(mode)) NewImage(p),
        ],
      ),
    );
    // Inzwischen zurückgezogen: [sweep] räumt es weg, sobald es ankommt.
    if (_withdrawn.containsKey(_at(board.id, mode)) || !_wants(mode)) {
      await _dating.save();
      return;
    }
    (_published[board.id] ??= {})[mode.name] = <String, dynamic>{
      'at': _dating.now.millisecondsSinceEpoch,
      'members': board.members,
      'data': jsonEncode(data),
      'key': key,
    };
    if (_cards[board.id] case final cards?) onCards(board.id, cards);
    await _dating.save();
    for (final card in old) {
      await _host.remove(board.id, card.id);
    }
  }

  bool _isNewcomer(PluginBoard board, Map<String, dynamic> known) =>
      known['members'] is int && board.members > (known['members'] as int);

  /// Wie lange das Profil an [board] noch stehen bleiben darf.
  Duration _untilDue(
    PluginBoard board,
    Map<String, dynamic>? known,
    String data,
  ) {
    if (known == null || known['at'] is! int || known['data'] != data) {
      return Duration.zero;
    }
    final age = _dating.now.difference(
      DateTime.fromMillisecondsSinceEpoch(known['at'] as int),
    );
    // Damals ging die Uhr falsch.
    if (age < const Duration(hours: -1)) return Duration.zero;
    // Neue Mitglieder können Älteres nicht entschlüsseln. An großen
    // Treffpunkten kommen ständig welche, deshalb dort gesammelt.
    final life = !_isNewcomer(board, known)
        ? const Duration(days: 7)
        : switch (board.members) {
            < 50 => const Duration(minutes: 1),
            < 500 => const Duration(hours: 1),
            _ => const Duration(hours: 6),
          };
    return life - age;
  }

  void _retryIn(Duration wait) {
    if (_closed) return;
    final due = _dating.now.add(wait);
    // Der frühere Termin gilt, danach rechnet [publish] neu.
    if ((_later?.isActive ?? false) && !due.isBefore(_dueAt!)) return;
    _later?.cancel();
    _dueAt = due;
    _later = Timer(wait, () => publish().catchError((Object _) {}));
  }

  // Entfernen.

  bool _isWithdrawn(String boardId, Mode mode, PluginCard card) {
    final until = _withdrawn[_at(boardId, mode)];
    return until != null &&
        (_isMine(card) || card.at.millisecondsSinceEpoch <= until);
  }

  /// Ein Profil dieses Geräts, das ein Abbruch stehen ließ.
  bool _isStale(String boardId, Mode mode, PluginCard card) {
    if (!_isMine(card)) return false;
    if (!_dating.hasProfile(mode) ||
        _dating.isPaused(mode) ||
        _dating.profile(mode).isInvisible) {
      return true;
    }
    final known = _known(boardId, mode);
    // Ein neueres kann schon da sein, bevor sein Senden bestätigt ist.
    return known?['seen'] != null &&
        _sent.indexOf('${card.data['key']}') <
            _sent.indexOf('${known!['key']}');
  }

  /// Entfernt an [boardId], was dort nicht mehr stehen soll. Liefert, ob alles
  /// weg ist.
  Future<bool> sweep(String boardId) async {
    var clean = true;
    for (final mode in Mode.values) {
      for (final card in _own(boardId, mode).toList()) {
        if (!_isWithdrawn(boardId, mode, card) &&
            !_isStale(boardId, mode, card)) {
          continue;
        }
        if (!_removing.add(card.id)) continue;
        try {
          await _host.remove(boardId, card.id);
        } on PluginException {
          // Die nächste Änderung versucht es wieder.
          _removing.remove(card.id);
          clean = false;
        }
      }
    }
    return clean;
  }

  /// Zieht ein Profil zurück, an [only] oder überall.
  Future<void> withdraw(Mode mode, {String? only}) async {
    for (final board in _dating.boards) {
      if (only != null && board.id != only) continue;
      _published[board.id]?.remove(mode.name);
      final at = _at(board.id, mode);
      _withdrawn[at] = _border(board.id, mode);
      if (!_loaded.contains(board.id)) _unsettled.add(at);
    }
    // Erst merken, dann entfernen: Bricht es ab, geht es beim nächsten Start
    // weiter.
    await _dating.save();
    var clean = true;
    for (final board in [..._dating.boards]) {
      if (only != null && board.id != only) continue;
      if (!await sweep(board.id)) clean = false;
    }
    if (!clean) {
      throw const PluginException(
        'Dein Profil ist noch nicht überall entfernt. Simul holt das nach, '
        'sobald die Verbindung wieder steht.',
      );
    }
  }

  /// Bis wohin alles Eigene weg soll: bis zur jüngsten eigenen Karte dort. Die
  /// Zeitpunkte anderer setzt deren Server, sie zählen nicht.
  int _border(String boardId, Mode mode) => _own(
    boardId,
    mode,
  ).fold(0, (at, c) => max(at, c.at.millisecondsSinceEpoch));

  /// Nimmt die eigenen Profile mit, bevor es geht. Danach ließen sie sich nicht
  /// mehr entfernen, deshalb wartet es auf eines, das gerade hinausgeht.
  Future<void> leave(String boardId) async {
    _leaving.add(boardId);
    try {
      await _publishing;
      for (final mode in Mode.values) {
        final key = _known(boardId, mode)?['key'];
        // Gesendet heißt noch nicht, dass die Karte hier schon angekommen ist.
        for (var i = 0; key != null && i < 25; i++) {
          if (_own(boardId, mode).any((c) => c.data['key'] == key)) break;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        for (final card in _own(boardId, mode).toList()) {
          await _host.remove(boardId, card.id);
        }
        _published[boardId]?.remove(mode.name);
      }
      await _host.leaveBoard(boardId);
    } finally {
      _leaving.remove(boardId);
    }
  }
}
