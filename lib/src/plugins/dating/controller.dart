import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart' show Risk, risksIn;
import 'catalog.dart';
import 'danger.dart';
import 'matching.dart';
import 'model.dart';
import 'postings.dart';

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
  List<PluginImage> get photos => card.images.take(maxPhotos).toList();

  /// Sucht unsichtbar: Das Profil kam nur mit dem Interesse und steht an keinem
  /// Treffpunkt.
  bool get isInvisible => card.id.isEmpty;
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

  /// Welches Bild gemeint ist.
  int get photo => int.tryParse(key) ?? 0;

  /// Für „Zu …“.
  String get label => switch (kind) {
    AboutKind.photo => photo == 0 ? 'deinem Bild' : 'deinem ${photo + 1}. Bild',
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

/// Jemand, dem man selbst Interesse gezeigt hat und der noch nicht geantwortet
/// hat.
class Liked {
  const Liked({
    required this.id,
    required this.mode,
    required this.name,
    required this.text,
    this.at,
    this.person,
  });

  final String id;
  final Mode mode;
  final String name;
  final String text;
  final DateTime? at;

  /// Fehlt, wenn das Profil nicht mehr zu finden ist.
  final Person? person;
}

/// Was in einem Gespräch aufgefallen ist.
class Warning {
  const Warning(this.id, this.advice);

  final String id;
  final String advice;
}

const maxLikeText = 500;

/// So lange lässt sich ein Ja beim Wischen zurücknehmen.
const holdFor = Duration(seconds: 4);

/// Mehr trägt ein Zeichen nicht, mit Luft für die Verschlüsselung.
const _maxSignal = 18000;

/// So viele Gespräche dürfen bei der ernsten Suche zugleich offen sein. Das
/// schützt vor Funkstille und vor Überlastung.
const maxSeriousChats = 8;

/// Der Zustand des Plugins für einen [PluginHost]. Was andere nichts angeht,
/// liegt nur in der Ablage dieses Geräts.
class DatingController extends ChangeNotifier {
  DatingController(this.host, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  late final Postings _postings = Postings(this);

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

  /// Angenommene Gespräche, deren erste Karte noch sagen muss, um welche Art es
  /// geht. Erst danach gehen Bilder von selbst hinaus.
  final Set<String> _accepted = {};

  /// Profile von Leuten, die unsichtbar suchen und mit denen man schreibt.
  final Map<String, Map<String, dynamic>> _kept = {};

  /// Auffälliges je Gespräch: Kennung zu dem Zeitpunkt, bis zu dem es
  /// weggetippt ist, sonst 0.
  final Map<String, Map<String, int>> _warnings = {};
  Map<String, dynamic> _today = {};

  /// So viele Vorschläge gibt es bei der ernsten Suche am Tag.
  int perDay = 5;

  List<PluginBoard> boards = const [];
  List<PluginChat> chats = const [];
  List<PluginSignal> _signals = const [];
  final Map<String, List<PluginCard>> _cards = {};
  final Map<String, StreamSubscription<Object?>> _cardSubs = {};
  final List<StreamSubscription<Object?>> _subs = [];
  final Map<String, StreamSubscription<Object?>> _matchSubs = {};
  final Map<String, StreamSubscription<Object?>> _memberSubs = {};
  final Map<String, Map<String, PluginUser>> _members = {};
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
  PluginCard? ownCard(Mode mode) => _postings.ownCard(mode);

  bool hasProfile(Mode mode) => _profiles.containsKey(mode);
  bool isPaused(Mode mode) => (_paused[mode] ?? false) || isVanished(mode);

  /// Macht Pause, weil es an allen Treffpunkten fehlte, ohne dass dieses Gerät
  /// es entfernt hätte.
  bool isVanished(Mode mode) => _postings.vanished.contains(mode);

  /// Stammt gerade von einem anderen eigenen Gerät.
  bool isElsewhere(Mode mode) => _postings.isElsewhere(mode);
  List<Uint8List> photos(Mode mode) => _photos[mode] ?? const [];
  bool isLive(Mode mode) =>
      hasProfile(mode) && !isPaused(mode) && profile(mode).missing.isEmpty;

  // Anfang und Ende.

  Future<void> start() async {
    if (_started) return;
    _started = true;
    host.filterRequests(_showsRequest);
    try {
      await _load();
    } catch (_) {
      // Ein beschädigter Stand soll den Bereich nicht verschließen.
    }
    if (_disposed) return;
    ready = true;
    notifyListeners();
    host.filterRequests(_showsRequest);
    _listen(host.boards(), _onBoards);
    _listen(host.signals(), (signals) {
      _signals = signals;
      _changed();
      _forgetWithdrawn();
      _watchMembers();
    });
    _listen(host.chats(), (chats) {
      this.chats = chats;
      _noteWarnings();
      _changed();
      _learnModes();
      _tidyChats();
    });
  }

  void _listen<T>(Stream<T> stream, void Function(T) use) =>
      _subs.add(stream.listen(use, onError: (Object _) {}));

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // Ein Ja, das noch zurückgenommen werden könnte, gilt als nicht gegeben.
    // Die Person liegt beim nächsten Start wieder im Stapel.
    _held?.timer.cancel();
    host.filterRequests(null);
    _postings.close();
    for (final sub in [
      ..._subs,
      ..._cardSubs.values,
      ..._matchSubs.values,
      ..._memberSubs.values,
    ]) {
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

  /// Zeigt an, was sich an den eigenen Einträgen geändert hat.
  void refresh() => _changed();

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
    // Früher lag nur dieser Teil da, und zwar eine Ebene höher.
    _postings.restore(
      json['postings'] is Map
          ? section('postings')
          : {'published': section('published')},
    );
    if (json['clock'] case final int clock) _clock = clock;
    if (json['photosSent'] case final List<dynamic> sent) {
      _photosSent.addAll(sent.whereType<String>());
    }
    if (json['announced'] case final List<dynamic> known) {
      _announced.addAll(known.whereType<String>());
    }
    if (json['accepted'] case final List<dynamic> accepted) {
      _accepted.addAll(accepted.whereType<String>());
    }
    for (final MapEntry(:key, :value) in section('kept').entries) {
      if (value is Map) _kept['$key'] = Map<String, dynamic>.from(value);
    }
    for (final MapEntry(:key, :value) in section('warnings').entries) {
      if (value is! Map) continue;
      _warnings['$key'] = {
        for (final MapEntry(key: id, value: until) in value.entries)
          if (until is int) '$id': until,
      };
    }
    _today = Map<String, dynamic>.from(section('today'));
  }

  /// Wie spät es beim letzten Speichern war.
  int? _clock;

  /// Nach 60 Tagen darf jemand wieder vorkommen. Gezählt wird nach den Karten
  /// vom Server: Ginge nur die Uhr hier kurz vor, wären sonst alle vergessen.
  void _forgetPassed() {
    final newest = _cards.values
        .expand((c) => c)
        .fold(0, (at, c) => max(at, c.at.millisecondsSinceEpoch));
    if (newest == 0) return;
    final now = min(newest, _now().millisecondsSinceEpoch);
    final jump = now - (_clock ?? now);
    // Nur vorwärts: Nach dem Start sind vielleicht erst alte Karten geladen.
    _clock = max(_clock ?? now, now);
    // Ging die Uhr nach und stimmt jetzt wieder, zählt die Zeit dazwischen
    // nicht. Wer lange nicht hier war, behält sein Nein so etwas länger.
    final isJump = jump > const Duration(days: 30).inMilliseconds;
    final old = now - const Duration(days: 60).inMilliseconds;
    for (final passed in _passed.values) {
      if (isJump) {
        passed.updateAll((_, at) => max(at, min(at + jump, now)));
      }
      passed.removeWhere((_, at) => at < old);
    }
  }

  Future<void> save() {
    _forgetPassed();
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
      'clock': ?_clock,
      'photosSent': _photosSent.toList(),
      'postings': _postings.toJson(),
      'today': _today,
      'announced': _announced.toList(),
      'accepted': _accepted.toList(),
      'kept': _kept,
      'warnings': _warnings,
    });
  }

  Future<void> open(DateTime born) async {
    this.born = born;
    notifyListeners();
    await save();
  }

  Future<void> choose(Mode mode) async {
    this.mode = mode;
    lastPassed = null;
    _changed();
    await save();
  }

  Future<void> setPerDay(int count) async {
    perDay = count;
    _today = {};
    _changed();
    await save();
  }

  // Das eigene Profil.

  Future<void> saveProfile(Profile profile, {List<Uint8List>? photos}) async {
    final mode = profile.mode;
    if (photos != null) {
      _photos[mode] = photos;
      await host.write('photos.${mode.name}', [
        for (final p in photos) base64Encode(p),
      ]);
      _postings.outdate(mode);
    }
    _profiles[mode] = profile;
    final invisible = profile.isInvisible;
    if (!isPaused(mode)) _postings.claim(mode);
    if (mode == Mode.serious) _today = {};
    _changed();
    await save();
    // An allen Treffpunkten verschwindet, was dort bisher stand.
    invisible ? await _postings.withdraw(mode) : await _postings.publish();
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
    _postings.vanished.remove(mode);
    if (!paused) _postings.claim(mode);
    _changed();
    await save();
    paused || profile(mode).isInvisible
        ? await _postings.withdraw(mode)
        : await _postings.publish();
  }

  /// Entfernt ein Profil überall, wo Simul es entfernen kann. Vom Gerät ist es
  /// auch dann weg, wenn gerade kein Treffpunkt zu erreichen ist.
  Future<void> deleteProfile(Mode mode) async {
    _profiles.remove(mode);
    _photos.remove(mode);
    _passed.remove(mode);
    _liked.remove(mode);
    _paused.remove(mode);
    _postings.vanished.remove(mode);
    await host.write('photos.${mode.name}', null);
    _changed();
    await _postings.withdraw(mode);
  }

  /// Ob das Profil dieser Art an diesem Treffpunkt stehen soll. Alle Profile
  /// tragen dieselbe Matrix-ID; wer nicht will, dass jemand sie in Verbindung
  /// bringt, trennt sie nach Treffpunkten.
  bool isShownAt(String boardId, Mode mode) =>
      _postings.isShownAt(boardId, mode);

  Future<void> setShownAt(String boardId, Mode mode, bool shown) =>
      _postings.setShownAt(boardId, mode, shown);

  /// Neue Treffpunkte, an denen private Kontakte sind, mit deren Zahl. Dort
  /// steht noch nichts, bis der Nutzer zustimmt.
  Map<String, int> get waitingForConsent => _postings.waiting;
  int contactsAt(String boardId) => _postings.contactsAt(boardId);
  Future<void> consentTo(String boardId) => _postings.confirm(boardId);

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
        _memberSubs.remove(id)?.cancel();
        _cards.remove(id);
        _members.remove(id);
        _postings.forgetBoard(id);
      }
    }
    for (final id in ids) {
      if (_cardSubs.containsKey(id)) continue;
      _cardSubs[id] = host.cards(id).listen((cards) {
        _cards[id] = cards;
        _changed();
        _postings.onCards(id, cards);
      }, onError: (Object _) {});
      _loadBoard(id);
    }
    _changed();
    _watchMembers();
    // Klappt es nicht, versucht es die nächste Änderung wieder.
    _postings.publish().catchError((Object _) {});
  }

  /// Holt den Verlauf, bis Profile abgelaufen wären.
  Future<void> _loadBoard(String id) async {
    try {
      for (var page = 0; page < 30 && !_disposed; page++) {
        final oldest = _cards[id]?.firstOrNull?.at;
        if (oldest != null && _now().difference(oldest) > profileLife) break;
        if (await host.loadOlder(id)) break;
      }
      await _postings.onLoaded(id);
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

  /// Verlässt einen Treffpunkt und nimmt die eigenen Profile mit.
  Future<void> leaveMeetingPoint(String boardId) => _postings.leave(boardId);

  // Andere Menschen.

  final Map<Mode, List<Person>> _people = {};

  /// Alle, die infrage kommen, auch schon beantwortete. Die besten zuerst.
  List<Person> everyone(Mode mode) => _people[mode] ??= _findPeople(mode);

  bool _isCurrent(DateTime at) {
    final since = _now().difference(at);
    // Eine Karte aus der Zukunft liefe sonst nie ab.
    return since <= profileLife && since >= const Duration(days: -1);
  }

  /// Das jüngste Profil je Person, noch ohne Vergleich mit dem eigenen.
  Map<String, (PluginCard, Profile)> _newest(Mode mode) {
    final newest = <String, (PluginCard, Profile)>{};
    for (final card in _cards.values.expand((c) => c)) {
      if (card.isOwn || card.kind != 'profile') continue;
      if (card.data['mode'] != mode.name || !_isCurrent(card.at)) continue;
      final known = newest[card.sender.id];
      if (known != null && !card.at.isAfter(known.$1.at)) continue;
      final profile = Profile.parse(card.data);
      if (profile == null) continue;
      // Bei One-Nights gehört ein Bild dazu.
      if (mode == Mode.tonight && card.images.isEmpty) continue;
      newest[card.sender.id] = (card, profile);
    }
    // Wer am Treffpunkt steht, sucht nicht unsichtbar.
    for (final signal in _likes(mode).values) {
      if (newest.containsKey(signal.from)) continue;
      if (_readSignal(signal) case final found?) newest[signal.from] = found;
    }
    return newest;
  }

  /// Das Profil von jemandem, der unsichtbar sucht. Es zählt nur, wenn die
  /// Person Mitglied eines gemeinsamen Treffpunkts ist, sonst könnte jeder, der
  /// die Matrix-ID kennt, hier auftauchen.
  (PluginCard, Profile)? _readSignal(PluginSignal signal) {
    final data = signal.data['profile'];
    if (data is! Map || !_isCurrent(signal.at)) return null;
    for (final MapEntry(key: board, value: members) in _members.entries) {
      if (members[signal.from] case final user?) {
        return _readKept(user, board, Map.from(data), signal.at);
      }
    }
    return null;
  }

  (PluginCard, Profile)? _readKept(
    PluginUser user,
    String board,
    Map<String, dynamic> data,
    DateTime at,
  ) {
    final profile = Profile.parse(data);
    // Bei One-Nights sind Bilder sofort zu sehen, hier fehlen sie.
    if (profile == null || profile.mode == Mode.tonight) return null;
    return (
      PluginCard(
        id: '',
        roomId: board,
        kind: 'profile',
        data: data,
        text: '',
        sender: user,
        at: at,
      ),
      profile,
    );
  }

  /// Liest die Mitglieder erst, wenn sich jemand unsichtbar gemeldet hat.
  void _watchMembers() {
    if (!_signals.any((s) => s.kind == 'like' && s.data['profile'] is Map)) {
      return;
    }
    for (final board in meetingPoints) {
      _memberSubs[board.id] ??= host.members(board.id).listen((members) {
        _members[board.id] = {
          for (final m in members)
            if (!m.isOwn && !m.invited) m.user.id: m.user,
        };
        _changed();
      }, onError: (Object _) {});
    }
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
      _isPassed(mode, id) ||
      isLiked(mode, id) ||
      (_held?.mode == mode && _held?.person.id == id) ||
      _sending.contains('${mode.name} $id') ||
      _interest(mode, id) != null ||
      chatWith(id) != null;

  bool _isPassed(Mode mode, String id) =>
      _passed[mode]?.containsKey(id) ?? false;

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
      if (picks.isNotEmpty) save();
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
    _pass(mode, person.id);
    lastPassed = person.id;
    _changed();
    await save();
  }

  void _pass(Mode mode, String id) =>
      (_passed[mode] ??= {})[id] = _now().millisecondsSinceEpoch;

  Future<void> undoPass(Mode mode) async {
    _passed[mode]?.remove(lastPassed);
    lastPassed = null;
    _changed();
    await save();
  }

  // Interesse.

  ({Mode mode, Person person, Timer timer, Completer<String?> done})? _held;

  /// Ein Ja, das gerade hinausgeht, als „Art Person“.
  final Set<String> _sending = {};

  /// Wem gerade ein Ja gilt, das sich noch zurücknehmen lässt.
  Person? get held => _held?.person;

  /// Zeigt Interesse nach [holdFor], solange lässt es sich mit [undo]
  /// zurücknehmen. Wer schon das nächste Ja gibt, nimmt das vorige nicht mehr
  /// zurück. Endet die App vorher, ist es verworfen.
  Future<String?> hold(Mode mode, Person person) {
    _release();
    final done = Completer<String?>();
    _held = (
      mode: mode,
      person: person,
      timer: Timer(holdFor, _release),
      done: done,
    );
    lastPassed = null;
    _changed();
    return done.future;
  }

  void _release() {
    final held = _held;
    if (held == null) return;
    held.timer.cancel();
    _held = null;
    final key = '${held.mode.name} ${held.person.id}';
    _sending.add(key);
    held.done.complete(
      like(held.mode, held.person).whenComplete(() {
        _sending.remove(key);
        _changed();
      }),
    );
  }

  bool canUndo(Mode mode) => _held?.mode == mode || lastPassed != null;

  /// Nimmt das letzte Ja oder Nein zurück.
  Future<void> undo(Mode mode) async {
    final held = _held;
    if (held == null || held.mode != mode) return undoPass(mode);
    held.timer.cancel();
    _held = null;
    held.done.complete(null);
    _changed();
  }

  /// Wer Interesse gezeigt hat und infrage kommt. Zeichen von Leuten ohne
  /// passendes Profil bleiben unsichtbar, ebenso Abgelehnte und Übersprungene:
  /// Ein Nein gilt, auch wenn jemand drängelt.
  List<Interested> interested(Mode mode) {
    final byId = {for (final p in everyone(mode)) p.id: p};
    return [
      for (final signal in _likes(mode).values)
        if (byId[signal.from] case final person?)
          if (chatWith(person.id) == null && !_isPassed(mode, person.id))
            Interested(
              signal.id,
              person,
              _aboutMe(mode, signal.data['about']),
              _short(signal.data['text']),
            ),
    ].reversed.toList();
  }

  int get interestedCount => Mode.values
      .where(hasProfile)
      .fold(0, (sum, m) => sum + interested(m).length);

  /// Worauf sich jemand bezieht. Nennt er etwas, das nicht im eigenen Profil
  /// steht, gilt es dem ganzen: Sonst ließe sich dort beliebiger Text zeigen.
  About _aboutMe(Mode mode, Object? json) {
    final about = About.parse(json);
    final me = profile(mode);
    final known = switch (about.kind) {
      AboutKind.photo => about.photo >= 0 && about.photo < me.photoCount,
      AboutKind.prompt => me.prompts.containsKey(about.key),
      AboutKind.interest => me.interests.any(
        (i) => i.key == about.key.toLowerCase(),
      ),
      AboutKind.profile => true,
    };
    return known ? about : const About(AboutKind.profile);
  }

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
    save();
  }

  static String _short(Object? text) => cleanText(text, maxLikeText);

  /// Das jüngste Zeichen je Person, ohne zurückgezogene.
  Map<String, PluginSignal> _likes(Mode mode) {
    final likes = <String, PluginSignal>{};
    for (final s in _signals) {
      if (s.data['mode'] != mode.name) continue;
      if (s.kind == 'like') likes[s.from] = s;
      if (s.kind == 'unlike') likes.remove(s.from);
    }
    return likes;
  }

  /// Räumt Zurückgezogenes vom Gerät.
  void _forgetWithdrawn() {
    for (final (i, unlike) in _signals.indexed.toList()) {
      if (unlike.kind != 'unlike') continue;
      for (final s in _signals.take(i + 1).toList()) {
        if (s.from == unlike.from && s.data['mode'] == unlike.data['mode']) {
          host.forgetSignal(s.id);
        }
      }
    }
  }

  PluginSignal? _interest(Mode mode, String id) => _likes(mode)[id];

  /// Das Gespräch mit jemandem, gleich über welche Art es begann.
  PluginChat? chatWith(String id) =>
      chats.where((c) => c.peer == id && !c.isRequest).firstOrNull;

  /// Was man selbst jemandem geschrieben hat, als man Interesse zeigte.
  String greetingTo(String id, Mode mode) => _short(_liked[mode]?[id]?['text']);

  /// Wem man selbst Interesse gezeigt hat und wer noch nicht geantwortet hat,
  /// das Neueste zuerst.
  List<Liked> sentLikes(Mode mode) {
    final newest = _newest(mode);
    final byId = {for (final p in everyone(mode)) p.id: p};
    return [
      for (final MapEntry(key: id, value: like)
          in (_liked[mode] ?? const <String, Map<String, dynamic>>{}).entries)
        if (chatWith(id) == null)
          Liked(
            id: id,
            mode: mode,
            name: newest[id]?.$2.name ?? cleanText(like['name'] ?? id, 60),
            text: _short(like['text']),
            at: switch (like['at']) {
              final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
              _ => null,
            },
            person: byId[id],
          ),
    ].reversed.toList();
  }

  /// Nimmt gezeigtes Interesse zurück. Ob das Gegenüber es schon gesehen hat,
  /// lässt sich nicht sagen.
  Future<void> withdrawLike(Liked liked) async {
    await host.sendSignal(liked.id, 'unlike', {'mode': liked.mode.name});
    _liked[liked.mode]?.remove(liked.id);
    _pass(liked.mode, liked.id);
    _changed();
    await save();
  }

  Mode? modeOf(PluginChat chat) => _chatModes[chat.id];

  int get seriousChats =>
      chats.where((c) => _chatModes[c.id] == Mode.serious).length;

  /// Was mit dem Zeichen hinausgeht, wenn man unsichtbar sucht.
  Map<String, dynamic> _profileFor(Mode mode, Map<String, dynamic> rest) {
    final data = profile(mode).toCard();
    bool fits() =>
        utf8.encode(jsonEncode({...rest, 'profile': data})).length <=
        _maxSignal;
    if (!fits()) data.remove('veil');
    if (!fits()) {
      throw const PluginException(
        'Dein Profil ist zu lang, um es unsichtbar mitzusenden. Kürze ein '
        'paar Texte.',
      );
    }
    return data;
  }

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
    final sent = <String, dynamic>{'mode': mode.name, ...mine};
    await host.sendSignal(person.id, 'like', {
      ...sent,
      if (profile(mode).isInvisible) 'profile': _profileFor(mode, sent),
    });
    (_liked[mode] ??= {})[person.id] = {
      ...mine,
      'name': person.profile.name,
      'at': _now().millisecondsSinceEpoch,
    };
    _passed[mode]?.remove(person.id);
    lastPassed = null;
    final theirs = _interest(mode, person.id);
    if (theirs == null) {
      _changed();
      await save();
      return null;
    }
    if (person.isInvisible) {
      _kept[person.id] = {
        'data': person.card.data,
        'board': person.card.roomId,
        'name': person.user.name,
        'at': person.card.at.millisecondsSinceEpoch,
      };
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
    _noteText(chatId, _short(theirs.data['text']));
    await host.forgetSignal(theirs.id);
    _announced.remove('${mode.name} ${person.id}');
    _changed();
    await save();
    return chatId;
  }

  /// Lehnt ab. Wer Interesse gezeigt hat, erfährt davon nichts.
  Future<void> decline(Mode mode, Interested interested) async {
    _pass(mode, interested.person.id);
    await host.forgetSignal(interested.signalId);
    _announced.remove('${mode.name} ${interested.person.id}');
    _changed();
    await save();
  }

  // Gespräche.

  final Set<String> _busy = {};

  List<Mode> _likedModes(String? id) => [
    for (final mode in Mode.values)
      if (id != null && isLiked(mode, id)) mode,
  ];

  /// Ein Gespräch beginnt erst bei beidseitigem Interesse. Wer ohne eigenes Ja
  /// anfragt, erscheint deshalb nicht; ein umgebautes Simul könnte das sonst
  /// umgehen. Die übrigen Anfragen nimmt [_tidyChats] von selbst an.
  bool _showsRequest(PluginChat request) =>
      _likedModes(request.peer).isNotEmpty;

  /// Nimmt Gespräche an, wenn man selbst schon Interesse gezeigt hat, und
  /// räumt auf, wenn beide gleichzeitig eines begonnen haben.
  Future<void> _tidyChats() async {
    for (final request in chats.where((c) => c.isRequest).toList()) {
      final peer = request.peer;
      if (peer == null || request.isGroup) continue;
      final liked = _likedModes(peer);
      final refused =
          liked.isEmpty && _passed.values.any((p) => p.containsKey(peer));
      if ((liked.isEmpty && !refused) || !_busy.add(request.id)) continue;
      try {
        if (liked.isEmpty) {
          await host.leaveChat(request.id);
          continue;
        }
        final own = chatWith(peer);
        // Beide Seiten behalten dasselbe Gespräch.
        if (own != null && own.id.compareTo(request.id) < 0) {
          await host.leaveChat(request.id);
          continue;
        }
        _accepted.add(request.id);
        await save();
        await host.acceptChat(request.id);
        if (own != null) await host.leaveChat(own.id);
        for (final mode in liked) {
          if (_interest(mode, peer) case final signal?) {
            if (_readSignal(signal) case (final card, _)?) {
              _kept[peer] = {
                'data': card.data,
                'board': card.roomId,
                'name': card.sender.name,
                'at': card.at.millisecondsSinceEpoch,
              };
            }
            await host.forgetSignal(signal.id);
          }
        }
        await save();
        _changed();
        _learnModes();
      } on PluginException {
        // Die nächste Änderung versucht es wieder.
      } finally {
        _busy.remove(request.id);
      }
    }
  }

  /// Liest aus der ersten Karte, um welche Art es in einem Gespräch geht.
  void _learnModes() {
    final open = {
      for (final c in chats)
        if (!c.isRequest && !c.isGroup && c.peer != null)
          if (!_chatModes.containsKey(c.id) || _accepted.contains(c.id))
            c.id: c,
    };
    for (final id in _matchSubs.keys.toList()) {
      if (!open.containsKey(id)) _matchSubs.remove(id)?.cancel();
    }
    for (final MapEntry(key: id, value: chat) in open.entries) {
      if (_matchSubs.containsKey(id)) continue;
      _matchSubs[id] = host
          .cards(id)
          .listen((cards) => _readMatch(chat, cards), onError: (Object _) {});
      unawaited(_loadMatch(id));
    }
  }

  /// Die erste Karte eines langen Gesprächs ist auf einem weiteren Gerät noch
  /// nicht geladen.
  Future<void> _loadMatch(String chatId) async {
    try {
      for (var page = 0; page < 10 && !_disposed; page++) {
        if (!_matchSubs.containsKey(chatId)) return;
        if (await host.loadOlder(chatId)) return;
      }
    } on PluginException {
      // Beim nächsten Start noch einmal.
    }
  }

  Future<void> _readMatch(PluginChat chat, List<PluginCard> cards) async {
    // Geändertes zählt nicht: Die Karte behielte dabei ihren Platz.
    final match = cards
        .where((c) => c.kind == 'match' && !c.edited && !c.pending)
        .firstOrNull;
    final named = Mode.parse(match?.data['mode']);
    if (named == null) return;
    _matchSubs.remove(chat.id)?.cancel();
    final liked = _likedModes(chat.peer);
    // Nennt das Gegenüber eine andere Art als die, in der man es angeschrieben
    // hat, gilt die eigene, und von selbst gehen keine Bilder hinaus.
    final mode = match!.isOwn || liked.isEmpty || liked.contains(named)
        ? named
        : liked.first;
    learnMode(chat.id, mode.name);
    _noteText(chat.id, switch (match.data['second']) {
      final Map<dynamic, dynamic> second when !match.isOwn => _short(
        second['text'],
      ),
      _ => '',
    });
    if (!_accepted.contains(chat.id)) return;
    try {
      if (liked.contains(named) &&
          profile(named).effectiveRule == PhotoRule.match) {
        await sharePhotos(chat.id);
      }
      _accepted.remove(chat.id);
      await save();
    } on PluginException {
      // Beim nächsten Start noch einmal.
    }
  }

  /// Merkt sich die Art eines Gesprächs.
  void learnMode(String chatId, Object? value) {
    final mode = Mode.parse(value);
    if (mode == null || _chatModes.containsKey(chatId)) return;
    _chatModes[chatId] = mode;
    _changed();
    save();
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
    await save();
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
    _warnings.remove(chat.id);
    _accepted.remove(chat.id);
    if (chat.peer case final peer?) {
      _kept.remove(peer);
      final liked = _likedModes(peer);
      for (final m in {?mode, ...liked}) {
        _liked[m]?.remove(peer);
        _pass(m, peer);
      }
    }
    _changed();
    await save();
  }

  /// Blockiert die Person und meldet ihr Profil dem Betreiber des Servers. Wer
  /// einen Treffpunkt betreut, schließt sie dort zugleich aus. Der Schutz kommt
  /// zuerst und hängt nicht an der Meldung. Liefert, was gelungen ist.
  Future<String> report(Person person, String reason) async {
    final moderated = {
      for (final board in moderatedWith(person))
        board: [
          for (final card in _cards[board.id]!)
            if (card.sender.id == person.id) card.id,
        ],
    };
    Future<bool> tried(Future<void> Function() action) async {
      try {
        // Blockieren soll nicht an einer hängenden Leitung scheitern.
        await action().timeout(const Duration(seconds: 15));
        return true;
      } on PluginException {
        return false;
      } on TimeoutException {
        return false;
      }
    }

    // Erst melden und entfernen: Danach findet der Server von Blockierten
    // nichts mehr. Blockiert wird in jedem Fall.
    final reported =
        !person.isInvisible &&
        await tried(
          () => host.report(person.card.roomId, person.card.id, reason),
        );
    var excluded = true;
    for (final MapEntry(key: board, value: cards) in moderated.entries) {
      if (!await tried(() => host.excludeFromBoard(board.id, person.id))) {
        excluded = false;
      }
      // Alle zusammen in einer Frist, sonst hielten viele Karten es auf.
      final removed = await tried(() async {
        for (final card in cards) {
          await host.remove(board.id, card);
        }
      });
      if (!removed) excluded = false;
    }
    final talks = [
      for (final chat in chats)
        if (chat.peer == person.id) chat.id,
    ];
    await host.block(person.id);
    for (final chat in talks) {
      await tried(() => host.leaveChat(chat));
    }
    for (final mode in Mode.values) {
      _liked[mode]?.remove(person.id);
      if (_interest(mode, person.id) case final signal?) {
        await host.forgetSignal(signal.id);
      }
    }
    _pass(person.profile.mode, person.id);
    _kept.remove(person.id);
    _changed();
    await save();
    return [
      reported
          ? 'Blockiert und gemeldet.'
          : person.isInvisible
          ? 'Blockiert. Melden lässt sich nur, was an einem Treffpunkt steht.'
          : 'Blockiert. Die Meldung kam nicht an.',
      if (!excluded) 'Ausschließen hat nicht überall geklappt.',
    ].join(' ');
  }

  /// Wer hinter einem Gespräch steht, falls das Profil noch zu finden ist.
  Person? personIn(PluginChat chat) {
    final mode = _chatModes[chat.id];
    final peer = chat.peer;
    if (mode == null || peer == null) return null;
    final found = _newest(mode)[peer] ?? _keptOf(peer, mode);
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

  (PluginCard, Profile)? _keptOf(String peer, Mode mode) {
    final kept = _kept[peer];
    if (kept == null || kept['data'] is! Map) return null;
    final found = _readKept(
      PluginUser(id: peer, name: '${kept['name']}'),
      '${kept['board']}',
      Map.from(kept['data'] as Map),
      DateTime.fromMillisecondsSinceEpoch((kept['at'] as int?) ?? 0),
    );
    return found?.$2.mode == mode ? found : null;
  }

  // Warnungen.

  static const _risks = {Risk.code, Risk.remote, Risk.papers, Risk.link};

  /// Was in [text] auffällt, das Schwerste zuerst.
  static List<Warning> warningsIn(String? text) => [
    if (dangerIn(text) case final danger?) Warning(danger.name, danger.advice),
    for (final risk in risksIn(text ?? '', _risks))
      Warning(risk.name, risk.advice),
  ];

  void _noteWarnings() {
    var changed = false;
    for (final chat in chats) {
      if (chat.isRequest || chat.lastIsOwn) continue;
      if (_noteText(chat.id, chat.lastText, chat.lastAt)) changed = true;
    }
    if (changed) save();
  }

  /// Merkt sich, was auffällt. Nach „ok?“ ist die Warnung sonst wieder weg.
  bool _noteText(String chatId, String? text, [DateTime? at]) {
    var changed = false;
    for (final warning in warningsIn(text)) {
      final known = _warnings[chatId]?[warning.id];
      // Weggetippt gilt für das, was da schon geschrieben war.
      final isNew =
          known == null ||
          (known > 0 && at != null && at.millisecondsSinceEpoch > known);
      if (!isNew) continue;
      (_warnings[chatId] ??= {})[warning.id] = 0;
      changed = true;
    }
    return changed;
  }

  /// Das Schwerste, was in einem Gespräch auffiel und nicht weggetippt ist.
  Warning? warningIn(PluginChat chat) {
    final open = _warnings[chat.id] ?? const {};
    return [
      for (final danger in Danger.values)
        if (open[danger.name] == 0) Warning(danger.name, danger.advice),
      for (final risk in _risks)
        if (open[risk.name] == 0) Warning(risk.name, risk.advice),
    ].firstOrNull;
  }

  Future<void> dismissWarning(PluginChat chat, Warning warning) async {
    _warnings[chat.id]?[warning.id] = max(
      1,
      (chat.lastAt ?? _now()).millisecondsSinceEpoch,
    );
    _changed();
    await save();
  }
}
