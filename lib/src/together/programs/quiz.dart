import 'package:material_ui/material_ui.dart';

import '../program.dart';
import 'quiz_questions.dart';

const _maxQuestions = 30;
const _maxAnswers = 4;

/// Eine Frage mit zwei bis vier Antworten.
class QuizQuestion {
  const QuizQuestion(this.text, this.answers, this.right);

  final String text;
  final List<String> answers;

  /// Stelle der richtigen Antwort.
  final int right;

  Json toJson() => {'text': text, 'answers': answers, 'right': right};

  static QuizQuestion? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final text = textIn(json['text'], 200);
    final answers = switch (json['answers']) {
      final List<Object?> list => [for (final a in list) ?textIn(a, 100)],
      _ => const <String>[],
    };
    final right = intIn(json['right'], 0, answers.length - 1);
    return text == null ||
            right == null ||
            answers.length < 2 ||
            answers.length > _maxAnswers
        ? null
        : QuizQuestion(text, answers, right);
  }
}

/// Der Stand eines Quiz. Jede und jeder spielt im eigenen Tempo, die erste
/// Antwort auf eine Frage gilt.
class QuizGame {
  QuizGame._(this.questions, this.author);

  static QuizGame? read(
    String starter,
    Json data,
    Iterable<ProgramMove> moves,
  ) {
    final questions = switch (data['questions']) {
      final List<Object?> list => list.map(QuizQuestion.fromJson).toList(),
      _ => const <QuizQuestion?>[],
    };
    // Fehlte eine, stimmten die Nummern nicht mehr.
    if (questions.isEmpty ||
        questions.length > _maxQuestions ||
        questions.contains(null)) {
      return null;
    }
    final game = QuizGame._(
      questions.nonNulls.toList(),
      data['own'] == true ? starter : null,
    );
    for (final move in moves) {
      final question = intIn(move.data['question'], 0, questions.length - 1);
      if (question == null || move.by == game.author) continue;
      final answer = intIn(
        move.data['answer'],
        0,
        game.questions[question].answers.length - 1,
      );
      if (answer == null) continue;
      game.given
          .putIfAbsent(move.by, () => {})
          .putIfAbsent(question, () => answer);
    }
    return game;
  }

  final List<QuizQuestion> questions;

  /// Wer die Fragen geschrieben hat und deshalb nicht mitspielt.
  final String? author;

  /// Antworten je Person und Frage.
  final given = <String, Map<int, int>>{};

  /// Die nächste offene Frage. `null`: fertig.
  int? next(String user) {
    final answers = given[user] ?? const <int, int>{};
    for (var i = 0; i < questions.length; i++) {
      if (!answers.containsKey(i)) return i;
    }
    return null;
  }

  bool isDone(String user) => user == author || next(user) == null;

  int right(String user) => [
    for (final MapEntry(:key, :value) in (given[user] ?? const {}).entries)
      if (questions[key].right == value) key,
  ].length;
}

class Quiz extends ChatProgram {
  const Quiz();

  @override
  String get id => 'quiz';
  @override
  String get name => 'Quiz';
  @override
  String get tagline => 'Fertige oder eigene Fragen, jeder in seinem Tempo.';
  @override
  IconData get icon => Icons.quiz_outlined;

  @override
  Future<NewCard?> setUp(BuildContext context) =>
      openPage<NewCard>(context, const _SetUp());

  @override
  Widget buildCard(BuildContext context, ProgramTable table) {
    final skin = context.skin;
    final game = QuizGame.read(table.starter, table.data, table.moves);
    if (game == null) {
      return Text(
        'Die Karte ist unlesbar',
        style: TextStyle(color: skin.textMuted),
      );
    }
    final me = table.me;
    final done = game.isDone(me);
    final finished = game.given.keys.where(game.isDone).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          game.author == me
              ? 'Deine Fragen'
              : done
              ? 'Du hast ${game.right(me)} von ${game.questions.length} richtig'
              : game.questions.length == 1
              ? 'Eine Frage'
              : '${game.questions.length} Fragen',
          key: const Key('quiz-status'),
          style: TextStyle(color: skin.text),
        ),
        if (finished > 0)
          Text(
            finished == 1
                ? 'Eine Person hat alles beantwortet'
                : '$finished Personen haben alles beantwortet',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('quiz-open'),
          onPressed: () => table.open(context),
          child: Text(
            done
                ? 'Ergebnis ansehen'
                : (game.given[me]?.isEmpty ?? true)
                ? 'Mitspielen'
                : 'Weiterspielen',
          ),
        ),
      ],
    );
  }

  @override
  Widget buildPage(BuildContext context, ProgramTable table) =>
      _Page(table: table);
}

