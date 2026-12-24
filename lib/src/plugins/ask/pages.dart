import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'parts.dart';
import 'question.dart';
import 'store.dart';

Widget _start(AskStore store) =>
    BoardsView(store: store, words: askBoards, isStart: true);

void _open(BuildContext context, AskStore store, Entry<Question> entry) =>
    openPage<void>(context, QuestionPage(store: store, id: entry.id));

/// Alle offenen Fragen.
class QuestionsPage extends StatelessWidget {
  QuestionsPage({super.key, required PluginHost host})
    : store = AskStore.of(host);

  final AskStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final (mine, open) = (store.mine, store.open);
      return WithAction(
        actionKey: const Key('ask-new'),
        label: 'Frage stellen',
        icon: Icons.question_mark,
        onPressed: () => openPage<bool>(context, EditQuestion(store: store)),
        child: PageList(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('ask-boards'),
                onPressed: () => openPage<void>(
                  context,
                  BoardsView(store: store, words: askBoards),
                ),
                icon: const Icon(Icons.groups_outlined),
                label: Text(
                  store.boards.length == 1
                      ? store.boards.single.name
                      : '${store.boards.length} Kreise',
                ),
              ),
            ),
            if (mine.isNotEmpty) ...[
              const Heading('Deine Fragen'),
              for (final entry in mine)
                QuestionBubble(
                  store: store,
                  entry: entry,
                  onOpen: () => _open(context, store, entry),
                ),
              const Heading('Von anderen'),
            ],
            for (final entry in open)
              QuestionBubble(
                store: store,
                entry: entry,
                onOpen: () => _open(context, store, entry),
              ),
            if (open.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: store.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : const EmptyHint(
                        icon: Icons.sentiment_satisfied_alt,
                        text: 'Gerade braucht niemand Hilfe',
                      ),
              ),
          ],
        ),
      );
    },
  );
}

/// Womit man helfen mag, und was gerade dazu passt.
class HelpPage extends StatelessWidget {
  HelpPage({super.key, required PluginHost host}) : store = AskStore.of(host);

  final AskStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final helper = store.helper;
      final fitting = store.fitting;
      void set(Helper value) => attempt(context, () => store.setHelper(value));
      Set<T> toggle<T>(Set<T> all, T value) =>
          all.contains(value) ? ({...all}..remove(value)) : {...all, value};
      return PageList(
        children: [
          const Heading(
            'Womit kennst du dich aus?',
            hint:
                'Das bleibt auf diesem Gerät. Niemand sieht, was du '
                'angekreuzt hast, und niemand kann dich dazu anschreiben.',
          ),
          const SizedBox(height: 4),
          Choices(
            values: Topic.values,
            selected: helper.topics.contains,
            label: (topic) => topic.label,
            icon: (topic) => topic.icon,
            keyOf: (topic) => Key('topic-${topic.name}'),
            onTap: (topic) =>
                set(helper.copyWith(topics: toggle(helper.topics, topic))),
          ),
          if (helper.topics.isNotEmpty) ...[
            const Heading('Wie magst du helfen?'),
            Choices(
              values: Way.values,
              selected: helper.ways.contains,
              label: (way) => way.label,
              icon: (way) => way.icon,
              keyOf: (way) => Key('way-${way.name}'),
              onTap: (way) =>
                  set(helper.copyWith(ways: toggle(helper.ways, way))),
            ),
            if (helper.ways.contains(Way.meet)) ...[
              const SizedBox(height: 14),
              PlaceField(
                host: store.host,
                value: helper.home,
                label: 'Dein Ort, bleibt auf diesem Gerät',
                onChanged: (place) => set(helper.copyWith(home: () => place)),
              ),
              Text('Bis ${helper.km} km'),
              Slider(
                value: helper.km.toDouble(),
                min: 1,
                max: 50,
                onChanged: (km) => set(helper.copyWith(km: km.round())),
              ),
            ],
            SwitchListTile(
              key: const Key('ask-notify'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Bei passenden Fragen melden'),
              subtitle: Text(
                helper.active
                    ? 'Zwischen ${helper.from} und ${helper.to} Uhr, solange '
                          'sich noch niemand kümmert'
                    : 'Aus',
              ),
              value: helper.active,
              onChanged: (active) => set(helper.copyWith(active: active)),
            ),
            if (helper.active)
              RangeSlider(
                min: 0,
                max: 24,
                divisions: 24,
                labels: RangeLabels('${helper.from}', '${helper.to}'),
                values: RangeValues(
                  helper.from.toDouble().clamp(0, helper.to.toDouble()),
                  helper.to.toDouble(),
                ),
                onChanged: (hours) {
                  if (hours.end - hours.start < 1) return;
                  set(
                    helper.copyWith(
                      from: hours.start.round().clamp(0, 23),
                      to: hours.end.round(),
                    ),
                  );
                },
              ),
            Heading(
              fitting.isEmpty
                  ? 'Gerade passt keine Frage zu dir'
                  : 'Hier könntest du helfen',
            ),
            for (final entry in fitting)
              QuestionBubble(
                store: store,
                entry: entry,
                onOpen: () => _open(context, store, entry),
              ),
          ],
        ],
      );
    },
  );
}

