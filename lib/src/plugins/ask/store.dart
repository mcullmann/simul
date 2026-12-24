import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'question.dart';

class AskStore extends AreaStore {
  AskStore(super.host);

  static final slot = StoreSlot(AskStore.new);
  static AskStore of(PluginHost host) => slot.of(host);

  Helper helper = const Helper();

  /// Fragen, zu denen es schon eine Meldung gab.
  final _told = <String>{};
  Timer? _tick;

  @override
  Future<void> restore() async {
    helper = Helper.fromJson(await host.read('helper'));
    if (await host.read('told') case final List<dynamic> told) {
      _told.addAll(told.whereType<String>());
    }
    // Fragen laufen im Lauf des Tages ab.
    if (!isClosed) {
      _tick = Timer.periodic(const Duration(minutes: 5), (_) {
        notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  bool keepsAlive(PluginCard card) {
    if (card.kind != questionKind) return false;
    final question = Question.of(card);
    return question != null &&
        (question.isOpen(now) || question.solution.isNotEmpty);
  }

  List<Entry<Question>> get questions => entries(questionKind, Question.of);

  /// Offene Fragen anderer: Eiliges zuerst, dann nach dem Zeitpunkt.
  List<Entry<Question>> get open => _open(own: false);
  List<Entry<Question>> get mine => [
    for (final q in questions)
      if (q.isOwn && (q.value.isOpen(now) || !q.value.solved)) q,
  ];

  List<Entry<Question>> _open({required bool own}) =>
      [
        for (final q in questions)
          if (q.isOwn == own && q.value.isOpen(now)) q,
      ]..sort((a, b) {
        final urgent = (a.value.urgency == Urgency.now ? 0 : 1).compareTo(
          b.value.urgency == Urgency.now ? 0 : 1,
        );
        return urgent != 0 ? urgent : b.since.compareTo(a.since);
      });

  /// Offene Fragen, bei denen man helfen könnte.
  List<Entry<Question>> get fitting => [
    for (final q in open)
      if (helper.fits(q.value)) q,
  ];

  /// Gelöstes mit einer Antwort zum Nachlesen, gefiltert nach [words].
  List<Entry<Question>> solved([String words = '']) {
    final wanted = words.toLowerCase().split(RegExp(r'\s+'));
    return [
      for (final q in questions)
        if (q.value.solved && q.value.solution.isNotEmpty)
          if ('${q.value.title} ${q.value.text} ${q.value.solution} '
                      '${q.value.topic.label}'
                  .toLowerCase()
              case final text when wanted.every(text.contains))
            q,
    ];
  }

  Entry<Question>? question(String? id) =>
      questions.where((q) => q.id == id).firstOrNull;

  /// Wer sich gerade um [question] kümmert. Nach zwei Stunden gilt das nicht
  /// mehr, damit keine Frage liegen bleibt.
  List<Entry<String>> hands(Entry<Question> question) => [
    for (final hand in entries<String>(handKind, _handled))
      if (hand.value == question.id &&
          hand.sender.id != question.sender.id &&
          now.difference(hand.since) < const Duration(hours: 2))
        hand,
  ];

  static String? _handled(PluginCard card) {
    final key = card.data.text('question', 40);
    final owner = card.data.text('owner', 255);
    return key.isEmpty || owner.isEmpty ? null : entryId(owner, key);
  }

  /// Beginnt das Gespräch und zeigt den anderen, dass sich jemand kümmert.
  Future<String> help(Entry<Question> question) async {
    final chat = await host.startChat(
      question.sender.id,
      about: aboutEntry(question),
      first: CardDraft(
        kind: introKind,
        data: {'v': 1, 'question': question.value.toData()},
        text: 'Ich kann helfen: ${question.value.title}',
      ),
    );
    if (!hands(question).any((h) => h.isOwn)) {
      try {
        await publish(question.boardId, handKind, {
          'question': question.key,
          'owner': question.sender.id,
        }, text: 'Kümmert sich um: ${question.value.title}');
      } on PluginException {
        // Das Gespräch steht, der Hinweis für andere ist zweitrangig.
      }
    }
    return chat;
  }

  Future<void> ask(String boardId, Question question) =>
      publish(boardId, questionKind, question.toData(), text: question.asText);

  Future<void> update(Entry<Question> entry, Question question) =>
      revise(entry, question.toData(), text: question.asText);

  /// Schließt die Frage. [chatId]: Dort sagt eine Karte Danke.
  Future<void> solve(
    Entry<Question> entry, {
    String solution = '',
    String? chatId,
  }) async {
    await update(entry, entry.value.copyWith(solved: true, solution: solution));
    if (chatId != null) {
      await host.post(
        chatId,
        CardDraft(
          kind: solvedKind,
          data: {'v': 1, if (solution.isNotEmpty) 'solution': solution},
          text: 'Gelöst, danke dir!',
        ),
      );
    }
  }

  /// Stellt eine abgelaufene Frage neu.
  Future<void> reopen(Entry<Question> entry) async {
    final question = entry.value;
    await publish(
      entry.boardId,
      questionKind,
      question.copyWith(until: now.add(question.urgency.span)).toData(),
      text: question.asText,
      key: entry.key,
    );
    await removeEntry(entry);
  }

  Future<void> setHelper(Helper value) {
    helper = value;
    notifyListeners();
    return host.write('helper', value.toJson());
  }

  /// Meldet passende Fragen, jede einmal und nur in den gewählten Stunden.
  @override
  void changed() {
    if (!restored || !helper.active || !helper.isAwake(now)) return;
    final fresh = [
      for (final q in fitting)
        if (!_told.contains(q.id) && hands(q).isEmpty) q,
    ];
    if (fresh.isEmpty) return;
    _told.addAll([for (final q in fresh) q.id]);
    final known = {for (final q in questions) q.id};
    unawaited(
      host
          .write('told', _told.where(known.contains).toList())
          .catchError((Object _) {}),
    );
    host.notify(
      fresh.length == 1
          ? 'Kannst du helfen? ${fresh.first.value.title}'
          : '${fresh.length} neue Fragen, bei denen du helfen könntest',
    );
  }
}
