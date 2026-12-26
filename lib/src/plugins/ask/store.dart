import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'answer.dart';
import 'question.dart';
import 'search.dart';

const reportSignal = 'report';

/// Eine Meldung an die Aufsicht eines Kreises. [card] fehlt, wenn der Eintrag
/// schon weg ist.
class Report {
  const Report(this.signal, this.board, this.card, this.reason);

  final PluginSignal signal;
  final PluginBoard board;
  final PluginCard? card;
  final String reason;
}

class AskStore extends AreaStore {
  AskStore(super.host) {
    _signals = host.signals().listen((all) {
      _reports = [
        for (final signal in all)
          if (signal.kind == reportSignal) signal,
      ];
      notifyListeners();
    }, onError: (Object _) {});
  }

  static final slot = StoreSlot(AskStore.new);
  static AskStore of(PluginHost host) => slot.of(host);

  Helper helper = const Helper();

  /// Fragen und Antworten, zu denen es schon eine Meldung gab, die ältesten
  /// zuerst.
  final _told = <String>{};

  /// Vorgemerkte Fragen anderer. Das erfährt niemand.
  final _watched = <String>{};

  /// Gelesene Antworten auf eigene und vorgemerkte Fragen.
  final _seen = <String>{};

  /// Was davor geschrieben wurde, ist auf diesem Gerät keine Neuigkeit.
  DateTime? _newsFrom;

  static const viewingReports = 'reports';

  /// Die Frage, die gerade zu sehen ist, oder [viewingReports]. Dazu wird nichts
  /// gemeldet.
  String? viewing;

  /// Ob Meldungen Namen und Wortlaut nennen. Sie stehen auch auf dem
  /// Sperrbildschirm.
  bool verbatim = false;

  /// Ob der Hinweis zum Bildschirmzeigen schon gelesen wurde.
  bool knowsScreen = false;

  Timer? _tick;
  late final StreamSubscription<List<PluginSignal>> _signals;
  List<PluginSignal> _reports = const [];
  final _swept = <String>{};
  bool _sweeping = false;
  Map<String, List<Entry<Answer>>>? _answers;
  Map<String, Set<String>>? _thanks;

  /// Gelöstes soll man lange nachschlagen können.
  @override
  Duration get life => const Duration(days: 365);