class _Page extends StatefulWidget {
  const _Page({required this.table});

  final ProgramTable table;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  /// Die Frage, deren Auflösung gerade zu sehen ist.
  int? _shown;

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final game = QuizGame.read(table.starter, table.data, table.moves);
    if (game == null) return const SizedBox.shrink();
    final current =
        _shown ?? (game.isDone(table.me) ? null : game.next(table.me));
    return current == null
        ? _results(game, table)
        : _question(game, table, current);
  }

  Widget _question(QuizGame game, ProgramTable table, int index) {
    final skin = context.skin;
    final question = game.questions[index];
    final given = game.given[table.me]?[index];
    final last = index == game.questions.length - 1;
    return Column(
      children: [
        Expanded(
          child: PageList(
            children: [
              Text(
                'Frage ${index + 1} von ${game.questions.length}',
                style: TextStyle(color: skin.textMuted),
              ),
              const SizedBox(height: 8),
              EmojiText(
                question.text,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 22,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 20),
              for (final (a, answer) in question.answers.indexed)
                _answer(question, index, a, answer, given),
            ],
          ),
        ),
        if (given != null)
          BottomActions(
            note: given == question.right ? 'Richtig' : 'Leider falsch',
            primary: FilledButton(
              key: const Key('quiz-next'),
              onPressed: () => setState(() => _shown = null),
              child: Text(last ? 'Zum Ergebnis' : 'Nächste Frage'),
            ),
          ),
      ],
    );
  }

  Widget _answer(
    QuizQuestion question,
    int index,
    int number,
    String text,
    int? given,
  ) {
    final skin = context.skin;
    final right = given != null && number == question.right;
    final wrong = given == number && !right;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton(
        key: Key('quiz-answer-$number'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.all(16),
          alignment: Alignment.centerLeft,
          foregroundColor: skin.text,
          disabledForegroundColor: right || wrong ? skin.text : skin.textMuted,
          side: BorderSide(
            color: right
                ? skin.accent
                : wrong
                ? skin.danger
                : skin.divider,
            width: right || wrong ? 2 : 1,
          ),
        ),
        onPressed: given != null
            ? null
            : () {
                setState(() => _shown = index);
                widget.table.play(context, {
                  'question': index,
                  'answer': number,
                });
              },
        child: Row(
          children: [
            Expanded(child: EmojiText(text)),
            if (right) Icon(Icons.check, size: 20, color: skin.accent),
            if (wrong) Icon(Icons.close, size: 20, color: skin.danger),
          ],
        ),
      ),
    );
  }

  Widget _results(QuizGame game, ProgramTable table) {
    final skin = context.skin;
    final done = game.given.keys.where(game.isDone).toList()
      ..sort((a, b) => game.right(b).compareTo(game.right(a)));
    final open = game.given.keys.where((u) => !game.isDone(u));
    return PageList(
      children: [
        Panel(
          title: 'Ergebnis',
          hint: done.isEmpty ? 'Noch hat niemand alles beantwortet.' : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final user in done)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: EmojiText(table.nameOf(user))),
                      Text(
                        '${game.right(user)} von ${game.questions.length}',
                        key: Key('quiz-result-$user'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              if (open.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: EmojiText(
                    'Noch dabei: ${open.map(table.nameOf).join(', ')}',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
        for (final (i, question) in game.questions.indexed)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  question.text,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final (a, answer) in question.answers.indexed)
                  _resultLine(game, table, done, i, a, answer),
              ],
            ),
          ),
      ],
    );
  }

  Widget _resultLine(
    QuizGame game,
    ProgramTable table,
    List<String> done,
    int question,
    int number,
    String answer,
  ) {
    final skin = context.skin;
    final right = game.questions[question].right == number;
    final who = [
      for (final user in done)
        if (game.given[user]?[question] == number) table.nameOf(user),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            child: right
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: skin.accent,
                    semanticLabel: 'Richtig',
                  )
                : null,
          ),
          Expanded(
            child: EmojiText(
              who.isEmpty ? answer : '$answer (${who.join(', ')})',
              style: TextStyle(color: right ? skin.text : skin.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Eine Frage beim Schreiben.
class _Draft {
  final text = EmojiTextController();
  final answers = List.generate(_maxAnswers, (_) => EmojiTextController());
  int right = 0;

  void dispose() {
    text.dispose();
    for (final answer in answers) {
      answer.dispose();
    }
  }

  /// `null`: unvollständig.
  QuizQuestion? get question {
    final filled = [
      for (final (i, a) in answers.indexed)
        if (textIn(a.text, 100) case final answer?) (i, answer),
    ];
    final right = filled.indexWhere((f) => f.$1 == this.right);
    final text = textIn(this.text.text, 200);
    return text == null || filled.length < 2 || right < 0
        ? null
        : QuizQuestion(text, [for (final f in filled) f.$2], right);
  }
}

class _SetUp extends StatefulWidget {
  const _SetUp();

  @override
  State<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends State<_SetUp> {
  bool _own = false;
  String _topic = quizTopics.keys.first;
  int _count = 5;
  final _title = EmojiTextController(text: 'Quiz');
  final _drafts = [_Draft()];

  @override
  void dispose() {
    _title.dispose();
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  void _send() {
    final questions = _own
        ? [for (final draft in _drafts) ?draft.question]
        : ([...quizTopics[_topic]!]..shuffle()).take(_count).map(_mixed);
    Navigator.pop(
      context,
      NewCard(
        title: _own ? textIn(_title.text, 60) ?? 'Quiz' : 'Quiz: $_topic',
        data: {
          'own': _own,
          'questions': [for (final question in questions) question.toJson()],
        },
      ),
    );
  }

  /// Die richtige Antwort steht in der Sammlung vorn.
  static QuizQuestion _mixed(QuizQuestion question) {
    final answers = [...question.answers]..shuffle();
    return QuizQuestion(
      question.text,
      answers,
      answers.indexOf(question.answers[question.right]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ready = !_own || _drafts.every((d) => d.question != null);
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(title: const Text('Quiz')),
      body: Column(
        children: [
          Expanded(
            child: PageList(
              children: [
                Segments<bool>(
                  values: const [false, true],
                  selected: _own,
                  label: (own) => own ? 'Eigene Fragen' : 'Fertige Fragen',
                  keyOf: (own) => Key('quiz-own-$own'),
                  onSelected: (own) => setState(() => _own = own),
                ),
                if (_own) ..._ownFields(skin) else ..._ready(),
              ],
            ),
          ),
          BottomActions(
            note: ready ? null : 'Jede Frage braucht zwei Antworten.',
            primary: FilledButton(
              key: const Key('quiz-create'),
              onPressed: ready ? _send : null,
              child: const Text('In den Chat stellen'),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _ready() => [
    const Heading('Thema'),
    Choices<String>(
      values: quizTopics.keys,
      selected: (t) => t == _topic,
      label: (t) => t,
      keyOf: (t) => Key('quiz-topic-$t'),
      onTap: (t) => setState(() => _topic = t),
    ),
    const Heading('Anzahl der Fragen'),
    Choices<int>(
      values: const [5, 10],
      selected: (n) => n == _count,
      label: (n) => '$n',
      onTap: (n) => setState(() => _count = n),
    ),
  ];

  List<Widget> _ownFields(SkinTokens skin) => [
    const SizedBox(height: 16),
    TextField(
      key: const Key('quiz-title'),
      controller: _title,
      maxLength: 60,
      decoration: const InputDecoration(labelText: 'Titel', counterText: ''),
    ),
    const SizedBox(height: 16),
    for (final (i, draft) in _drafts.indexed)
      Panel(
        key: ObjectKey(draft),
        title: 'Frage ${i + 1}',
        hint: 'Markiere die richtige Antwort.',
        child: Column(
          children: [
            TextField(
              key: Key('quiz-text-$i'),
              controller: draft.text,
              maxLength: 200,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Frage',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            for (final (a, answer) in draft.answers.indexed)
              Row(
                children: [
                  IconButton(
                    key: Key('quiz-right-$i-$a'),
                    tooltip: 'Antwort ${a + 1} ist richtig',
                    onPressed: () => setState(() => draft.right = a),
                    icon: Icon(
                      draft.right == a
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: draft.right == a ? skin.accent : skin.textMuted,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: TextField(
                        key: Key('quiz-option-$i-$a'),
                        controller: answer,
                        maxLength: 100,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: a < 2
                              ? 'Antwort ${a + 1}'
                              : 'Antwort ${a + 1} (freiwillig)',
                          counterText: '',
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            if (_drafts.length > 1)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    setState(() => _drafts.remove(draft));
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => draft.dispose(),
                    );
                  },
                  child: const Text('Frage entfernen'),
                ),
              ),
          ],
        ),
      ),
    if (_drafts.length < _maxQuestions)
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('quiz-more'),
          onPressed: () => setState(() => _drafts.add(_Draft())),
          icon: const Icon(Icons.add),
          label: const Text('Weitere Frage'),
        ),
      ),
  ];
}
