import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'answer.dart';
import 'composer.dart';
import 'edit_page.dart';
import 'parts.dart';
import 'pictures.dart';
import 'question.dart';
import 'safety.dart';
import 'solve.dart';
import 'store.dart';

/// Eine Frage als eigene Seite.
class QuestionPage extends StatelessWidget {
  const QuestionPage({super.key, required this.store, required this.id});

  final AskStore store;
  final String id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Frage')),
    body: QuestionView(
      store: store,
      id: id,
      onGone: () => Navigator.maybePop(context),
      beforeChat: () => Navigator.pop(context),
    ),
  );
}

/// Eine Frage mit ihren Antworten und dem Eingabefeld darunter.
class QuestionView extends StatefulWidget {
  const QuestionView({
    super.key,
    required this.store,
    required this.id,
    this.onGone,
    this.beforeChat,
  });

  final AskStore store;
  final String id;

  /// Nach dem Entfernen oder Blockieren.
  final VoidCallback? onGone;
  final VoidCallback? beforeChat;

  @override
  State<QuestionView> createState() => _QuestionViewState();
}

class _QuestionViewState extends State<QuestionView>
    with WidgetsBindingObserver {
  AskStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_read);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _see();
  }

  @override
  void didUpdateWidget(QuestionView old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _see();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_read);
    if (_store.viewing == widget.id) _store.viewing = null;
    super.dispose();
  }

  /// Liegt das Telefon in der Tasche, ist nichts gelesen, auch wenn die Frage
  /// noch offen ist.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _see();
    } else if (_store.viewing == widget.id) {
      _store.viewing = null;
    }
  }

  void _see() {
    _store.viewing = widget.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  }

  void _read() {
    if (_store.viewing != widget.id) return;
    if (_store.question(widget.id) case final entry?) _store.markRead(entry);
  }

  void _openChat(String id) {
    widget.beforeChat?.call();
    _store.host.openChat(id);
  }

  Future<void> _help(Entry<Question> entry) async {
    if (_store.helpChat(entry) case final chat?) return _openChat(chat.id);
    final message = await askText(
      context,
      title: 'Zu zweit helfen',
      action: 'Senden',
      label: 'Deine erste Nachricht',
      note:
          'Damit beginnt ein Gespräch mit ${shortName(entry.sender)}. Im Kreis '
          'steht, dass du dich kümmerst.',
      maxLength: Question.maxText,
      lines: 6,
    );
    if (message == null || !mounted) return;
    String? chat;
    await attempt(context, () async {
      chat = await _store.help(entry, message: message);
    });
    if (chat != null && mounted) _openChat(chat!);
  }

  Future<void> _solve(Entry<Question> entry) async {
    final done = await solve(context, _store, entry);
    if (done && mounted && _store.question(entry.id) == null) {
      widget.onGone?.call();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final entry = _store.question(widget.id);
      if (entry == null) {
        return const EmptyHint(
          icon: Icons.question_mark,
          text: 'Diese Frage gibt es nicht mehr',
        );
      }
      return Column(
        children: [
          Expanded(
            child: PageList(
              key: PageStorageKey(entry.id),
              children: [
                ..._question(context, entry),
                ..._actions(context, entry),
                ..._answers(context, entry),
              ],
            ),
          ),
          Composer(key: ValueKey(entry.id), store: _store, entry: entry),
        ],
      );
    },
  );

  List<Widget> _question(BuildContext context, Entry<Question> entry) {
    final skin = context.skin;
    final question = entry.value;
    return [
      Row(
        children: [
          _store.host.avatar(entry.sender),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.isOwn ? 'Du fragst' : shortName(entry.sender),
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Facts([
                  question.topic.label,
                  showAgo(entry.since),
                  if (_store.isChanged(entry)) 'bearbeitet',
                  _store.board(entry.boardId)?.name,
                  question.place == null ? null : showPlace(question.place!),
                  showDistance(_store.helper.home, question.place),
                ]),
              ],
            ),
          ),
          if (!entry.isOwn)
            IconButton(
              key: const Key('ask-watch'),
              tooltip: _store.isWatched(entry)
                  ? 'Nicht mehr vormerken'
                  : 'Vormerken, nur auf diesem Gerät',
              isSelected: _store.isWatched(entry),
              onPressed: () => attempt(
                context,
                () => _store.watch(entry, on: !_store.isWatched(entry)),
              ),
              icon: const Icon(Icons.bookmark_border),
              selectedIcon: Icon(Icons.bookmark, color: skin.accent),
            ),
          CardMenu(
            host: _store.host,
            card: entry.card,
            moderates: _store.moderates(entry.boardId),
            onRemove: _store.removeCard,
            onReport: (reason) => _store.report(entry.card, reason),
            reportNote: reportNote,
            onGone: widget.onGone,
            own: [
              if (!question.solved)
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    EditQuestion(store: _store, entry: entry),
                  ),
                )
              else
                (
                  Icons.replay,
                  'Wieder öffnen',
                  () => attempt(context, () => _store.reopen(entry)),
                ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 18),
      SelectableText(
        question.title,
        style: TextStyle(
          color: skin.text,
          fontSize: 24,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (question.text.isNotEmpty) ...[
        const SizedBox(height: 10),
        SelectableText(
          question.text,
          style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
        ),
      ],
      PictureRow(host: _store.host, images: entry.card.images),
      const SizedBox(height: 12),
      if (!entry.isOwn) ScamCaution('${question.title}\n${question.text}'),
      if (question.isOpen(_store.now)) ...[
        QuestionCaution(
          text: '${question.title}\n${question.text}',
          topic: question.topic,
        ),
        if (question.ways.any((way) => way != Way.chat))
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final way in question.ways) Tag(way.label, icon: way.icon),
              ],
            ),
          ),
      ],
    ];
  }

  List<Widget> _actions(BuildContext context, Entry<Question> entry) {
    final skin = context.skin;
    final question = entry.value;
    final open = question.isOpen(_store.now);
    if (entry.isOwn) {
      return [
        for (final chat in chatsAbout(_store, entry))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.forum_outlined),
            title: Text(chat.name),
            subtitle: const Text('Hilft dir im Gespräch'),
            onTap: () => _openChat(chat.id),
          ),
        if (!question.solved)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('ask-solve'),
                onPressed: () => _solve(entry),
                icon: const Icon(Icons.check),
                label: const Text('Ist gelöst'),
              ),
              if (!open)
                OutlinedButton(
                  key: const Key('ask-again'),
                  onPressed: () => attempt(context, () => _store.reopen(entry)),
                  child: const Text('Noch einmal fragen'),
                ),
            ],
          ),
      ];
    }
    if (!open) {
      return [
        if (!question.solved)
          Text(
            'Diese Frage ist abgelaufen. Antworten kannst du trotzdem.',
            style: TextStyle(color: skin.textMuted),
          ),
      ];
    }
    final hands = _store.hands(entry);
    final (mine, chat) = (hands.any((h) => h.isOwn), _store.helpChat(entry));
    return [
      if (mine)
        Notice(
          icon: Icons.front_hand_outlined,
          text: 'Im Kreis steht, dass du dich kümmerst.',
          actions: [
            TextButton(
              key: const Key('ask-let-go'),
              onPressed: () => attempt(
                context,
                () => _store.letGo(entry),
                done: 'Die Frage ist wieder frei',
              ),
              child: const Text('Doch nicht'),
            ),
          ],
        )
      else if (hands.isNotEmpty)
        Notice(
          icon: Icons.front_hand_outlined,
          text:
              '${shortName(hands.first.sender)} kümmert sich schon. Wenn du es '
              'besser weißt, melde dich trotzdem.',
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('ask-help'),
          onPressed: () => _help(entry),
          icon: Icon(
            chat == null ? Icons.front_hand_outlined : Icons.forum_outlined,
          ),
          label: Text(chat == null ? 'Zu zweit helfen' : 'Zum Gespräch'),
        ),
      ),
    ];
  }

  List<Widget> _answers(BuildContext context, Entry<Question> entry) {
    final question = entry.value;
    final (answers, helped) = (_store.answers(entry), _store.helped(entry));
    return [
      Heading(showAnswers(_store.proposals(entry))),
      if (question.solution.isNotEmpty)
        Notice(
          icon: Icons.lightbulb_outline,
          title: entry.isOwn
              ? 'Das hat dir geholfen'
              : 'Das hat ${shortName(entry.sender)} geholfen',
          text: question.solution,
        ),
      if (!entry.isOwn) ScamCaution(question.solution),
      if (question.solved && question.helped != null && helped == null)
        Notice(
          key: const Key('mark-lost'),
          text: _store.marked(entry) == null
              ? 'Die Antwort, die geholfen hat, ist hier nicht zu lesen. Sie '
                    'wurde entfernt oder geschrieben, bevor du dazukamst.'
              : 'Die Antwort, die geholfen hat, wurde danach geändert. Deshalb '
                    'ist sie nicht mehr hervorgehoben.',
        ),
      for (final answer in answers)
        AnswerPanel(
          key: Key('answer-${answer.id}'),
          store: _store,
          question: entry,
          answer: answer,
          helped: answer.id == helped?.id,
        ),
      if (answers.isEmpty && question.solution.isEmpty)
        Text(
          entry.isOwn
              ? 'Simul meldet sich, sobald jemand antwortet.'
              : 'Weißt du etwas dazu? Schreib es unten auf.',
          style: TextStyle(color: context.skin.textMuted),
        ),
    ];
  }
}

