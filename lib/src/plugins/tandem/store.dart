import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'profile.dart';
import 'session.dart';
import 'tasks.dart';
import 'words.dart';

/// Eine Notiz nach dem Üben. Bleibt auf dem Gerät.
typedef Practice = ({DateTime at, Map<String, int> minutes, String note});

class TandemStore extends AreaStore {
  TandemStore(super.host);

  static final slot = StoreSlot(TandemStore.new);
  static TandemStore of(PluginHost host) => slot.of(host);

  /// Das eigene Profil. `null`, solange es keines gibt.
  Profile? profile;
  bool paused = false;
  List<Word> words = const [];
  List<Practice> log = const [];

  /// Ob der Sprachwechsel gemeldet wird.
  bool announces = true;
  Drill drill = Drill.read;

  /// Ob die Ablage gelesen ist. Vorher weiß niemand, was da ist, und nichts wird
  /// geschrieben.
  bool loaded = false;

  /// Zählt die Fassungen des Profils. Eine Uhr taugt dafür nicht, sie kann
  /// falsch gehen.
  int _version = 0;

  /// Tafeln, auf denen die jetzige Fassung steht.
  final _placed = <String>{};

  /// Je Tafel: Eigene Profile vor dieser Fassung müssen weg. Bleibt gespeichert,
  /// bis es geschehen ist, auch über einen Neustart und ohne Netz.
  final _outdated = <String, int>{};

  @override
  Future<void> restore() async {
    final json = await host.read('profile');
    final mine = json is! Map<String, dynamic>
        ? null
        : Profile.of(
            PluginCard(
              id: '',
              roomId: '',
              kind: profileKind,
              data: json,
              text: '',
              sender: host.me,
              at: now,
            ),
          );
    final hidden = await host.read('paused') == true;
    final placed = switch (await host.read('placed')) {
      final List<dynamic> ids => ids.whereType<String>(),
      _ => const <String>[],
    };
    final outdated = switch (await host.read('outdated')) {
      final Map<dynamic, dynamic> all => {
        for (final id in all.keys.whereType<String>()) id: ?all.whole(id),
      },
      _ => const <String, int>{},
    };
    final version = switch (await host.read('version')) {
      final int n => n,
      _ => 0,
    };
    final all = switch (await host.read('words')) {
      final List<dynamic> all => [for (final json in all) ?Word.fromJson(json)],
      _ => const <Word>[],
    };
    final log = switch (await host.read('log')) {
      final List<dynamic> all => [
        for (final json in all.whereType<Map<dynamic, dynamic>>())
          if (json.time('at') case final at?)
            (
              at: at,
              minutes: {
                for (final code
                    in json.child('minutes').keys.whereType<String>())
                  if (languages.containsKey(code))
                    code: ?json.child('minutes').whole(code, max: 600),
              },
              note: json.text('note', 1000),
            ),
      ],
      _ => const <Practice>[],
    };
    final quiet = await host.read('quiet') == true;
    final planned = switch (await host.read('planned')) {
      final Map<dynamic, dynamic> all => {
        for (final id in all.keys.whereType<String>()) id: ?all.time(id),
      },
      _ => const <String, DateTime>{},
    };
    final way = {'drill': await host.read('drill')}.pick('drill', Drill.values);

    profile = mine;
    paused = hidden;
    _version = version;
    _placed
      ..clear()
      ..addAll(placed);
    _outdated
      ..clear()
      ..addAll(outdated);
    words = all;
    this.log = log;
    announces = !quiet;
    _planned
      ..clear()
      ..addAll(planned);
    drill = way ?? Drill.read;
    loaded = true;
  }

