import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'parts.dart';
import 'question.dart';
import 'question_page.dart';
import 'store.dart';

export 'edit_page.dart' show EditQuestion;
export 'question_page.dart' show QuestionPage;

Widget _start(AskStore store) =>
    BoardsView(store: store, words: askBoards, isStart: true);

void _open(BuildContext context, AskStore store, Entry<Question> entry) =>
    openPage<void>(context, QuestionPage(store: store, id: entry.id));

/// Alle offenen Fragen. Auf breiten Fenstern steht die gewählte daneben.
class QuestionsPage extends StatefulWidget {
  const QuestionsPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<QuestionsPage> createState() => _QuestionsPageState();
}

class _QuestionsPageState extends State<QuestionsPage> {
  late final _store = AskStore.of(widget.host);
  Topic? _topic;
  String? _selected;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) => LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 900) return _list(context, wide: false);
        final selected = _selected;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: _list(context, wide: true)),
            VerticalDivider(width: 1, color: context.skin.divider),
            Expanded(
              child: selected == null
                  ? const EmptyHint(
                      icon: Icons.question_answer_outlined,
                      text: 'Hier steht die Frage, die du auswählst',
                    )
                  : QuestionView(
                      store: _store,
                      id: selected,
                      onGone: () => setState(() => _selected = null),
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _list(BuildContext context, {required bool wide}) {
    final (mine, watched) = (_store.mine, _store.watched);
    final noted = {for (final q in watched) q.id};
    final open = [
      for (final q in _store.open)
        if (!noted.contains(q.id)) q,
    ];
    final topics = {for (final q in open) q.value.topic};
    final topic = topics.contains(_topic) ? _topic : null;
    final shown = [
      for (final q in open)
        if (topic == null || q.value.topic == topic) q,
    ];
    Widget tile(Entry<Question> entry) => QuestionTile(
      store: _store,
      entry: entry,
      selected: wide && entry.id == _selected,
      onOpen: () => wide
          ? setState(() => _selected = entry.id)
          : _open(context, _store, entry),
    );
    return WithAction(
      actionKey: const Key('ask-new'),
      label: 'Frage stellen',
      icon: Icons.add,
      onPressed: () => openPage<bool>(context, EditQuestion(store: _store)),
      child: PageList(
        children: [
          if (_store.reports.isNotEmpty)
            Notice(
              key: const Key('ask-reports'),
              icon: Icons.flag_outlined,
              strong: true,
              text: 'In deinem Kreis wurde etwas gemeldet.',
              actions: [
                TextButton(
                  onPressed: () =>
                      openPage<void>(context, ReportsPage(store: _store)),
                  child: const Text('Ansehen'),
                ),
              ],
            ),
          BoardBar(
            key: const Key('ask-boards'),
            store: _store,
            words: askBoards,
          ),
          if (mine.isNotEmpty) ...[
            const Heading('Deine Fragen'),
            for (final entry in mine) tile(entry),
          ],
          if (watched.isNotEmpty) ...[
            const Heading('Vorgemerkt'),
            for (final entry in watched) tile(entry),
          ],
          if (mine.isNotEmpty || watched.isNotEmpty)
            const Heading('Von anderen'),
          if (topics.length > 1 && open.length > 3)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Picker(
                key: const Key('ask-topic-filter'),
                label: 'Thema',
                values: topics.toList()
                  ..sort((a, b) => a.index.compareTo(b.index)),
                value: topic,
                show: (topic) => topic.label,
                none: 'Alle Themen',
                onChanged: (topic) => setState(() => _topic = topic),
              ),
            ),
          for (final entry in shown) tile(entry),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: _store.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : const EmptyHint(
                      icon: Icons.question_answer_outlined,
                      text: 'Keine offenen Fragen',
                    ),
            ),
        ],
      ),
    );
  }
}