  @override
  Future<void> restore() async {
    helper = Helper.fromJson(await host.read('helper'));
    Future<void> fill(String key, Set<String> into) async {
      if (await host.read(key) case final List<dynamic> all) {
        into.addAll(all.whereType<String>());
      }
    }

    await fill('told', _told);
    await fill('watched', _watched);
    await fill('seen', _seen);
    verbatim = await host.read('verbatim') == true;
    knowsScreen = await host.read('screen') == true;
    if (await host.read('news') case final int from) {
      _newsFrom = DateTime.fromMillisecondsSinceEpoch(from);
    } else {
      _newsFrom = now;
      await host.write('news', now.millisecondsSinceEpoch);
    }
    // Fragen laufen im Lauf des Tages ab.
    if (!isClosed) {
      _tick ??= Timer.periodic(const Duration(minutes: 5), (_) {
        notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_signals.cancel());
    super.dispose();
  }

  @override
  void notifyListeners() {
    _answers = null;
    _thanks = null;
    super.notifyListeners();
  }

  /// Für neue Mitglieder: was offen ist, und was sich nachlesen lässt.
  @override
  bool keepsAlive(PluginCard card) {
    final question = switch (card.kind) {
      questionKind => this.question(_idOf(card)),
      answerKind => this.question(Answer.of(card)?.question),
      _ => null,
    };
    return question != null &&
        question.boardId == card.roomId &&
        (question.value.isOpen(now) || _isWorthKeeping(question));
  }

  static String _idOf(PluginCard card) =>
      entryId(card.sender.id, card.data.text('key', 40));

  // Fragen.

  List<Entry<Question>> get questions => entries(questionKind, Question.of);

  /// Offene Fragen anderer: Eiliges zuerst, dann nach dem Zeitpunkt.
  List<Entry<Question>> get open =>
      [
        for (final q in questions)
          if (!q.isOwn && q.value.isOpen(now)) q,
      ]..sort((a, b) {
        final urgent = (a.value.urgency == Urgency.now ? 0 : 1).compareTo(
          b.value.urgency == Urgency.now ? 0 : 1,
        );
        return urgent != 0 ? urgent : b.since.compareTo(a.since);
      });

  /// Eigene Fragen, solange sie offen sind und danach noch zwei Wochen zum
  /// Abschließen.
  List<Entry<Question>> get mine => [
    for (final q in questions)
      if (q.isOwn &&
          !q.value.solved &&
          now.difference(q.value.until) < const Duration(days: 14))
        q,
  ];

  /// Vorgemerkte Fragen anderer.
  List<Entry<Question>> get watched => [
    for (final q in questions)
      if (!q.isOwn && _watched.contains(q.id)) q,
  ];

  /// Offene Fragen, bei denen man helfen könnte.
  List<Entry<Question>> get fitting => [
    for (final q in open)
      if (helper.fits(q.value)) q,
  ];

  Entry<Question>? question(String? id) =>
      questions.where((q) => q.id == id).firstOrNull;

  /// Ob die Frage nach dem Stellen geändert wurde. Auch das Abschließen ist für
  /// Matrix eine Bearbeitung, deshalb zählt sie dann nicht allein.
  bool isChanged(Entry<Question> question) =>
      question.value.changed || question.card.edited && !question.value.solved;

  // Antworten.

  /// Antworten und Rückfragen zu [question]: was geholfen hat zuerst, der Rest
  /// in der Reihenfolge, in der er kam.
  List<Entry<Answer>> answers(Entry<Question> question) {
    final helped = this.helped(question);
    return [
      ?helped,
      ...[
        for (final answer in _answersTo(question))
          if (answer.id != helped?.id) answer,
      ]..sort((a, b) => sinceOf(question, a).compareTo(sinceOf(question, b))),
    ];
  }

  /// Älteste zuerst, nur aus demselben Kreis.
  List<Entry<Answer>> _answersTo(Entry<Question> question) {
    final all = _answers ??= () {
      final byQuestion = <String, List<Entry<Answer>>>{};
      for (final answer in entries(answerKind, Answer.of).reversed) {
        (byQuestion['${answer.boardId} ${answer.value.question}'] ??= []).add(
          answer,
        );
      }
      return byQuestion;
    }();
    return all['${question.boardId} ${question.id}'] ?? const [];
  }

  /// Seit wann es [answer] gibt. Den Beginn nennt der Absender selbst, vor der
  /// Frage kann er nicht liegen.
  static DateTime sinceOf(Entry<Question> question, Entry<Answer> answer) =>
      answer.since.isBefore(question.since) ? answer.card.at : answer.since;

  /// Ob [answer] zu einer früheren Fassung der Frage gehört.
  bool isOutdated(Entry<Question> question, Entry<Answer> answer) =>
      answer.value.asked.isNotEmpty &&
      answer.value.asked != question.value.fingerprint(question.card.images);

  /// Die Antwort, die der Fragende markiert hat, auch wenn sie inzwischen
  /// anders lautet.
  Entry<Answer>? marked(Entry<Question> question) {
    final mark = question.value.helped;
    if (mark == null || !question.value.solved) return null;
    return _answersTo(question).where((a) => a.id == mark.answer).firstOrNull;
  }

  /// Die Antwort, die geholfen hat, in dem Stand von damals. Wurde sie danach
  /// geändert, gilt die Markierung nicht mehr.
  Entry<Answer>? helped(Entry<Question> question) {
    final answer = marked(question);
    return answer != null &&
            answer.value.fingerprint(answer.card.images) ==
                question.value.helped!.state
        ? answer
        : null;
  }

  /// Wie viele Antworten es gibt, ohne Rückfragen und Ergänzungen.
  int proposals(Entry<Question> question) =>
      _answersTo(question).where((a) => !a.value.asks).length;

  /// Ob es etwas nachzulesen gibt: Gelöstes ein Jahr, sonst zwei Monate.
  bool _isWorthKeeping(Entry<Question> question) => question.value.solved
      ? question.value.solution.isNotEmpty || proposals(question) > 0
      : proposals(question) > 0 &&
            now.difference(question.value.until) < const Duration(days: 60);

  /// Neue fremde Antworten auf eine eigene oder vorgemerkte Frage.
  int unread(Entry<Question> question) => _unseen(question).length;

  /// Was neu ist, entscheidet die Zeit des Servers, nicht die des Absenders.
  List<Entry<Answer>> _unseen(Entry<Question> question) {
    final from = _newsFrom;
    if (from == null || !question.isOwn && !isWatched(question)) {
      return const [];
    }
    return [
      for (final answer in _answersTo(question))
        if (!answer.isOwn &&
            !_seen.contains(answer.id) &&
            answer.card.at.isAfter(from))
          answer,
    ];
  }

  Future<void> markRead(Entry<Question> question) async {
    final unseen = _unseen(question);
    if (unseen.isEmpty) return;
    _seen.addAll([for (final answer in unseen) answer.id]);
    notifyListeners();
    await _keepSet('seen', _seen);
  }

  bool isWatched(Entry<Question> question) => _watched.contains(question.id);

  Future<void> watch(Entry<Question> question, {required bool on}) {
    if (on) {
      _watched.add(question.id);
      _seen.addAll([for (final answer in _answersTo(question)) answer.id]);
      unawaited(_keepSet('seen', _seen));
    } else {
      _watched.remove(question.id);
    }
    notifyListeners();
    return host.write('watched', _watched.toList());
  }

  /// Wem [answer] auch geholfen hat, nach eigener Angabe.
  Set<String> thanks(Entry<Answer> answer) {
    final all = _thanks ??= () {
      final byAnswer = <String, Set<String>>{};
      for (final entry in entries(thanksKind, _thanked)) {
        (byAnswer['${entry.boardId} ${entry.value.answer} '
                    '${entry.value.state}'] ??=
                {})
            .add(entry.sender.id);
      }
      return byAnswer;
    }();
    final state = answer.value.fingerprint(answer.card.images);
    return {...?all['${answer.boardId} ${answer.id} $state']}
      ..remove(answer.sender.id);
  }

  /// Dank gilt dem Stand, der half. Bearbeitet zählt er nicht, sonst ließe er
  /// sich auf anderes umlenken.
  static Mark? _thanked(PluginCard card) =>
      card.edited ? null : Mark.of(card.data.child('answer'));

  Future<void> thank(Entry<Answer> answer, {required bool on}) async {
    final mark = Mark.to(answer);
    var stands = false;
    for (final entry in entries(thanksKind, _thanked)) {
      if (!entry.isOwn ||
          entry.boardId != answer.boardId ||
          entry.value.answer != answer.id) {
        continue;
      }
      if (on && !stands && entry.value.state == mark.state) {
        stands = true;
      } else {
        // Auch Dank für einen früheren Stand.
        await removeEntry(entry);
      }
    }
    if (on && !stands) {
      await publish(answer.boardId, thanksKind, {
        'answer': mark.toData(),
      }, text: 'Hat mir auch geholfen');
    }
  }

  Future<void> answer(
    Entry<Question> question,
    String text, {
    bool asks = false,
    List<CardImage> images = const [],
  }) => publish(
    question.boardId,
    answerKind,
    Answer(
      question: question.id,
      text: text,
      asks: asks,
      asked: question.value.fingerprint(question.card.images),
    ).toData(),
    text: text,
    images: images,
    key: Answer.keyFor(question.id),
  );

  /// Ändert den Text einer eigenen Antwort, die Bilder bleiben.
  Future<void> changeAnswer(
    Entry<Question> question,
    Entry<Answer> answer,
    String text,
  ) => revise(
    answer,
    Answer(
      question: question.id,
      text: text,
      asks: answer.value.asks,
      asked: question.value.fingerprint(question.card.images),
      changed: true,
    ).toData(),
    text: text,
  );

  // Suchen.

  Searchable _searchable(Entry<Question> q) => Searchable([
    (q.value.title, 4),
    (q.value.topic.label, 2),
    (q.value.solution, 2),
    (q.value.text, 1),
    for (final answer in _answersTo(q))
      if (!answer.value.asks) (answer.value.text, 1),
  ]);

  /// Zum Nachlesen: Gelöstes und Beendetes, zu dem es Antworten gibt. Mit
  /// [words] nur, worin alle vorkommen, das Passendste zuerst.
  List<Entry<Question>> archive({String words = '', Topic? topic}) {
    final kept = [
      for (final q in questions)
        if (!q.value.isOpen(now) &&
            (topic == null || q.value.topic == topic) &&
            _isWorthKeeping(q))
          q,
    ];
    return words.trim().isEmpty ? kept : _best(kept, words, 1);
  }

  /// Fragen, die [text] ähneln, auch noch offene.
  List<Entry<Question>> similar(String text) => _best(
    [
      for (final q in questions)
        if (q.value.isOpen(now) || _isWorthKeeping(q)) q,
    ],
    text,
    .5,
  ).take(3).toList();

  List<Entry<Question>> _best(
    List<Entry<Question>> all,
    String text,
    double share,
  ) {
    final words = wordsIn(text);
    final hits =
        [
          for (final q in all)
            if (_searchable(q).match(words) case final hit
                when hit.score > 0 && hit.share >= share)
              (q, hit.score),
        ]..sort((a, b) {
          final better = b.$2.compareTo(a.$2);
          return better != 0 ? better : b.$1.since.compareTo(a.$1.since);
        });
    return [for (final (q, _) in hits) q];
  }

  // Sich kümmern.

  /// Wer sich gerade um [question] kümmert. Nach zwei Stunden gilt das nicht
  /// mehr, damit keine Frage liegen bleibt.
  List<Entry<String>> hands(Entry<Question> question) => [
    for (final hand in entries<String>(handKind, _handled))
      if (hand.value == question.id &&
          hand.boardId == question.boardId &&
          hand.sender.id != question.sender.id &&
          now.difference(hand.since) < const Duration(hours: 2))
        hand,
  ];

  static String? _handled(PluginCard card) {
    final key = card.data.text('question', 40);
    final owner = card.data.text('owner', 255);
    return card.edited || key.isEmpty || owner.isEmpty
        ? null
        : entryId(owner, key);
  }

  /// Das Gespräch, in dem man bei einer fremden Frage schon hilft.
  PluginChat? helpChat(Entry<Question> question) => chatsAbout(
    this,
    question,
  ).where((c) => c.peer == question.sender.id).firstOrNull;

  /// Beginnt das Gespräch mit [message] und zeigt den anderen, dass sich jemand
  /// kümmert.
  Future<String> help(Entry<Question> question, {String message = ''}) async {
    final chat = await host.startChat(
      question.sender.id,
      about: aboutEntry(question),
      first: CardDraft(
        kind: introKind,
        data: {'v': 1, 'question': question.value.toData()},
        text: 'Ich kann helfen: ${question.value.title}',
      ),
    );
    if (message.isNotEmpty) await host.sendText(chat, message);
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

  /// Gibt die Frage wieder für andere frei.
  Future<void> letGo(Entry<Question> question) async {
    for (final hand in hands(question)) {
      if (hand.isOwn) await removeEntry(hand);
    }
  }

  // Fragen stellen und abschließen.

  Future<void> ask(
    String boardId,
    Question question, {
    List<CardImage> images = const [],
  }) => publish(
    boardId,
    questionKind,
    question.toData(),
    text: question.asText,
    images: images,
  );

  Future<void> update(
    Entry<Question> entry,
    Question question, {
    List<CardImage>? images,
  }) => revise(entry, question.toData(), text: question.asText, images: images);

  /// Ob [solve] ohne Worte und ohne Antwort die Frage ganz entfernt.
  bool leavesNothing(Entry<Question> entry) =>
      entry.value.solution.isEmpty && _answersTo(entry).isEmpty;

  /// Schließt die Frage: mit der Antwort [by], die geholfen hat, oder mit
  /// eigenen Worten. Ist sie schon geschlossen, kommt das eine zum anderen
  /// dazu. In den Gesprächen [thank] sagt eine Karte Danke. Gibt es
  /// nichts nachzulesen, verschwindet die Frage für alle.
  Future<void> solve(
    Entry<Question> entry, {
    String solution = '',
    Entry<Answer>? by,
    Iterable<String> thank = const [],
  }) async {
    if (by == null && solution.isEmpty && leavesNothing(entry)) {
      await removeEntry(entry);
    } else {
      await update(
        entry,
        entry.value.copyWith(
          solved: true,
          solution: solution.isEmpty ? null : solution,
          helped: by == null ? null : Mark.to(by),
          changed: isChanged(entry),
        ),
      );
    }
    for (final chat in thank) {
      await host.post(
        chat,
        CardDraft(
          kind: solvedKind,
          data: {'v': 1, if (solution.isNotEmpty) 'solution': solution},
          text: 'Gelöst. Danke.',
        ),
      );
    }
  }

  /// Stellt eine abgelaufene oder abgeschlossene Frage neu.
  Future<void> reopen(Entry<Question> entry) async {
    final question = entry.value.openUntil(now.add(entry.value.urgency.span));
    await repost(entry, question.toData(), text: question.asText);
  }

  /// Was beim Schreiben einer Frage liegen blieb.
  Future<({String title, String text})?> draft() async =>
      switch (await host.read('draft')) {
        final Map<dynamic, dynamic> draft => (
          title: draft.text('title', Question.maxTitle),
          text: draft.text('text', Question.maxText),
        ),
        _ => null,
      };

  /// Leer entfernt den Entwurf.
  Future<void> keepDraft(String title, String text) => _keep(
    'draft',
    title.isEmpty && text.isEmpty ? null : {'title': title, 'text': text},
  );

  Future<void> setHelper(Helper value) {
    helper = value;
    // Was jetzt schon dasteht, ist gleich daneben zu sehen.
    _told.addAll([for (final q in fitting) q.id]);
    _keepTold();
    notifyListeners();
    return host.write('helper', value.toJson());
  }

  Future<void> setVerbatim(bool value) {
    verbatim = value;
    notifyListeners();
    return host.write('verbatim', value);
  }

  Future<void> rememberScreen() {
    knowsScreen = true;
    notifyListeners();
    return host.write('screen', true);
  }

  // Melden.

  /// Meldet [card] der Aufsicht des Kreises, verschlüsselt und unabhängig davon,
  /// ob man danach geht. Betrifft es sie selbst oder gibt es keine, geht die
  /// Meldung an den Betreiber des Servers.
  Future<void> report(PluginCard card, String reason) async {
    final members = await host.members(card.roomId).first;
    final guards = [
      for (final member in members)
        if (member.moderates && !member.invited && !member.isOwn)
          member.user.id,
    ];
    if (guards.isEmpty || guards.contains(card.sender.id)) {
      return host.report(card.roomId, card.id, reason);
    }
    for (final guard in guards) {
      await host.sendSignal(guard, reportSignal, {
        'board': card.roomId,
        'card': card.id,
        'kind': card.kind,
        'owner': card.sender.id,
        'key': card.data.text('key', 40),
        'reason': reason,
      });
    }
  }

  /// Meldungen aus Kreisen, in denen man die Aufsicht hat.
  List<Report> get reports => [
    for (final signal in _reports)
      if (board(signal.data.text('board', 255)) case final board?
          when board.canModerate)
        Report(
          signal,
          board,
          _reported(signal.data, board.id),
          signal.data.text('reason', 500),
        ),
  ];

  /// Der gemeldete Eintrag, auch wenn er inzwischen erneuert wurde.
  PluginCard? _reported(Map<String, dynamic> data, String boardId) {
    final here = [
      for (final card in cards)
        if (card.roomId == boardId) card,
    ];
    final (id, link) = (data.text('card', 255), linkIn(data));
    return here.where((c) => c.id == id).firstOrNull ??
        here
            .where(
              (c) =>
                  link != null &&
                  c.kind == data.text('kind', 40) &&
                  _idOf(c) == entryId(link.owner, link.key),
            )
            .lastOrNull;
  }

  /// Fremde können Zeichen schicken, so viele sie wollen. Deshalb gibt es eine
  /// Mitteilung, bis jemand nachsieht.
  Future<void> markReportsRead() async {
    final fresh = [
      for (final report in reports)
        if (_seen.add('report ${report.signal.id}')) report,
    ];
    if (fresh.isNotEmpty) await _keepSet('seen', _seen);
  }

  Future<void> finishReport(Report report) =>
      host.forgetSignal(report.signal.id);

  // Aufräumen.

  /// Die Zeit, nach der gelöscht wird: der frühere Wert aus Geräteuhr und
  /// jüngster Karte. Geht die Uhr vor, trifft es so nichts Laufendes.
  DateTime get _surely {
    final newest = cards
        .where((c) => !c.pending)
        .fold<DateTime?>(
          null,
          (a, c) => a == null || c.at.isAfter(a) ? c.at : a,
        );
    return newest == null || newest.isAfter(now) ? now : newest;
  }

  /// Entfernt Eigenes, das niemand mehr sieht: seit 30 Tagen abgelaufene Fragen
  /// ohne Antwort und alte Hinweise, dass man sich kümmert. Jede Karte höchstens
  /// einmal, auch wenn ein zweites eigenes Gerät dasselbe tut.
  Future<void> _sweep() async {
    if (_sweeping || !_isComplete) return;
    final sure = _surely;
    final old = [
      for (final q in questions)
        if (q.isOwn &&
            !q.value.solved &&
            _answersTo(q).isEmpty &&
            sure.difference(q.value.until) > const Duration(days: 30))
          q.card,
      for (final card in cards)
        if (card.isOwn &&
            card.kind == handKind &&
            sure.difference(card.at) > const Duration(days: 1))
          card,
    ].where((c) => !c.pending && _swept.add(c.id)).toList();
    if (old.isEmpty) return;
    _sweeping = true;
    try {
      for (final card in old) {
        if (isClosed) return;
        await removeCard(card);
      }
    } on PluginException {
      // Beim nächsten Start noch einmal.
    } finally {
      _sweeping = false;
    }
  }

  /// Ob alles geladen ist. Vorher könnte eine Antwort noch fehlen.
  bool get _isComplete => ready && !isLoading && !hasOlder;

  // Meldungen.

  Future<void> _keep(String key, Object? value) async {
    try {
      await host.write(key, value);
    } on PluginException {
      // Schlimmstenfalls kommt eine Meldung doppelt.
    }
  }

  /// Gekürzt wird nach Alter. Was gerade nicht zu sehen ist, kann noch laden.
  Future<void> _keepSet(String key, Set<String> ids) {
    while (ids.length > 2000) {
      ids.remove(ids.first);
    }
    return _keep(key, ids.toList());
  }

  void _keepTold() => unawaited(_keepSet('told', _told));

  /// Meldet Antworten sofort, passende Fragen nur in den gewählten Stunden, und
  /// alles nur einmal.
  @override
  void changed() {
    if (!restored) return;
    _tellAnswers();
    _tellFitting();
    _tellReports();
    unawaited(_sweep());
  }

  void _tellAnswers() {
    final from = _newsFrom;
    if (from == null) return;
    final news = <String>[];
    var told = false;
    for (final q in questions) {
      final mine = q.isOwn ? null : helped(q);
      if (mine != null && mine.isOwn && mine.card.at.isAfter(from)) {
        if (_told.add('${mine.id} half')) {
          told = true;
          if (q.id != viewing) news.add(_say('Deine Antwort hat geholfen', q));
        }
      }
      final unseen = _unseen(q);
      final fresh = [
        for (final answer in unseen)
          if (_told.add(answer.id)) answer,
      ];
      if (fresh.isEmpty) continue;
      told = true;
      // Je Frage höchstens eine Meldung, bis jemand nachgesehen hat.
      if (q.id == viewing || fresh.length < unseen.length) continue;
      news.add(
        _say(
          '${fresh.first.value.asks ? 'Neue Rückfrage' : 'Neue Antwort'} zu '
          '${q.isOwn ? 'deiner' : 'einer vorgemerkten'} Frage',
          q,
        ),
      );
    }
    if (told) _keepTold();
    if (news.isEmpty) return;
    host.notify(
      news.length == 1 ? news.single : 'Neues zu ${news.length} Fragen',
    );
  }

  String _say(String what, Entry<Question> question) =>
      verbatim ? '$what: „${question.value.title}“' : what;

  void _tellFitting() {
    if (!helper.active || !helper.isAwake(now)) return;
    final fresh = [
      for (final q in fitting)
        if (!_told.contains(q.id) && !_isTaken(q)) q,
    ];
    if (fresh.isEmpty) return;
    _told.addAll([for (final q in fresh) q.id]);
    _keepTold();
    final first = fresh.first;
    host.notify(
      fresh.length > 1
          ? '${fresh.length} neue Fragen, bei denen du helfen könntest'
          : verbatim
          ? '${shortName(first.sender)} fragt: „${first.value.title}“'
          : 'Eine neue Frage zu „${first.value.topic.label}“',
    );
  }

  /// Kümmert sich jemand, wartet die Meldung kurz. Nicht länger: Sonst könnte
  /// einer allein alle anderen ausschließen.
  bool _isTaken(Entry<Question> question) =>
      now.difference(question.since) < const Duration(minutes: 15) &&
      hands(question).isNotEmpty;

  void _tellReports() {
    final unseen = [
      for (final report in reports)
        if (!_seen.contains('report ${report.signal.id}')) report,
    ];
    final fresh = [
      for (final report in unseen)
        if (_told.add('report ${report.signal.id}')) report,
    ];
    if (fresh.isEmpty) return;
    _keepTold();
    if (viewing == viewingReports || fresh.length < unseen.length) return;
    host.notify('In einem deiner Kreise wurde etwas gemeldet');
  }
}