/// Eine Antwort oder Rückfrage mit allem, was man damit tun kann.
class AnswerPanel extends StatelessWidget {
  const AnswerPanel({
    super.key,
    required this.store,
    required this.question,
    required this.answer,
    required this.helped,
  });

  final AskStore store;
  final Entry<Question> question;
  final Entry<Answer> answer;

  /// Sie hat dem Fragenden geholfen.
  final bool helped;

  Future<void> _edit(BuildContext context) async {
    final text = await askText(
      context,
      title: answer.value.asks ? 'Text ändern' : 'Antwort ändern',
      action: 'Speichern',
      note: helped
          ? 'Danach ist sie nicht mehr als hilfreich markiert, bis '
                '${shortName(question.sender)} sie noch einmal markiert.'
          : '',
      initial: answer.value.text,
      maxLength: Answer.maxText,
      lines: 10,
    );
    if (text == null || text == answer.value.text || !context.mounted) return;
    if (!await checkPersonal(context, text) || !context.mounted) return;
    await attempt(context, () => store.changeAnswer(question, answer, text));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final value = answer.value;
    final fromAsker = answer.sender.id == question.sender.id;
    final thanks = store.thanks(answer);
    final thanked = thanks.contains(store.host.me.id);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (helped)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Tag(
                question.isOwn
                    ? 'Hat dir geholfen'
                    : 'Hat ${shortName(question.sender)} geholfen',
                icon: Icons.check_circle_outline,
                strong: true,
              ),
            ),
          Row(
            children: [
              store.host.avatar(answer.sender, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      answer.isOwn ? 'Du' : shortName(answer.sender),
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Facts([
                      if (value.asks) fromAsker ? 'Ergänzung' : 'Rückfrage',
                      showAgo(AskStore.sinceOf(question, answer)),
                      if (value.changed) 'bearbeitet',
                      if (store.isOutdated(question, answer))
                        'vor der Änderung der Frage geschrieben',
                    ]),
                  ],
                ),
              ),
              CardMenu(
                host: store.host,
                card: answer.card,
                moderates: store.moderates(answer.boardId),
                onRemove: store.removeCard,
                onReport: (reason) => store.report(answer.card, reason),
                reportNote: reportNote,
                own: [
                  (Icons.edit_outlined, 'Bearbeiten', () => _edit(context)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          SelectableText(
            value.text,
            style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
          ),
          PictureRow(host: store.host, images: answer.card.images, height: 120),
          if (!answer.isOwn) ScamCaution(value.text),
          if (!value.asks && (!answer.isOwn || thanks.isNotEmpty)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (question.isOwn && !answer.isOwn && !helped)
                  FilledButton.tonal(
                    key: Key('answer-helped-${answer.key}'),
                    onPressed: () => attempt(
                      context,
                      () => store.solve(question, by: answer),
                      done: 'Abgeschlossen',
                    ),
                    child: const Text('Das hat geholfen'),
                  ),
                if (!question.isOwn && !answer.isOwn)
                  TextButton.icon(
                    key: Key('answer-thanks-${answer.key}'),
                    onPressed: () => attempt(
                      context,
                      () => store.thank(answer, on: !thanked),
                    ),
                    icon: Icon(
                      thanked ? Icons.favorite : Icons.favorite_border,
                      size: 18,
                    ),
                    label: Text(
                      thanks.isEmpty
                          ? 'Hat mir auch geholfen'
                          : 'Hat auch ${thanks.length} anderen geholfen',
                    ),
                  )
                else if (thanks.isNotEmpty)
                  Text(
                    'Hat auch ${thanks.length} anderen geholfen',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