/// Was gerade zu einem passt, und womit man helfen mag.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  late final _store = AskStore.of(widget.host);
  bool _editing = false;

  void _set(Helper value) => attempt(context, () => _store.setHelper(value));

  static Set<T> _toggle<T>(Set<T> all, T value) =>
      all.contains(value) ? ({...all}..remove(value)) : {...all, value};

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) {
      final (helper, fitting) = (_store.helper, _store.fitting);
      final isSet = helper.topics.isNotEmpty;
      return PageList(
        children: [
          if (isSet) ...[
            Heading(
              fitting.isEmpty
                  ? 'Gerade passt keine Frage zu dir'
                  : 'Hier könntest du helfen',
            ),
            for (final entry in fitting)
              QuestionTile(
                store: _store,
                entry: entry,
                onOpen: () => _open(context, _store, entry),
              ),
          ],
          if (isSet && !_editing)
            ListTile(
              key: const Key('ask-helper'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune),
              title: const Text('Womit du hilfst'),
              subtitle: Text(
                [
                  helper.topics.map((topic) => topic.label).join(', '),
                  helper.active
                      ? 'Meldungen von ${helper.from} bis ${helper.to} Uhr'
                      : 'Keine Meldungen',
                ].join('\n'),
              ),
              trailing: const Icon(Icons.expand_more),
              onTap: () => setState(() => _editing = true),
            )
          else
            ..._settings(context, helper),
        ],
      );
    },
  );

  List<Widget> _settings(BuildContext context, Helper helper) => [
    const Heading(
      'Womit kennst du dich aus?',
      hint:
          'Das bleibt auf diesem Gerät. Niemand sieht, was du angekreuzt hast, '
          'und niemand kann dich dazu anschreiben.',
    ),
    const SizedBox(height: 4),
    Choices(
      values: Topic.values,
      selected: helper.topics.contains,
      label: (topic) => topic.label,
      icon: (topic) => topic.icon,
      keyOf: (topic) => Key('topic-${topic.name}'),
      onTap: (topic) {
        setState(() => _editing = true);
        _set(helper.copyWith(topics: _toggle(helper.topics, topic)));
      },
    ),
    if (helper.topics.isNotEmpty) ...[
      const Heading('Wie magst du helfen?'),
      Choices(
        values: Way.values,
        selected: helper.ways.contains,
        label: (way) => way.label,
        icon: (way) => way.icon,
        keyOf: (way) => Key('way-${way.name}'),
        onTap: (way) => _set(helper.copyWith(ways: _toggle(helper.ways, way))),
      ),
      if (helper.ways.contains(Way.meet)) ...[
        const SizedBox(height: 14),
        PlaceField(
          host: _store.host,
          value: helper.home,
          label: 'Dein Ort, bleibt auf diesem Gerät',
          onChanged: (place) => _set(helper.copyWith(home: () => place)),
        ),
        Text('Bis ${helper.km} km'),
        Slider(
          value: helper.km.toDouble(),
          min: 1,
          max: 50,
          onChanged: (km) => _set(helper.copyWith(km: km.round())),
        ),
      ],
      SwitchListTile(
        key: const Key('ask-notify'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Bei passenden Fragen melden'),
        subtitle: Text(
          !helper.active
              ? 'Aus'
              : helper.from > helper.to
              ? 'Auch über Nacht, bis ${helper.to} Uhr am nächsten Morgen'
              : 'Nur in dieser Zeit',
        ),
        value: helper.active,
        onChanged: (active) => _set(helper.copyWith(active: active)),
      ),
      if (helper.active)
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: Picker(
                key: const Key('ask-from'),
                label: 'Von',
                values: [for (var hour = 0; hour < 24; hour++) hour],
                value: helper.from,
                show: (hour) => '$hour Uhr',
                onChanged: (hour) => _set(helper.copyWith(from: hour)),
              ),
            ),
            Expanded(
              child: Picker(
                key: const Key('ask-to'),
                label: 'Bis',
                values: [for (var hour = 1; hour <= 24; hour++) hour],
                value: helper.to,
                show: (hour) => '$hour Uhr',
                onChanged: (hour) => _set(helper.copyWith(to: hour)),
              ),
            ),
          ],
        ),
      const SizedBox(height: 12),
      if (_editing)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const Key('ask-helper-done'),
            onPressed: () => setState(() => _editing = false),
            child: const Text('Fertig'),
          ),
        ),
    ],
  ];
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
      final found = _store.archive(words: _words);
      return PageList(
        children: [
          TextField(
            key: const Key('ask-search'),
            onChanged: (words) => setState(() => _words = words.trim()),
            decoration: const InputDecoration(
              labelText: 'Hat das schon jemand gefragt?',
              helperText: 'Sucht nur auf diesem Gerät',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 16),
          for (final entry in found)
            _Solved(
              store: _store,
              entry: entry,
              onOpen: () => _open(context, _store, entry),
            ),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: EmptyHint(
                icon: Icons.lightbulb_outline,
                text: _words.isEmpty
                    ? 'Hier sammeln sich beantwortete Fragen'
                    : 'Dazu gibt es noch nichts',
              ),
            ),
          if (_store.hasOlder)
            Align(
              child: TextButton(
                key: const Key('ask-older'),
                onPressed: _store.isLoading ? null : _store.loadOlder,
                child: Text(
                  _store.isLoading ? 'Älteres lädt' : 'Älteres laden',
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Solved extends StatelessWidget {
  const _Solved({
    required this.store,
    required this.entry,
    required this.onOpen,
  });

  final AskStore store;
  final Entry<Question> entry;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final helped = store.helped(entry);
    final solution = entry.value.solution.isNotEmpty
        ? entry.value.solution
        : helped?.value.text;
    return Panel(
      key: Key('solved-${entry.id}'),
      onTap: onOpen,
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
          if (solution != null) ...[
            const SizedBox(height: 6),
            EmojiText(
              solution,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          const SizedBox(height: 6),
          Facts([
            entry.value.topic.label,
            showAgo(entry.since),
            if (helped != null) 'Antwort von ${shortName(helped.sender)}',
            if (solution == null) showAnswers(store.proposals(entry)),
            if (!entry.value.solved) 'ohne Abschluss',
          ]),
        ],
      ),
    );
  }
}

/// Was Mitglieder der Aufsicht gemeldet haben.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.store});

  final AskStore store;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> with WidgetsBindingObserver {
  AskStore get store => widget.store;

  /// Je Kreis, wer dazugehört, sobald es feststeht.
  final _members = <String, Set<String>>{};
  final _watching = <String, StreamSubscription<List<PluginMember>>>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_read);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _see();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_read);
    if (store.viewing == AskStore.viewingReports) store.viewing = null;
    for (final subscription in _watching.values) {
      subscription.cancel();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _see();
    } else if (store.viewing == AskStore.viewingReports) {
      store.viewing = null;
    }
  }

  void _see() {
    store.viewing = AskStore.viewingReports;
    _read();
  }

  void _read() {
    for (final report in store.reports) {
      final id = report.board.id;
      _watching[id] ??= store.host.members(id).listen((all) {
        setState(
          () => _members[id] = {
            for (final member in all)
              if (!member.invited) member.user.id,
          },
        );
      }, onError: (Object _) {});
    }
    if (store.viewing == AskStore.viewingReports) store.markReportsRead();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gemeldet')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final reports = store.reports;
        return PageList(
          children: [
            for (final report in reports) _panel(context, report),
            if (reports.isEmpty)
              const EmptyHint(
                icon: Icons.flag_outlined,
                text: 'Nichts gemeldet',
              ),
          ],
        );
      },
    ),
  );

  Widget _panel(BuildContext context, Report report) {
    final skin = context.skin;
    final card = report.card;
    final text = card == null
        ? ''
        : [
            card.data.text('title', Question.maxTitle),
            card.data.text('text', 500),
          ].where((t) => t.isNotEmpty).join('\n');
    return Panel(
      key: Key('report-${report.signal.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            card == null
                ? 'Der Eintrag ist hier nicht mehr zu sehen'
                : '${shortName(card.sender)} schrieb: „$text“',
            style: TextStyle(color: skin.text, height: 1.4),
          ),
          const SizedBox(height: 10),
          Text(
            'Grund, laut ${report.signal.from}: „${report.reason}“',
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
          Facts([
            report.board.name,
            showAgo(report.signal.at),
            // Wer meldet, kann inzwischen gegangen sein. Die Meldung bleibt.
            if (_members[report.board.id]?.contains(report.signal.from) ==
                false)
              'von jemandem, der nicht im Kreis ist',
          ]),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (card != null)
                OutlinedButton(
                  key: Key('report-remove-${report.signal.id}'),
                  onPressed: () => _remove(context, report, card),
                  child: const Text('Eintrag entfernen'),
                ),
              TextButton(
                key: Key('report-done-${report.signal.id}'),
                onPressed: () =>
                    attempt(context, () => store.finishReport(report)),
                child: const Text('Erledigt'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _remove(
    BuildContext context,
    Report report,
    PluginCard card,
  ) async {
    final sure = await confirm(
      context,
      title: 'Eintrag entfernen?',
      text: 'Er verschwindet für alle. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () async {
      await store.removeCard(card);
      await store.finishReport(report);
    });
  }
}
