import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'matching.dart';
import 'model.dart';

/// Jemand mit einem Profil, das zum eigenen passt.
class Person {
  const Person({
    required this.user,
    required this.profile,
    required this.card,
    required this.fit,
  });

  final PluginUser user;
  final Profile profile;
  final PluginCard card;
  final Fit fit;

  String get id => user.id;
  List<PluginImage> get photos => card.images;
}

/// Worauf sich jemand bezieht: ein Bild, eine Antwort oder ein Interesse.
class About {
  const About(this.kind, [this.key = '']);

  final AboutKind kind;
  final String key;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (key.isNotEmpty) 'key': key,
  };

  static About parse(Object? json) => json is Map
      ? About(
          AboutKind.values.asNameMap()[json['kind']] ?? AboutKind.profile,
          cleanText(json['key'], 120),
        )
      : const About(AboutKind.profile);

  /// Für „Zu …“.
  String get label => switch (kind) {
    AboutKind.photo => 'deinem Bild',
    AboutKind.prompt => '„$key“',
    AboutKind.interest => key,
    AboutKind.profile => 'deinem Profil',
  };
}

enum AboutKind { profile, photo, prompt, interest }

/// Jemand hat Interesse gezeigt.
class Interested {
  const Interested(this.signalId, this.person, this.about, this.text);

  final String signalId;
  final Person person;
  final About about;
  final String text;
}

const maxLikeText = 500;

/// So viele Gespräche dürfen bei der ernsten Suche zugleich offen sein. Das
/// schützt vor Funkstille und vor Überlastung.
const maxSeriousChats = 8;