/// Was schon einmal geholfen hat.
class SolvedPage extends StatefulWidget {
  const SolvedPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<SolvedPage> createState() => _SolvedPageState();
}

class _SolvedPageState extends State<SolvedPage> {
  late final _store = AskStore.of(widget.host);
  String _words = '';

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) {
      final skin = context.skin;
      final solved = _store.solved(_words);
      return PageList(
        children: [
          TextField(
            key: const Key('ask-search'),
            onChanged: (words) => setState(() => _words = words.trim()),
            decoration: const InputDecoration(
              labelText: 'Hat das schon jemand gefragt?',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 16),
          for (final entry in solved)
            Panel(
              onTap: () => _open(context, _store, entry),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(
                    entry.value.title,
                    style: TextStyle(
                      color: skin.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  EmojiText(
                    entry.value.solution,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: skin.text, height: 1.4),
                  ),
                  const SizedBox(height: 6),
                  Facts([entry.value.topic.label, showAgo(entry.since)]),
                ],
              ),
            ),
          if (solved.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: EmptyHint(
                icon: Icons.lightbulb_outline,
                text: _words.isEmpty
                    ? 'Hier sammeln sich gelöste Fragen'
                    : 'Dazu gibt es noch nichts',
              ),
            ),
        ],
      );
    },
  );
}

/// Eine Frage mit allem, was man dazu tun kann.
class QuestionPage extends StatelessWidget {
  const QuestionPage({super.key, required this.store, required this.id});

  final AskStore store;
  final String id;

  Future<void> _help(BuildContext context, Entry<Question> entry) async {
    String? chat;
    final done = await attempt(context, () async {
      chat = await store.help(entry);
    });
    if (!done || !context.mounted) return;
    Navigator.pop(context);
    store.host.openChat(chat!);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final entry = store.question(id);
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.question_mark,
            text: 'Diese Frage gibt es nicht mehr',
          ),
        );
      }
      final question = entry.value;
      final open = question.isOpen(store.now);
      final hands = store.hands(entry);
      final chats = chatsAbout(store, entry);
      return Scaffold(
        appBar: AppBar(
          title: Text(question.topic.label),
          actions: [
            CardMenu(
              host: store.host,
              card: entry.card,
              moderates: store.moderates(entry.boardId),
              onGone: () => Navigator.maybePop(context),
            ),
          ],
        ),
        body: PageList(
          children: [
            Row(
              children: [
                store.host.avatar(entry.sender),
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
                        showAgo(entry.since),
                        store.board(entry.boardId)?.name,
                        question.place == null
                            ? null
                            : showPlace(question.place!),
                        showDistance(store.helper.home, question.place),
                      ]),
                    ],
                  ),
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
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final way in question.ways) Tag(way.label, icon: way.icon),
              ],
            ),
            const SizedBox(height: 20),
            if (question.solution.isNotEmpty)
              Notice(
                icon: Icons.lightbulb_outline,
                title: 'Das hat geholfen',
                text: question.solution,
              ),
            if (hands.isNotEmpty && open)
              Notice(
                icon: Icons.front_hand_outlined,
                text: hands.any((h) => h.isOwn)
                    ? 'Du kümmerst dich schon darum.'
                    : '${shortName(hands.first.sender)} kümmert sich schon. '
                          'Wenn du es besser weißt, melde dich trotzdem.',
              ),
            if (entry.isOwn) ...[
              for (final chat in chats)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.forum_outlined),
                  title: Text(chat.name),
                  subtitle: chat.lastText == null ? null : Text(chat.lastText!),
                  onTap: () {
                    Navigator.pop(context);
                    store.host.openChat(chat.id);
                  },
                ),
              if (!question.solved)
                FilledButton.icon(
                  key: const Key('ask-solve'),
                  onPressed: () => solve(context, store, entry),
                  icon: const Icon(Icons.check),
                  label: const Text('Ist gelöst'),
                ),
              if (!open && !question.solved)
                OutlinedButton(
                  key: const Key('ask-again'),
                  onPressed: () => attempt(context, () => store.reopen(entry)),
                  child: const Text('Noch einmal fragen'),
                ),
            ] else if (open)
              FilledButton.icon(
                key: const Key('ask-help'),
                onPressed: () => _help(context, entry),
                icon: const Icon(Icons.front_hand_outlined),
                label: const Text('Ich kann helfen'),
              )
            else if (!question.solved)
              Text(
                'Diese Frage ist nicht mehr offen.',
                style: TextStyle(color: skin.textMuted),
              ),
          ],
        ),
      );
    },
  );
}