  void _check() {
    if (!loaded) {
      throw const PluginException(
        'Deine Daten sind noch nicht geladen. Versuch es gleich noch einmal.',
      );
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  static int _versionOf(PluginCard card) => card.data.whole('version') ?? 0;

  @override
  bool keepsAlive(PluginCard card) =>
      loaded &&
      !paused &&
      card.kind == profileKind &&
      _versionOf(card) >= (_outdated[card.roomId] ?? 0) &&
      (Profile.of(card)?.isOpen(now) ?? false);

  /// Ein Profil je Person, das jüngste.
  List<Entry<Profile>> get _people {
    final seen = <String>{};
    return [
      for (final person in entries(profileKind, Profile.of))
        if (!person.isOwn && seen.add(person.sender.id))
          if (person.value.adult && person.value.isOpen(now)) person,
    ];
  }

  /// Wer passt, die Besten zuerst.
  List<(Entry<Profile>, Match)> get matches {
    final me = _me;
    if (me == null) return const [];
    return [
      for (final person in _people)
        if (Match.of(me, person.value) case final match?) (person, match),
    ]..sort((a, b) => Match.compare(a.$2, b.$2));
  }

  /// Das eigene Profil mit der Uhr, die gerade gilt.
  Profile? get _me => profile?.copyWith(offset: now.timeZoneOffset.inMinutes);

  Entry<Profile>? person(String userId) =>
      _people.where((p) => p.sender.id == userId).firstOrNull;

  PluginChat? chatWith(String userId) =>
      chats.where((c) => !c.isGroup && c.peer == userId).firstOrNull;

  // Das eigene Profil.

  bool get isExpired => profile != null && !profile!.isOpen(now);

  /// Ob andere das Profil sehen sollen.
  bool get isShown =>
      profile != null && profile!.adult && !paused && !isExpired;

  Iterable<PluginBoard> get _targets =>
      // Offen lesbare Tafeln sind für Profile tabu.
      boards.where((b) => b.access != BoardAccess.open);

  /// Es ist noch nicht auf allen Tafeln angekommen.
  bool get isArriving =>
      isShown && _targets.any((b) => !_placed.contains(b.id));

  /// Es soll weg, steht aber vielleicht noch irgendwo.
  bool get isLeaving =>
      !isShown && boards.any((b) => _outdated.containsKey(b.id));

  Iterable<Entry<Profile>> get _ownShown =>
      entries(profileKind, Profile.of).where(
        (e) => e.isOwn && e.value.isOpen(now) && !_removed.contains(e.card.id),
      );

  /// Ein Profil, das ein anderes eigenes Gerät eingestellt hat, während es hier
  /// keines gibt oder es verborgen ist.
  Profile? get elsewhere =>
      !loaded || isShown || isLeaving ? null : _ownShown.firstOrNull?.value;

  /// Es sollte zu sehen sein, steht aber nirgends mehr, vermutlich weil ein
  /// anderes eigenes Gerät es entfernt hat.
  bool get isMissing =>
      isShown &&
      !isArriving &&
      _syncing == null &&
      !isLoading &&
      !hasOlder &&
      _targets.isNotEmpty &&
      _ownShown.isEmpty;

  /// Entfernt das Profil überall, auch das von einem anderen eigenen Gerät.
  Future<void> withdraw() =>
      profile == null ? deleteProfile() : setPaused(true);

  Future<void> saveProfile(Profile value) async {
    _check();
    final next = value.copyWith(
      until: now.add(const Duration(days: Profile.days)),
      offset: now.timeZoneOffset.inMinutes,
    );
    final version = _nextVersion;
    // Erst alles ablegen, dann senden: Endet Simul dazwischen, geht es weiter.
    // Solange es als verborgen gilt, geht nichts Halbes hinaus.
    await host.write('paused', true);
    await host.write('version', version);
    await _writeOutdated({
      ..._outdated,
      for (final board in boards) board.id: version,
    });
    await host.write('placed', null);
    await host.write('profile', next.toData());
    await host.write('paused', null);
    _version = version;
    _placed.clear();
    profile = next;
    paused = false;
    notifyListeners();
    await _sync();
  }

  /// Verbirgt das Profil auf allen Tafeln oder zeigt es wieder.
  Future<void> setPaused(bool value) async {
    if (!value) return saveProfile(profile!);
    _check();
    await host.write('paused', true);
    paused = true;
    await _withdraw();
  }

  Future<void> deleteProfile() async {
    _check();
    // Bleibt Simul mittendrin stehen, ist das Profil wenigstens verborgen.
    await host.write('paused', true);
    paused = true;
    await _withdraw(
      also: () async {
        await host.write('profile', null);
        profile = null;
        await host.write('paused', null);
        paused = false;
      },
    );
  }

  Future<void> _withdraw({Future<void> Function()? also}) async {
    final version = _nextVersion;
    await _writeOutdated({
      ..._outdated,
      for (final id in _placed) id: version,
      for (final board in boards) board.id: version,
    });
    await host.write('version', version);
    _version = version;
    await host.write('placed', null);
    _placed.clear();
    await also?.call();
    notifyListeners();
    await _sync();
  }

  /// Das eigene Profil verschwindet überall, sonst wäre es auf den übrigen
  /// Tafeln noch da, obwohl jemand es gerade entfernt hat.
  @override
  Future<void> removeCard(PluginCard card) async {
    if (!card.isOwn || card.kind != profileKind || profile == null) {
      return super.removeCard(card);
    }
    await setPaused(true);
    if (isLeaving) {
      throw const PluginException('Dein Profil wird noch entfernt.');
    }
  }

  /// Höher als alles, was dieses oder ein anderes eigenes Gerät gesendet hat.
  int get _nextVersion =>
      [
        _version,
        for (final card in cards)
          if (card.isOwn && card.kind == profileKind) _versionOf(card),
      ].reduce((a, b) => a > b ? a : b) +
      1;

  Future<void> _writeOutdated(Map<String, int> all) async {
    await host.write('outdated', all.isEmpty ? null : all);
    _outdated
      ..clear()
      ..addAll(all);
  }

  List<PluginCard> _old(String boardId) => [
    if (_outdated[boardId] case final version?)
      for (final card in cards)
        if (card.isOwn &&
            card.kind == profileKind &&
            card.roomId == boardId &&
            !_removed.contains(card.id) &&
            _versionOf(card) < version)
          card,
  ];

  /// Entfernt, aber vielleicht noch nicht aus der Liste verschwunden.
  final _removed = <String>{};
  Future<void>? _syncing;
  Timer? _again;
  Duration _pause = _shortest;
  static const _shortest = Duration(seconds: 30);
  static const _longest = Duration(minutes: 30);

  /// Bringt die Tafeln auf den gewünschten Stand. Was scheitert, kommt später
  /// noch einmal an die Reihe, ohne die übrigen Tafeln aufzuhalten.
  Future<void> _sync() async {
    // Wer wartet, findet danach vielleicht noch etwas zu tun.
    while (_syncing != null) {
      await _syncing;
    }
    if (isClosed) return;
    final done = Completer<void>();
    _syncing = done.future;
    _again?.cancel();
    _again = null;
    var open = false;
    try {
      for (final board in [...boards]) {
        if (isClosed) return;
        try {
          await _place(board);
          if (!await _clean(board.id)) open = true;
        } on PluginException {
          open = true;
        }
      }
    } finally {
      _syncing = null;
      done.complete();
    }
    if (!open) {
      _pause = _shortest;
    } else if (!isClosed) {
      _again ??= Timer(_pause, () {
        _again = null;
        // Vielleicht steht das Gesuchte weiter hinten.
        unawaited(loadOlder().then((_) => _sync()));
      });
      _pause = _pause * 2 > _longest ? _longest : _pause * 2;
    }
    notifyListeners();
  }

  Future<void> _place(PluginBoard board) async {
    if (!isShown ||
        board.access == BoardAccess.open ||
        _placed.contains(board.id)) {
      return;
    }
    final version = _version;
    await replacing(board.id, profileKind, 'me', () async {
      final me = profile!;
      await publish(
        board.id,
        profileKind,
        {...me.toData(), 'version': version},
        text: me.asText,
        key: 'me',
      );
      // Gleich merken: Endet Simul jetzt, käme es sonst ein zweites Mal. Wer es
      // inzwischen geändert hat, stellt es ohnehin neu ein.
      if (version != _version || !isShown) return;
      _placed.add(board.id);
      await host.write('placed', _placed.toList());
    });
  }

  /// `false`: Es könnte noch etwas dastehen.
  Future<bool> _clean(String boardId) async {
    final version = _outdated[boardId];
    if (version == null) return true;
    // Was gerade erneuert wird, muss erst da sein, um es zu entfernen.
    await settled(boardId);
    for (final card in _old(boardId)) {
      if (card.pending) return false;
      await host.remove(boardId, card.id);
      _removed.add(card.id);
    }
    if (hasOlder || isLoading || _outdated[boardId] != version) return false;
    await _writeOutdated({..._outdated}..remove(boardId));
    return true;
  }

  @override
  void changed() {
    if (!loaded || !ready || _syncing != null || _again != null) return;
    final ids = {for (final board in boards) board.id};
    // Wer eine Tafel verlässt und wiederkommt, stellt sich dort neu vor.
    _placed.removeWhere((id) => !ids.contains(id));
    if (isArriving || boards.any((b) => _outdated.containsKey(b.id))) {
      unawaited(_sync());
    }
  }

  // Gespräche.

  Future<String> write(Entry<Profile> person, Match match, String text) {
    final lines = _hello(match);
    return host.startChat(
      person.sender.id,
      first: CardDraft(
        kind: helloKind,
        data: {
          'v': 1,
          // Aus Sicht des Absenders.
          'learns': match.iLearn,
          'teaches': match.theyLearn,
          'text': text.isEmpty ? lines : text,
        },
        text: text.isEmpty ? lines : text,
      ),
    );
  }

  /// Der Gruß in einer Sprache, die der andere sicher kann, und auf Deutsch.
  static String _hello(Match match) => {
    for (final code in [...match.iLearn, 'de']) ?greetings[code],
  }.take(2).join('\n');

  /// Die beiden Sprachen eines Gesprächs: erst was ich lerne, dann was ich
  /// beibringe. Nach den Profilen, sonst nach der Begrüßung.
  Future<(String, String)?> pairIn(PluginChat chat) async {
    final (me, them) = (_me, chat.peer == null ? null : person(chat.peer!));
    if (me != null && them != null) {
      final match = Match.of(me, them.value);
      if (match != null && match.isMutual) {
        return (match.iLearn.first, match.theyLearn.first);
      }
    }
    final cards = await _cardsIn(chat);
    for (final card in cards.reversed.where((c) => c.kind == helloKind)) {
      String? first(String key) =>
          card.data.texts(key, max: 5).where(languages.containsKey).firstOrNull;
      final (learns, teaches) = (first('learns'), first('teaches'));
      if (learns != null && teaches != null && learns != teaches) {
        return card.isOwn ? (learns, teaches) : (teaches, learns);
      }
    }
    // Wenigstens die eigenen beiden.
    return switch ((
      profile?.learns.keys.firstOrNull,
      profile?.speaks.keys.firstOrNull,
    )) {
      (final learns?, final speaks?) when learns != speaks => (learns, speaks),
      _ => null,
    };
  }

  /// Was der andere zuletzt geschrieben hat, sonst leer. Der Text einer Karte
  /// ist nichts zum Verbessern.
  Future<String> lastSaid(PluginChat chat) async {
    final text = chat.lastIsOwn || !chat.lastIsText ? '' : chat.lastText ?? '';
    if (text.isEmpty) return '';
    final cards = await _cardsIn(chat);
    return cards.any((card) => card.text == text) ? '' : text;
  }

  Future<List<PluginCard>> _cardsIn(PluginChat chat) => host
      .cards(chat.id)
      .first
      .timeout(const Duration(seconds: 3), onTimeout: () => const []);

  Future<void> startSession(
    String chatId, {
    required String first,
    required String second,
    required int minutes,
  }) => host.post(
    chatId,
    CardDraft(
      kind: Session.kind,
      data: {
        'v': 1,
        'key': newKey(),
        'first': first,
        'second': second,
        'minutes': minutes,
        'start': now.millisecondsSinceEpoch,
      },
      text:
          'Übungszeit: $minutes Minuten ${languages[first]}, danach $minutes '
          'Minuten ${languages[second]}',
    ),
  );

  Future<void> stopSession(String chatId, Session session) => host.post(
    chatId,
    CardDraft(
      kind: Session.stopKind,
      data: {'v': 1, 'for': session.key, 'owner': session.owner},
      text: 'Übungszeit beendet',
    ),
  );

  /// Übungszeiten, die hier schon behandelt sind, je Gespräch.
  final _followed = <String, String>{};

  /// Gespräche, zu denen Meldungen geplant sind, und bis wann. Übersteht einen
  /// Neustart, sonst ließen sie sich danach nicht zurücknehmen.
  final _planned = <String, DateTime>{};

  /// Plant die Meldungen zum Wechsel und zum Ende, einmal je Übungszeit. Ist
  /// [session] beendet, nimmt es sie zurück.
  void follow(String chatId, Session? session) {
    if (!loaded) return;
    final id = session == null || !announces || session.stopped != null
        ? ''
        : '${session.owner} ${session.key} ${session.start}';
    // Nach einem Neustart steht nur noch in der Ablage, was geplant ist.
    final leftover = session?.stopped != null && _planned.containsKey(chatId);
    if ((_followed[chatId] ?? '') == id && !leftover) return;
    _followed[chatId] = id;
    unawaited(() async {
      try {
        await _unplan(chatId);
        if (id.isEmpty || !session!.end.isAfter(now)) return;
        _planned[chatId] = session.end;
        await _writePlanned();
        if (session.middle.isAfter(now)) {
          await host.remind(
            'turn $chatId',
            session.middle,
            'Jetzt ist ${languages[session.second]} dran',
          );
        }
        await host.remind(
          'end $chatId',
          session.end,
          'Die Übungszeit ist vorbei',
        );
      } on PluginException {
        // Die Leiste im Gespräch zeigt den Wechsel trotzdem.
      }
    }());
  }

  Future<void> _unplan(String chatId) async {
    await host.cancelReminder('turn $chatId');
    await host.cancelReminder('end $chatId');
    if (_planned.remove(chatId) != null) await _writePlanned();
  }

  Future<void> _writePlanned() {
    _planned.removeWhere((_, end) => !end.isAfter(now));
    return host.write(
      'planned',
      _planned.isEmpty
          ? null
          : {
              for (final MapEntry(key: id, value: end) in _planned.entries)
                id: end.millisecondsSinceEpoch,
            },
    );
  }

  Future<void> setAnnounces(bool value) async {
    _check();
    await host.write('quiet', value ? null : true);
    announces = value;
    _followed.clear();
    if (!value) {
      for (final chatId in _planned.keys.toList()) {
        await _unplan(chatId);
      }
    }
    notifyListeners();
  }

  Future<void> correct(
    String chatId, {
    required String before,
    required String after,
    String note = '',
  }) => host.post(
    chatId,
    CardDraft(
      kind: fixKind,
      data: {
        'v': 1,
        'before': before,
        'after': after,
        if (note.isNotEmpty) 'note': note,
      },
      text: ['Besser so: $after', if (note.isNotEmpty) note].join('\n'),
    ),
  );

  /// Sendet nur die Kennung der Aufgabe, der andere zeigt seinen eigenen Text.
  Future<void> sendTask(String chatId, Task task, List<String> codes) =>
      host.post(
        chatId,
        CardDraft(
          kind: starterKind,
          data: {'v': 1, 'task': task.id, 'languages': codes},
          text: task.inLanguages(codes).join('\n'),
        ),
      );

  /// Aufgaben, die zum eigenen Niveau in der gelernten Sprache passen.
  List<Task> tasksIn((String, String)? pair) => tasksFor(
    level: pair == null ? null : profile?.learns[pair.$1],
    goals: profile?.goals ?? const {},
  );

  // Rückblick.

  Future<void> remember(Session session, String note) => _writeLog([
    (at: session.start, minutes: session.spent, note: note),
    ...log,
  ]);

  Future<void> forgetPractice(Practice practice) => _writeLog([
    for (final other in log)
      if (!identical(other, practice)) other,
  ]);

  bool remembers(Session session) =>
      log.any((practice) => practice.at == session.start);

  /// Übungszeiten, zu denen niemand etwas notieren wollte.
  final _skipped = <DateTime>{};
  bool isSkipped(Session session) => _skipped.contains(session.start);
  void skip(Session session) {
    _skipped.add(session.start);
    notifyListeners();
  }

  Future<void> _writeLog(List<Practice> all) async {
    _check();
    await host.write('log', [
      for (final practice in all.take(500))
        {
          'at': practice.at.millisecondsSinceEpoch,
          'minutes': practice.minutes,
          if (practice.note.isNotEmpty) 'note': practice.note,
        },
    ]);
    log = all.take(500).toList();
    notifyListeners();
  }

  // Wörter.

  List<Word> get due => [
    for (final word in words)
      if (word.isDue(now)) word,
  ];

  /// Sprachen, die zu einem Wort in Frage kommen, die gelernten zuerst.
  Set<String> get offered => {
    ...?profile?.learns.keys,
    ...?profile?.speaks.keys,
    for (final word in words)
      if (word.lang.isNotEmpty) word.lang,
  };

  Future<void> setDrill(Drill value) async {
    drill = value;
    notifyListeners();
    await host.write('drill', value.name);
  }

  /// Ob das Wort mit dieser Bedeutung schon in der Sammlung ist.
  bool knows(String word, String meaning, {String lang = ''}) => words.any(
    (w) =>
        !w.isFix && w.isSame(word, lang) && includesMeaning(w.meaning, meaning),
  );

  Future<void> shareWord(String chatId, WordDraft word) => host.post(
    chatId,
    CardDraft(
      kind: wordKind,
      data: {
        'v': 1,
        'word': word.word,
        'meaning': word.meaning,
        if (word.lang.isNotEmpty) 'lang': word.lang,
        if (word.example.isNotEmpty) 'example': word.example,
      },
      text: '${word.word}: ${word.meaning}',
    ),
  );

  Future<void> learn(
    String word,
    String meaning, {
    String lang = '',
    String example = '',
  }) => learnAll([
    (word: word, meaning: meaning, lang: lang, example: example),
  ], strict: true);

  /// Nimmt Wörter auf und liefert, wie viele neu waren. Eine weitere Bedeutung
  /// kommt zur ersten dazu, Bekanntes bleibt samt Lernstand. Passt sie nicht
  /// mehr dazu, entfällt sie, mit [strict] scheitert der Aufruf.
  Future<int> learnAll(List<WordDraft> drafts, {bool strict = false}) =>
      _change((all) {
        var added = 0;
        for (final draft in drafts) {
          final i = all.indexWhere(
            (w) => !w.isFix && w.isSame(draft.word, draft.lang),
          );
          if (i < 0) {
            if (all.length >= Word.maxCount) {
              throw const PluginException(
                'Mehr als ${Word.maxCount} Wörter fasst die Sammlung nicht.',
              );
            }
            all.insert(
              added,
              Word(
                word: draft.word,
                meaning: draft.meaning,
                lang: draft.lang,
                example: draft.example,
                due: now,
              ),
            );
            added++;
            continue;
          }
          final old = all[i];
          if (includesMeaning(old.meaning, draft.meaning)) continue;
          final both = '${old.meaning}; ${draft.meaning}';
          if (both.length > Word.maxMeaning) {
            if (!strict) continue;
            throw PluginException(
              'Für „${old.word}“ passt keine weitere Bedeutung dazu.',
            );
          }
          all[i] = old.revised((
            word: old.word,
            meaning: both,
            lang: old.lang.isEmpty ? draft.lang : old.lang,
            example: old.example.isEmpty ? draft.example : old.example,
          ));
          added++;
        }
        return added;
      });

  bool knowsFix(String after) => words.any((w) => w.isFix && w.word == after);

  /// Merkt sich einen verbesserten Satz zum Wiederholen.
  Future<void> learnFix(String before, String after, String note) => _change((
    all,
  ) {
    if (all.any((w) => w.isFix && w.word == after)) return;
    all.insert(
      0,
      Word(word: after, meaning: before, example: note, isFix: true, due: now),
    );
  });

  Future<void> answer(Word word, {required bool knew}) => _change((all) {
    final i = all.indexWhere((w) => w.id == word.id);
    if (i >= 0) all[i] = all[i].answered(knew: knew, now: now);
  });

  Future<void> changeWord(Word word, WordDraft draft) => _change((all) {
    final i = all.indexWhere((w) => w.id == word.id);
    if (i >= 0) all[i] = all[i].revised(draft);
  });

  Future<void> forget(Word word) =>
      _change((all) => all.removeWhere((w) => w.id == word.id));

  Future<void> forgetAllWords() => _change((all) => all.clear());

  Future<void> _writing = Future.value();

  /// Ändert die Wörter der Reihe nach. Erst was abgelegt ist, gilt.
  Future<R> _change<R>(R Function(List<Word> all) edit) {
    final result = _writing.then((_) async {
      _check();
      final all = [...words];
      final result = edit(all);
      await host.write('words', [for (final word in all) word.toJson()]);
      words = all;
      notifyListeners();
      return result;
    });
    _writing = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