/// Der Zustand des Plugins für einen [PluginHost]. Was andere nichts angeht,
/// liegt nur in der Ablage dieses Geräts.
class DatingController extends ChangeNotifier {
  DatingController(this.host, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static final _all = Expando<DatingController>();

  /// Alle Seiten teilen sich einen Zustand.
  static DatingController of(PluginHost host) =>
      _all[host] ??= DatingController(host)..start();

  static void drop(PluginHost host) {
    _all[host]?.dispose();
    _all[host] = null;
  }

  final PluginHost host;
  final DateTime Function() _now;

  DateTime get now => _now();

  bool _started = false;
  bool _disposed = false;
  bool ready = false;

  DateTime? born;
  Mode mode = Mode.serious;
  final Map<Mode, Profile> _profiles = {};
  final Map<Mode, bool> _paused = {};
  final Map<Mode, List<Uint8List>> _photos = {};

  /// Je Art: Person zu Zeitpunkt in Millisekunden.
  final Map<Mode, Map<String, int>> _passed = {};
  final Map<Mode, Map<String, Map<String, dynamic>>> _liked = {};

  /// Zu welcher Art ein Gespräch gehört.
  final Map<String, Mode> _chatModes = {};
  final Set<String> _photosSent = {};
  final Map<String, Map<String, dynamic>> _published = {};
  Map<String, dynamic> _today = {};

  /// So viele Vorschläge gibt es bei der ernsten Suche am Tag.
  int perDay = 5;

  List<PluginBoard> boards = const [];
  List<PluginChat> chats = const [];
  List<PluginSignal> _signals = const [];
  final Map<String, List<PluginCard>> _cards = {};
  final Map<String, StreamSubscription<Object?>> _cardSubs = {};
  final List<StreamSubscription<Object?>> _subs = [];
  Timer? _later;
  String? lastPassed;

  int? get age => switch (born) {
    final born? => ageOn(born, _now()),
    null => null,
  };

  /// Zugestimmt und alt genug.
  bool get isOpen => (age ?? 0) >= minAge;

  /// Das Alter, das andere sehen. Es wechselt erst am nächsten Monatsanfang,
  /// sonst verriete der Tag des Wechsels den Geburtstag.
  int get shownAge {
    final (born, age) = (this.born, this.age);
    if (born == null || age == null) return 0;
    if (age <= minAge) return age;
    final now = _now();
    return ageOn(born, DateTime(now.year, now.month));
  }

  Profile profile(Mode mode) => (_profiles[mode] ?? Profile(mode: mode))
      .copyWith(age: shownAge, photoCount: photos(mode).length);

  /// Womit das Anlegen beginnt: Name, Gegend und Geschlecht aus einem anderen
  /// eigenen Profil. Alles Weitere gehört nur zu seiner Art.
  Profile startingProfile(Mode mode) {
    final own = profile(mode);
    final other = _profiles.values.firstOrNull;
    if (hasProfile(mode) || other == null) return own;
    return own.copyWith(
      name: other.name,
      gender: mode == Mode.friends ? null : other.gender,
      area: other.area,
      place: other.place,
    );
  }

  /// Das eigene Profil, wie es an einem Treffpunkt steht.
  PluginCard? ownCard(Mode mode) =>
      boards.expand((b) => _ownCards(b.id, mode)).lastOrNull;

  bool hasProfile(Mode mode) => _profiles.containsKey(mode);
  bool isPaused(Mode mode) => _paused[mode] ?? false;
  List<Uint8List> photos(Mode mode) => _photos[mode] ?? const [];
  bool isLive(Mode mode) =>
      hasProfile(mode) && !isPaused(mode) && profile(mode).missing.isEmpty;

  // Anfang und Ende.

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await _load();
    } catch (_) {
      // Ein beschädigter Stand soll den Bereich nicht verschließen.
    }
    if (_disposed) return;
    ready = true;
    notifyListeners();
    _listen(host.boards(), _onBoards);
    _listen(host.signals(), (signals) {
      _signals = signals;
      _changed();
    });
    _listen(host.chats(), (chats) {
      this.chats = chats;
      _changed();
      _tidyChats();
    });
  }

  void _listen<T>(Stream<T> stream, void Function(T) use) =>
      _subs.add(stream.listen(use, onError: (Object _) {}));

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _later?.cancel();
    for (final sub in [..._subs, ..._cardSubs.values]) {
      sub.cancel();
    }
    super.dispose();
  }

  void _changed() {
    _people.clear();
    if (_disposed) return;
    notifyListeners();
    _announce();
  }

  Future<void> _load() async {
    final json = await host.read('state');
    if (json is! Map) return;
    born = DateTime.tryParse('${json['born']}');
    mode = Mode.parse(json['mode']) ?? mode;
    perDay = switch (json['perDay']) {
      final int n when n >= 1 && n <= 20 => n,
      _ => perDay,
    };
    Map<dynamic, dynamic> section(String key) =>
        json[key] is Map ? json[key] as Map : const {};
    for (final m in Mode.values) {
      if (section('profiles')[m.name] case final Map<dynamic, dynamic> p) {
        _profiles[m] = Profile.fromJson(p, m);
      }
      _paused[m] = section('paused')[m.name] == true;
      _passed[m] = {
        if (section('passed')[m.name] case final Map<dynamic, dynamic> p)
          for (final MapEntry(:key, :value) in p.entries)
            if (value is int) '$key': value,
      };
      _liked[m] = {
        if (section('liked')[m.name] case final Map<dynamic, dynamic> p)
          for (final MapEntry(:key, :value) in p.entries)
            if (value is Map) '$key': Map<String, dynamic>.from(value),
      };
      if (_profiles.containsKey(m)) {
        final stored = await host.read('photos.${m.name}');
        _photos[m] = [
          if (stored is List)
            for (final p in stored)
              if (p is String) base64Decode(p),
        ];
      }
    }
    for (final MapEntry(:key, :value) in section('chats').entries) {
      if (Mode.parse(value) case final m?) _chatModes['$key'] = m;
    }
    for (final MapEntry(:key, :value) in section('published').entries) {
      if (value is Map) _published['$key'] = Map<String, dynamic>.from(value);
    }
    if (json['photosSent'] case final List<dynamic> sent) {
      _photosSent.addAll(sent.whereType<String>());
    }
    if (json['announced'] case final List<dynamic> known) {
      _announced.addAll(known.whereType<String>());
    }
    if (json['hidden'] case final List<dynamic> hidden) {
      _hidden.addAll(hidden.whereType<String>());
    }
    for (final MapEntry(:key, :value) in section('withdrawn').entries) {
      if (value is int) _withdrawn['$key'] = value;
    }
    _today = Map<String, dynamic>.from(section('today'));
  }

  Future<void> _save() {
    // Nach 60 Tagen darf jemand wieder vorkommen.
    final old = _now()
        .subtract(const Duration(days: 60))
        .millisecondsSinceEpoch;
    for (final passed in _passed.values) {
      passed.removeWhere((_, at) => at < old);
    }
    return host.write('state', {
      if (born != null) 'born': born!.toIso8601String(),
      'mode': mode.name,
      'perDay': perDay,
      'profiles': {
        for (final MapEntry(:key, :value) in _profiles.entries)
          key.name: value.toJson(),
      },
      'paused': {
        for (final MapEntry(:key, :value) in _paused.entries) key.name: value,
      },
      'passed': {
        for (final MapEntry(:key, :value) in _passed.entries) key.name: value,
      },
      'liked': {
        for (final MapEntry(:key, :value) in _liked.entries) key.name: value,
      },
      'chats': {
        for (final MapEntry(:key, :value) in _chatModes.entries)
          key: value.name,
      },
      'photosSent': _photosSent.toList(),
      'published': _published,
      'today': _today,
      'announced': _announced.toList(),
      'hidden': _hidden.toList(),
      'withdrawn': _withdrawn,
    });
  }

  Future<void> open(DateTime born) async {
    this.born = born;
    notifyListeners();
    await _save();
  }

  Future<void> choose(Mode mode) async {
    this.mode = mode;
    lastPassed = null;
    _changed();
    await _save();
  }

  Future<void> setPerDay(int count) async {
    perDay = count;
    _today = {};
    _changed();
    await _save();
  }

  // Das eigene Profil.

  Future<void> saveProfile(Profile profile, {List<Uint8List>? photos}) async {
    final mode = profile.mode;
    if (photos != null) {
      _photos[mode] = photos;
      await host.write('photos.${mode.name}', [
        for (final p in photos) base64Encode(p),
      ]);
      // Andere Bilder sind ein anderes Profil, auch wenn der Text gleich ist.
      for (final board in _published.values) {
        board.remove(mode.name);
      }
    }
    _profiles[mode] = profile;
    if (!isPaused(mode)) _withdrawn.remove(mode.name);
    if (mode == Mode.serious) _today = {};
    _changed();
    await _save();
    await publish();
  }

  /// „Heute Abend habe ich Zeit“, bis sechs Uhr früh.
  Future<void> setAvailable(bool available) {
    final now = _now();
    final until = now.hour < 6
        ? DateTime(now.year, now.month, now.day, 6)
        : DateTime(now.year, now.month, now.day + 1, 6);
    return saveProfile(
      profile(Mode.tonight).copyWith(until: () => available ? until : null),
    );
  }

  Future<void> setPaused(Mode mode, bool paused) async {
    _paused[mode] = paused;
    if (!paused) _withdrawn.remove(mode.name);
    _changed();
    await _save();
    paused ? await _withdraw(mode) : await publish();
  }

  /// Entfernt ein Profil überall, wo Simul es entfernen kann. Vom Gerät ist es
  /// auch dann weg, wenn gerade kein Treffpunkt zu erreichen ist.
  Future<void> deleteProfile(Mode mode) async {
    _profiles.remove(mode);
    _photos.remove(mode);
    _passed.remove(mode);
    _liked.remove(mode);
    await host.write('photos.${mode.name}', null);
    _changed();
    await _withdraw(mode);
  }

  /// Arten, die an einem Treffpunkt nicht stehen sollen, als „Treffpunkt Art“.
  final Set<String> _hidden = {};

  static String _at(String boardId, Mode mode) => '$boardId ${mode.name}';

  /// Ob das Profil dieser Art an diesem Treffpunkt stehen soll. Alle Profile
  /// tragen dieselbe Matrix-ID; wer nicht will, dass jemand sie in Verbindung
  /// bringt, trennt sie nach Treffpunkten.
  bool isShownAt(String boardId, Mode mode) =>
      !_hidden.contains(_at(boardId, mode));

  Future<void> setShownAt(String boardId, Mode mode, bool shown) async {
    final key = _at(boardId, mode);
    if (shown) {
      _hidden.remove(key);
      _withdrawn.remove(key);
      _changed();
      await _save();
      return publish();
    }
    _hidden.add(key);
    _changed();
    await _withdraw(mode, only: boardId);
  }

  Iterable<PluginCard> _ownCards(String boardId, Mode mode) =>
      (_cards[boardId] ?? const []).where(
        (c) => c.isOwn && c.kind == 'profile' && c.data['mode'] == mode.name,
      );

  /// Zurückgezogene Profile mit dem Zeitpunkt, je Art oder je Treffpunkt und
  /// Art. Was noch steht oder gerade unterwegs war, wird entfernt, sobald es
  /// geht, auch nach einem Neustart. Neuere Profile stammen von einem anderen
  /// eigenen Gerät und bleiben.
  final Map<String, int> _withdrawn = {};
  final Set<String> _removing = {};

  bool _isWithdrawn(String boardId, Mode mode, [PluginCard? card]) {
    final at = _withdrawn[_at(boardId, mode)] ?? _withdrawn[mode.name];
    if (at == null || card == null) return at != null;
    final until = DateTime.fromMillisecondsSinceEpoch(at);
    return card.at.isBefore(until.add(const Duration(minutes: 5)));
  }

  /// Liefert, ob alles Zurückgezogene weg ist.
  Future<bool> _removeLate(String boardId) async {
    var clean = true;
    for (final mode in Mode.values) {
      for (final card in _ownCards(boardId, mode).toList()) {
        if (!_isWithdrawn(boardId, mode, card)) continue;
        if (!_removing.add(card.id)) continue;
        try {
          await host.remove(boardId, card.id);
        } on PluginException {
          // Die nächste Änderung versucht es wieder.
          _removing.remove(card.id);
          clean = false;
        }
      }
    }
    return clean;
  }

  Future<void> _withdraw(Mode mode, {String? only}) async {
    _withdrawn[only == null ? mode.name : _at(only, mode)] =
        _now().millisecondsSinceEpoch;
    var clean = true;
    for (final board in [...boards]) {
      if (only != null && board.id != only) continue;
      _published[board.id]?.remove(mode.name);
      if (!await _removeLate(board.id)) clean = false;
    }
    await _save();
    if (!clean) {
      throw const PluginException(
        'Dein Profil ist noch nicht überall entfernt. Simul holt das nach, '
        'sobald die Verbindung wieder steht.',
      );
    }
  }

  Future<void>? _publishing;
  bool _publishAgain = false;

  /// Stellt die eigenen Profile an alle Treffpunkte, wo sie fehlen, veraltet
  /// sind oder jemand Neues sie noch nicht lesen kann.
  Future<void> publish() async {
    if (_publishing case final running?) {
      _publishAgain = true;
      return running;
    }
    final done = Completer<void>();
    // Fehler gehen an den Aufrufer, wer nur wartet, bekommt sie nicht noch mal.
    _publishing = done.future;
    try {
      do {
        _publishAgain = false;
        await _publishAll();
      } while (_publishAgain && !_disposed);
    } finally {
      _publishing = null;
      done.complete();
    }
  }

  Future<void> _publishAll() async {
    if (!isOpen) return;
    for (final board in [...boards]) {
      // Ein Profil gehört nur auf verschlüsselte Tafeln.
      if (board.access == BoardAccess.open || !board.joined) continue;
      if (_leaving.contains(board.id)) continue;
      for (final mode in Mode.values) {
        if (_disposed || !isLive(mode)) continue;
        if (_leaving.contains(board.id)) break;
        if (!isShownAt(board.id, mode)) continue;
        final profile = this.profile(mode);
        final data = profile.toCard();
        final known = _published[board.id]?[mode.name];
        final wait = _untilDue(board, known, jsonEncode(data));
        if (wait > Duration.zero) {
          if (known is Map && _isNewcomer(board, known)) _retryIn(wait);
          continue;
        }
        final old = _ownCards(board.id, mode).toList();
        await host.post(
          board.id,
          CardDraft(
            kind: 'profile',
            data: data,
            text: 'Profil von ${profile.name.trim()}',
            // Verdeckte Bilder verlassen das Gerät nicht.
            images: [
              if (profile.effectiveRule == PhotoRule.open)
                for (final p in photos(mode)) NewImage(p),
            ],
          ),
        );
        // Inzwischen zurückgezogen: [_removeLate] räumt es weg.
        if (_isWithdrawn(board.id, mode)) continue;
        (_published[board.id] ??= {})[mode.name] = {
          'at': _now().millisecondsSinceEpoch,
          'members': board.members,
          'data': jsonEncode(data),
        };
        await _save();
        for (final card in old) {
          await host.remove(board.id, card.id);
        }
      }
    }
  }

  bool _isNewcomer(PluginBoard board, Map<dynamic, dynamic> known) =>
      known['members'] is int && board.members > (known['members'] as int);

  /// Wie lange das Profil an [board] noch stehen bleiben darf.
  Duration _untilDue(PluginBoard board, Object? known, String data) {
    if (known is! Map || known['at'] is! int || known['data'] != data) {
      return Duration.zero;
    }
    final age = _now().difference(
      DateTime.fromMillisecondsSinceEpoch(known['at'] as int),
    );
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
    if (_later?.isActive ?? false) return;
    _later = Timer(wait, () => publish().catchError((Object _) {}));
  }

  // Treffpunkte.

  void _onBoards(List<PluginBoard> next) {
    boards = next;
    final ids = {
      for (final b in next)
        if (b.joined) b.id,
    };
    for (final id in _cardSubs.keys.toList()) {
      if (!ids.contains(id)) {
        _cardSubs.remove(id)?.cancel();
        _cards.remove(id);
        _published.remove(id);
      }
    }
    for (final id in ids) {
      if (_cardSubs.containsKey(id)) continue;
      _cardSubs[id] = host.cards(id).listen((cards) {
        _cards[id] = cards;
        _changed();
        _removeLate(id);
      }, onError: (Object _) {});
      _loadBoard(id);
    }
    _changed();
    if (_withdrawn.isNotEmpty) ids.forEach(_removeLate);
    // Klappt es nicht, versucht es die nächste Änderung wieder.
    publish().catchError((Object _) {});
  }

  /// Holt den Verlauf, bis Profile abgelaufen wären.
  Future<void> _loadBoard(String id) async {
    try {
      for (var page = 0; page < 30 && !_disposed; page++) {
        final oldest = _cards[id]?.firstOrNull?.at;
        if (oldest != null && _now().difference(oldest) > profileLife) return;
        if (await host.loadOlder(id)) return;
      }
    } on PluginException {
      // Was da ist, ist zu sehen.
    }
  }

  /// Wo das eigene Profil stehen kann. Offen lesbare Tafeln zählen nicht.
  List<PluginBoard> get meetingPoints => [
    for (final b in boards)
      if (b.access != BoardAccess.open && b.joined) b,
  ];

  /// Wohin jemand einlädt.
  List<PluginBoard> get invitations => [
    for (final b in boards)
      if (b.access != BoardAccess.open && b.invited) b,
  ];

  /// Treffpunkte, die man selbst betreut und an denen [person] steht.
  List<PluginBoard> moderatedWith(Person person) => [
    for (final b in meetingPoints)
      if (b.canModerate &&
          (_cards[b.id] ?? const []).any((c) => c.sender.id == person.id))
        b,
  ];

  bool get hasMeetingPoint => meetingPoints.isNotEmpty;

  /// Der Ort aus dem Profil ohne Postleitzahl.
  String get suggestedRegion =>
      [
        for (final p in _profiles.values)
          p.place.replaceFirst(RegExp(r'^\S*\d\S*\s+'), ''),
      ].where((p) => p.isNotEmpty).firstOrNull ??
      '';

  /// Hier kommt kein Profil mehr hin.
  final Set<String> _leaving = {};

  /// Nimmt die eigenen Profile mit, bevor es geht. Danach ließen sie sich nicht
  /// mehr entfernen, deshalb wartet es auf eines, das gerade hinausgeht.
  Future<void> leaveMeetingPoint(String boardId) async {
    _leaving.add(boardId);
    try {
      await _publishing;
      for (final mode in Mode.values) {
        final sent = _published[boardId]?.containsKey(mode.name) ?? false;
        // Gesendet heißt noch nicht, dass die Karte hier schon angekommen ist.
        for (var i = 0; sent && i < 25; i++) {
          if (_ownCards(boardId, mode).isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        for (final card in _ownCards(boardId, mode).toList()) {
          await host.remove(boardId, card.id);
        }
        _published[boardId]?.remove(mode.name);
      }
      await host.leaveBoard(boardId);
    } finally {
      _leaving.remove(boardId);
    }
  }

  // Andere Menschen.

  final Map<Mode, List<Person>> _people = {};

  /// Alle, die infrage kommen, auch schon beantwortete. Die besten zuerst.
  List<Person> everyone(Mode mode) => _people[mode] ??= _findPeople(mode);

  /// Das jüngste Profil je Person, noch ohne Vergleich mit dem eigenen.
  Map<String, (PluginCard, Profile)> _newest(Mode mode) {
    final newest = <String, (PluginCard, Profile)>{};
    for (final card in _cards.values.expand((c) => c)) {
      if (card.isOwn || card.kind != 'profile') continue;
      if (card.data['mode'] != mode.name) continue;
      final since = _now().difference(card.at);
      // Eine Karte aus der Zukunft liefe sonst nie ab.
      if (since > profileLife || since < const Duration(days: -1)) continue;
      final known = newest[card.sender.id];
      if (known != null && !card.at.isAfter(known.$1.at)) continue;
      final profile = Profile.parse(card.data);
      if (profile == null) continue;
      // Bei One-Nights gehört ein Bild dazu.
      if (mode == Mode.tonight && card.images.isEmpty) continue;
      newest[card.sender.id] = (card, profile);
    }
    return newest;
  }

  List<Person> _findPeople(Mode mode) {
    if (!hasProfile(mode)) return const [];
    final me = profile(mode);
    final newest = _newest(mode);
    final rarity = rarityAmong(newest.values.map((p) => p.$2));
    return [
      for (final (card, profile) in newest.values)
        if (compare(me, profile, now: _now(), seen: card.at, rarity: rarity)
            case final fit?)
          Person(user: card.sender, profile: profile, card: card, fit: fit),
    ]..sort((a, b) => b.fit.score.compareTo(a.fit.score));
  }

  bool _isDone(Mode mode, String id) =>
      (_passed[mode]?.containsKey(id) ?? false) ||
      (_liked[mode]?.containsKey(id) ?? false) ||
      _interest(mode, id) != null ||
      chatWith(id) != null;

  /// Wen man sich noch ansehen kann.
  List<Person> fresh(Mode mode) => [
    for (final p in everyone(mode))
      if (!_isDone(mode, p.id)) p,
  ];

  bool isLiked(Mode mode, String id) => _liked[mode]?.containsKey(id) ?? false;

  /// Die Vorschläge von heute bei der ernsten Suche, ohne beantwortete.
  ({List<Person> people, String? surprise, int total}) today() {
    final now = _now();
    final key = '${now.year}-${now.month}-${now.day}';
    if (_today['day'] != key || (_today['ids'] as List?)?.isEmpty != false) {
      final (:picks, :surprise) = dailyPicks(
        fresh(Mode.serious),
        count: perDay,
        day: now.year * 1000 + now.month * 50 + now.day,
      );
      _today = {
        'day': key,
        'ids': [for (final p in picks) p.id],
        'surprise': surprise?.id,
      };
      if (picks.isNotEmpty) _save();
    }
    final ids = (_today['ids'] as List).whereType<String>().toList();
    final byId = {for (final p in fresh(Mode.serious)) p.id: p};
    return (
      people: [for (final id in ids) ?byId[id]],
      surprise: _today['surprise'] as String?,
      total: ids.length,
    );
  }

  Future<void> pass(Mode mode, Person person) async {
    (_passed[mode] ??= {})[person.id] = _now().millisecondsSinceEpoch;
    lastPassed = person.id;
    _changed();
    await _save();
  }

  Future<void> undoPass(Mode mode) async {
    _passed[mode]?.remove(lastPassed);
    lastPassed = null;
    _changed();
    await _save();
  }

  // Interesse.

  /// Wer Interesse gezeigt hat und infrage kommt. Zeichen von Leuten ohne
  /// passendes Profil bleiben unsichtbar, ebenso Abgelehnte und Übersprungene:
  /// Ein Nein gilt, auch wenn jemand drängelt.
  List<Interested> interested(Mode mode) {
    final byId = {for (final p in everyone(mode)) p.id: p};
    return [
      for (final signal in _likes(mode).values)
        if (byId[signal.from] case final person?)
          if (chatWith(person.id) == null &&
              !(_passed[mode]?.containsKey(person.id) ?? false))
            Interested(
              signal.id,
              person,
              About.parse(signal.data['about']),
              _short(signal.data['text']),
            ),
    ].reversed.toList();
  }

  int get interestedCount => Mode.values
      .where(hasProfile)
      .fold(0, (sum, m) => sum + interested(m).length);

  /// Von wem es schon eine Meldung gab, als „Art Person“.
  final Set<String> _announced = {};

  /// Meldet neues Interesse. Zeichen von Leuten ohne passendes Profil stören
  /// niemanden.
  void _announce() {
    final waiting = {
      for (final mode in Mode.values)
        if (hasProfile(mode))
          for (final i in interested(mode)) '${mode.name} ${i.person.id}',
    };
    final before = _announced.length;
    _announced.addAll(waiting);
    if (_announced.length == before) return;
    host.notify('Jemand interessiert sich für dich');
    _save();
  }

  static String _short(Object? text) => cleanText(text, maxLikeText);

  /// Das jüngste Zeichen je Person.
  Map<String, PluginSignal> _likes(Mode mode) => {
    for (final s in _signals)
      if (s.kind == 'like' && s.data['mode'] == mode.name) s.from: s,
  };

  PluginSignal? _interest(Mode mode, String id) => _likes(mode)[id];

  /// Das Gespräch mit jemandem, gleich über welche Art es begann.
  PluginChat? chatWith(String id) => chats
      .where((c) => c.peer == id && !c.isRequest && _chatModes[c.id] != null)
      .firstOrNull;

  /// Was man selbst jemandem geschrieben hat, als man Interesse zeigte.
  String greetingTo(String id, Mode mode) => _short(_liked[mode]?[id]?['text']);

  Mode? modeOf(PluginChat chat) => _chatModes[chat.id];

  int get seriousChats =>
      chats.where((c) => _chatModes[c.id] == Mode.serious).length;

  /// Zeigt Interesse. Hat die andere Person das schon getan, beginnt ein
  /// Gespräch, und dessen Kennung kommt zurück.
  Future<String?> like(
    Mode mode,
    Person person, {
    About about = const About(AboutKind.profile),
    String text = '',
  }) async {
    if (!isLive(mode)) {
      throw const PluginException(
        'Dein Profil ist noch nicht sichtbar. Vervollständige es zuerst.',
      );
    }
    if (chatWith(person.id) case final chat?) return chat.id;
    if (mode == Mode.serious && seriousChats >= maxSeriousChats) {
      throw const PluginException(
        'Du führst schon $maxSeriousChats Gespräche. Beende zuerst eines, '
        'damit jeder eine Antwort bekommt.',
      );
    }
    final mine = {'about': about.toJson(), 'text': _short(text)};
    await host.sendSignal(person.id, 'like', {'mode': mode.name, ...mine});
    (_liked[mode] ??= {})[person.id] = mine;
    _passed[mode]?.remove(person.id);
    lastPassed = null;
    final theirs = _interest(mode, person.id);
    if (theirs == null) {
      _changed();
      await _save();
      return null;
    }
    final open = profile(mode).effectiveRule;
    final chatId = await host.startChat(
      person.id,
      first: CardDraft(
        kind: 'match',
        data: {
          'v': 1,
          'mode': mode.name,
          'first': {
            'about': About.parse(theirs.data['about']).toJson(),
            'text': _short(theirs.data['text']),
          },
          'second': mine,
        },
        text: 'Ihr habt euch beide gemeldet.',
        images: [
          if (open == PhotoRule.match)
            for (final p in photos(mode)) NewImage(p),
        ],
      ),
    );
    _chatModes[chatId] = mode;
    if (open == PhotoRule.match) _photosSent.add(chatId);
    await host.forgetSignal(theirs.id);
    _announced.remove('${mode.name} ${person.id}');
    _changed();
    await _save();
    return chatId;
  }

  /// Lehnt ab. Wer Interesse gezeigt hat, erfährt davon nichts.
  Future<void> decline(Mode mode, Interested interested) async {
    (_passed[mode] ??= {})[interested.person.id] =
        _now().millisecondsSinceEpoch;
    await host.forgetSignal(interested.signalId);
    _announced.remove('${mode.name} ${interested.person.id}');
    _changed();
    await _save();
  }

  // Gespräche.

  final Set<String> _busy = {};

  /// Nimmt Gespräche an, wenn man selbst schon Interesse gezeigt hat, und
  /// räumt auf, wenn beide gleichzeitig eines begonnen haben.
  Future<void> _tidyChats() async {
    for (final request in chats.where((c) => c.isRequest).toList()) {
      final peer = request.peer;
      if (peer == null) continue;
      final liked = Mode.values.where((m) => isLiked(m, peer)).toList();
      final mode =
          liked.where((m) => _interest(m, peer) != null).firstOrNull ??
          // Bei mehreren ist offen, welche gemeint ist. Dann gehen auch keine
          // Bilder von selbst hinaus.
          (liked.length == 1 ? liked.single : null);
      final refused =
          liked.isEmpty && _passed.values.any((p) => p.containsKey(peer));
      if ((mode == null && !refused) || !_busy.add(request.id)) continue;
      try {
        if (mode == null) {
          await host.leaveChat(request.id);
          continue;
        }
        final own = chatWith(peer);
        // Beide Seiten behalten dasselbe Gespräch.
        if (own != null && own.id.compareTo(request.id) < 0) {
          await host.leaveChat(request.id);
          continue;
        }
        _chatModes[request.id] = mode;
        await host.acceptChat(request.id);
        if (own != null) await host.leaveChat(own.id);
        if (_interest(mode, peer) case final signal?) {
          await host.forgetSignal(signal.id);
        }
        await _save();
        if (profile(mode).effectiveRule == PhotoRule.match) {
          await sharePhotos(request.id);
        }
        _changed();
      } on PluginException {
        // Die nächste Änderung versucht es wieder.
      } finally {
        _busy.remove(request.id);
      }
    }
  }

  bool photosShared(String chatId) => _photosSent.contains(chatId);

  /// Gibt die eigenen Bilder in einem Gespräch frei.
  Future<void> sharePhotos(String chatId) async {
    final mode = _chatModes[chatId];
    if (mode == null || photos(mode).isEmpty || !_photosSent.add(chatId)) {
      return;
    }
    try {
      await host.post(
        chatId,
        CardDraft(
          kind: 'photos',
          data: const {'v': 1},
          text: 'Meine Bilder',
          images: [for (final p in photos(mode)) NewImage(p)],
        ),
      );
    } catch (_) {
      _photosSent.remove(chatId);
      rethrow;
    }
    _changed();
    await _save();
  }

  /// Verabschiedet sich freundlich und verlässt das Gespräch.
  Future<void> endChat(PluginChat chat, String goodbye) async {
    if (goodbye.trim().isNotEmpty) {
      await host.sendText(chat.id, goodbye.trim());
    }
    await _forget(chat);
    await host.leaveChat(chat.id);
  }

  Future<void> _forget(PluginChat chat) async {
    final mode = _chatModes.remove(chat.id);
    if (chat.peer case final peer? when mode != null) {
      _liked[mode]?.remove(peer);
      (_passed[mode] ??= {})[peer] = _now().millisecondsSinceEpoch;
    }
    _changed();
    await _save();
  }

  /// Meldet ein Profil dem Betreiber des Servers und blockiert die Person.
  /// Wer einen Treffpunkt betreut, schließt sie dort zugleich aus.
  Future<void> report(Person person, String reason) async {
    await host.report(person.card.roomId, person.card.id, reason);
    for (final board in moderatedWith(person)) {
      for (final card in _cards[board.id]!.toList()) {
        if (card.sender.id == person.id) await host.remove(board.id, card.id);
      }
      await host.excludeFromBoard(board.id, person.id);
    }
    await host.block(person.id);
  }

  /// Ob jemand schreibt, bei dem man selbst kein Interesse gezeigt hat. Ein
  /// umgebautes Simul könnte so an der Gegenseitigkeit vorbeikommen.
  bool isUninvited(PluginChat chat) =>
      chat.isRequest &&
      !Mode.values.any((m) => isLiked(m, chat.peer ?? '')) &&
      chat.peer != null;

  /// Wer hinter einem Gespräch steht, falls das Profil noch zu finden ist.
  Person? personIn(PluginChat chat) {
    final mode = _chatModes[chat.id];
    if (mode == null) return null;
    final found = _newest(mode)[chat.peer];
    if (found == null) return null;
    final (card, profile) = found;
    final me = this.profile(mode);
    return Person(
      user: card.sender,
      profile: profile,
      card: card,
      // Auch wenn sich inzwischen etwas geändert hat, das nicht mehr passt.
      fit:
          compare(me, profile, now: _now(), seen: card.at) ??
          Fit(
            score: 0,
            km: switch ((me.area, profile.area)) {
              (final a?, final b?) => a.kmTo(b),
              _ => double.infinity,
            },
            common: commonInterests(me, profile),
          ),
    );
  }

  /// Übernimmt die Art eines Gesprächs aus seiner ersten Karte, etwa auf einem
  /// zweiten Gerät.
  void learnMode(String chatId, Object? value) {
    final mode = Mode.parse(value);
    if (mode == null || _chatModes.containsKey(chatId)) return;
    _chatModes[chatId] = mode;
    _changed();
    _save();
  }
}