/// Fragt, was geholfen hat, und schließt die Frage.
Future<void> solve(
  BuildContext context,
  AskStore store,
  Entry<Question> entry, {
  String? chatId,
}) async {
  final solution = await askText(
    context,
    title: 'Schön! Was hat geholfen?',
    action: 'Abschließen',
    label: 'Kurz für den Nächsten, der das fragt',
    note:
        'Das können alle im Kreis lesen. Du kannst es auch leer lassen, dann '
        'verschwindet die Frage einfach.',
    maxLength: Question.maxText,
    lines: 6,
    required: false,
  );
  if (solution == null || !context.mounted) return;
  if (!await checkPersonal(context, solution) || !context.mounted) return;
  await attempt(
    context,
    () => store.solve(entry, solution: solution, chatId: chatId),
    done: 'Abgeschlossen',
  );
}

class EditQuestion extends StatefulWidget {
  const EditQuestion({super.key, required this.store});

  final AskStore store;

  @override
  State<EditQuestion> createState() => _EditQuestionState();
}

class _EditQuestionState extends State<EditQuestion> {
  final _title = TextEditingController();
  final _text = TextEditingController();
  Topic? _topic;
  Urgency _urgency = Urgency.today;
  Set<Way> _ways = {Way.chat};
  PluginPlace? _place;
  late String? _board = widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  String? get _missing => _title.text.trim().isEmpty
      ? 'Schreib deine Frage in einem Satz.'
      : _topic == null
      ? 'Wähle, worum es geht, damit die Richtigen sie sehen.'
      : _ways.isEmpty
      ? 'Wähle, wie dir jemand helfen kann.'
      : _ways.contains(Way.meet) && _place == null
      ? 'Zum Vorbeikommen braucht es einen Ort.'
      : null;

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    if (!await checkPersonal(context, '$title\n$text') || !context.mounted) {
      return false;
    }
    return attempt(
      context,
      () => widget.store.ask(
        _board!,
        Question(
          title: title,
          text: text,
          topic: _topic!,
          urgency: _urgency,
          ways: _ways,
          place: _ways.contains(Way.meet) ? _place : null,
          until: widget.store.now.add(_urgency.span),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final similar = _title.text.trim().length < 5
        ? const <Entry<Question>>[]
        : widget.store.solved(_title.text.trim()).take(3).toList();
    return FormPage(
      title: 'Frage stellen',
      action: 'Fragen',
      missing: _missing,
      onSave: _save,
      children: [
        FormText(
          key: const Key('ask-title'),
          controller: _title,
          label: 'Deine Frage',
          hint: 'Wie bekomme ich meine Fotos vom Handy auf den Computer?',
          maxLength: Question.maxTitle,
          lines: 3,
          onChanged: (_) => setState(() {}),
        ),
        for (final entry in similar)
          Notice(
            icon: Icons.lightbulb_outline,
            title: entry.value.title,
            text: entry.value.solution,
          ),
        FormText(
          key: const Key('ask-text'),
          controller: _text,
          label: 'Was hast du schon versucht?',
          maxLength: Question.maxText,
          lines: 8,
        ),
        const Heading('Worum geht es?'),
        Choices(
          values: Topic.values,
          selected: (topic) => topic == _topic,
          label: (topic) => topic.label,
          icon: (topic) => topic.icon,
          keyOf: (topic) => Key('topic-${topic.name}'),
          onTap: (topic) => setState(() => _topic = topic),
        ),
        Heading('Wie eilig ist es?', hint: _urgency.hint),
        Choices(
          values: Urgency.values,
          selected: (urgency) => urgency == _urgency,
          label: (urgency) => urgency.label,
          keyOf: (urgency) => Key('urgency-${urgency.name}'),
          onTap: (urgency) => setState(() => _urgency = urgency),
        ),
        const Heading('Wie kann dir jemand helfen?'),
        Choices(
          values: Way.values,
          selected: _ways.contains,
          label: (way) => way.label,
          icon: (way) => way.icon,
          keyOf: (way) => Key('way-${way.name}'),
          onTap: (way) => setState(
            () => _ways = _ways.contains(way)
                ? ({..._ways}..remove(way))
                : {..._ways, way},
          ),
        ),
        if (_ways.contains(Way.meet)) ...[
          const SizedBox(height: 14),
          PlaceField(
            host: widget.store.host,
            value: _place,
            onChanged: (place) => setState(() => _place = place),
          ),
        ],
        if (_topic == Topic.money || _topic == Topic.papers)
          const Notice(
            text:
                'Antworten kommen von Privatleuten und ersetzen keine '
                'Rechts- oder Steuerberatung.',
          ),
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'In welchem Kreis?',
          onChanged: (id) => setState(() => _board = id),
        ),
      ],
    );
  }
}
