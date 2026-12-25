import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'profile.dart';
import 'session.dart';

class TandemStore extends AreaStore {
  TandemStore(super.host);

  static final slot = StoreSlot(TandemStore.new);
  static TandemStore of(PluginHost host) => slot.of(host);

  /// Das eigene Profil. `null`, solange es keines gibt.
  Profile? profile;
  bool paused = false;
  List<Word> words = const [];

  /// Auf welchen Tafeln das eigene Profil schon war, falls es noch lädt.
  final _placed = <String>{};
  final _random = Random();

  @override
  Future<void> restore() async {
    final json = await host.read('profile');
    if (json is Map<String, dynamic>) {
      profile = Profile.of(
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
    }
    paused = await host.read('paused') == true;
    if (await host.read('placed') case final List<dynamic> ids) {
      _placed.addAll(ids.whereType<String>());
    }
    if (await host.read('words') case final List<dynamic> all) {
      words = [for (final json in all) ?Word.fromJson(json)];
    }
  }

  @override
  bool keepsAlive(PluginCard card) =>
      !paused &&
      card.kind == profileKind &&
      (Profile.of(card)?.isOpen(now) ?? false);

  /// Ein Profil je Person, das jüngste.
  List<Entry<Profile>> get _people {
    final seen = <String>{};
    return [
      for (final person in entries(profileKind, Profile.of))
        if (!person.isOwn &&
            person.value.isOpen(now) &&
            seen.add(person.sender.id))
          person,
    ];
  }

  /// Wer passt, die Besten zuerst.
  List<(Entry<Profile>, Match)> get matches {
    final me = profile;
    if (me == null) return const [];
    return [
      for (final person in _people)
        if (Match.of(me, person.value) case final match?) (person, match),
    ]..sort((a, b) => Match.compare(a.$2, b.$2));
  }

  Entry<Profile>? person(String userId) =>
      _people.where((p) => p.sender.id == userId).firstOrNull;

  PluginChat? chatWith(String userId) =>
      chats.where((c) => c.peer == userId).firstOrNull;

  // Das eigene Profil.

  Future<void> saveProfile(Profile value) async {
    profile = value.copyWith(
      until: now.add(const Duration(days: Profile.days)),
    );
    paused = false;
    notifyListeners();
    await host.write('profile', profile!.toData());
    await host.write('paused', null);
    await _place(everywhere: true);
  }

  /// Nimmt das Profil von allen Tafeln.
  Future<void> setPaused(bool value) async {
    paused = value;
    notifyListeners();
    await host.write('paused', value ? true : null);
    if (value) {
      await _withdraw();
    } else {
      await _place(everywhere: true);
    }
  }

  Future<void> deleteProfile() async {
    // Zuerst das Profil, damit nichts Neues mehr hinausgeht.
    profile = null;
    notifyListeners();
    await _withdraw();
    await host.write('profile', null);
  }

  Iterable<PluginCard> _own(String boardId) => cards.where(
    (c) => c.isOwn && c.kind == profileKind && c.roomId == boardId,
  );

  Future<void> _withdraw() async {
    // Was gerade hinausgeht, muss erst da sein, um es zu entfernen.
    await _placing;
    for (final board in boards) {
      await settled(board.id);
      for (final card in _own(board.id).toList()) {
        await host.remove(board.id, card.id);
      }
    }
    _placed.clear();
    await host.write('placed', null);
  }

  Future<void>? _placing;

  /// Stellt das Profil auf jede Tafel, auf der es fehlt, mit [everywhere] auf
  /// allen neu.
  Future<void> _place({bool everywhere = false}) async {
    while (_placing != null) {
      await _placing;
    }
    final done = Completer<void>();
    _placing = done.future;
    try {
      for (final board in [...boards]) {
        final me = profile;
        if (me == null || paused || !me.isOpen(now) || isClosed) return;
        // Offen lesbare Tafeln sind für Profile tabu.
        if (board.access == BoardAccess.open) continue;
        if (!everywhere && _placed.contains(board.id)) continue;
        final old = _own(board.id).toList();
        _placed.add(board.id);
        await replacing(board.id, profileKind, 'me', () async {
          await publish(
            board.id,
            profileKind,
            me.toData(),
            text: me.asText,
            key: 'me',
          );
          // Gleich merken: Endet Simul jetzt, käme es sonst ein zweites Mal.
          await host.write('placed', _placed.toList());
        });
        for (final card in old) {
          await host.remove(board.id, card.id);
        }
      }
    } finally {
      _placing = null;
      done.complete();
    }
  }

  @override
  void changed() {
    if (!restored || !ready || _placing != null) return;
    final ids = {for (final board in boards) board.id};
    _placed.removeWhere((id) => !ids.contains(id));
    if (profile == null || paused) return;
    if (boards.any(
      (b) => b.access != BoardAccess.open && !_placed.contains(b.id),
    )) {
      unawaited(_place().catchError((Object _) {}));
    }
  }

  // Gespräche.

  Future<String> write(Entry<Profile> person, Match match, String text) =>
      host.startChat(
        person.sender.id,
        first: CardDraft(
          kind: helloKind,
          data: {
            'v': 1,
            // Aus Sicht des Absenders.
            'learns': match.iLearn,
            'teaches': match.theyLearn,
            if (text.isNotEmpty) 'text': text,
          },
          text: text.isEmpty ? 'Wollen wir zusammen üben?' : text,
        ),
      );

  /// Die beiden Sprachen eines Gesprächs: erst was ich lerne, dann was ich
  /// beibringe.
  (String, String)? pairWith(String? userId) {
    final (me, them) = (profile, userId == null ? null : person(userId));
    if (me == null || them == null) return null;
    final match = Match.of(me, them.value);
    return match == null || !match.isMutual
        ? null
        : (match.iLearn.first, match.theyLearn.first);
  }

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
      text: 'Besser so: $after',
    ),
  );

  Future<void> suggestStarter(String chatId, (String, String)? pair) {
    final starter = starters[_random.nextInt(starters.length)];
    final lines = [
      for (final code in {
        if (pair != null) ...[pair.$1, pair.$2],
        'de',
      })
        ?starter[code],
    ].take(2).toList();
    return host.post(
      chatId,
      CardDraft(
        kind: starterKind,
        data: {'v': 1, 'lines': lines},
        text: lines.join('\n'),
      ),
    );
  }

  // Wörter.

  List<Word> get due => [
    for (final word in words)
      if (word.isDue(now)) word,
  ];

  bool knows(String word) =>
      words.any((w) => w.word.toLowerCase() == word.toLowerCase());

  Future<void> shareWord(String chatId, String word, String meaning) =>
      host.post(
        chatId,
        CardDraft(
          kind: wordKind,
          data: {'v': 1, 'word': word, 'meaning': meaning},
          text: '$word: $meaning',
        ),
      );

  Future<void> learn(String word, String meaning) {
    if (knows(word)) return Future.value();
    return _writeWords([
      Word(word: word, meaning: meaning, due: now),
      ...words,
    ]);
  }

  Future<void> answer(Word word, {required bool knew}) => _writeWords([
    for (final other in words)
      other == word ? word.answered(knew: knew, now: now) : other,
  ]);

  Future<void> forget(Word word) => _writeWords([
    for (final other in words)
      if (other != word) other,
  ]);

  Future<void> _writeWords(List<Word> all) {
    words = all;
    notifyListeners();
    return host.write('words', [for (final word in all) word.toJson()]);
  }
}
