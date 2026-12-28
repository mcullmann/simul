import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'pages.dart';
import 'parts.dart';
import 'profile.dart';
import 'session.dart';
import 'store.dart';
import 'tasks.dart';
import 'words.dart';

/// Was die Karten des Tandems im Gespräch zeigen.
Widget? tandemCard(BuildContext context, PluginHost host, PluginCard card) {
  final skin = context.skin;
  final data = card.data;
  switch (card.kind) {
    case helloKind:
      List<String> known(String key) => [
        for (final code in data.texts(key, max: 5))
          if (languages.containsKey(code)) code,
      ];
      final (learns, teaches) = (known('learns'), known('teaches'));
      final (who, own) = (shortName(card.sender), card.isOwn);
      final text = data.text('text', 1000);
      return ChatPanel(
        icon: Icons.translate,
        title: 'Zusammen üben',
        children: [
          if (learns.isNotEmpty)
            Text(
              '${own ? 'Du lernst' : '$who lernt'} ${Profile.names(learns)}',
            ),
          if (teaches.isNotEmpty)
            Text(
              '${own ? 'Du hilfst' : '$who hilft'} bei '
              '${Profile.names(teaches)}',
            ),
          if (text.isNotEmpty) Spoken(text),
        ],
      );
    case Session.kind:
      final session = Session.of(card);
      if (session == null) return null;
      return ChatPanel(
        icon: Icons.timer_outlined,
        title: 'Übungszeit',
        children: [
          Text(
            '${session.minutes} Min. ${languages[session.first]}, danach '
            '${session.minutes} Min. ${languages[session.second]}',
          ),
          Text(
            '${showTime(session.start)} bis ${showTime(session.end)} Uhr',
            style: TextStyle(color: skin.textMuted),
          ),
        ],
      );
    case Session.stopKind:
      return const ChatPanel(
        icon: Icons.timer_off_outlined,
        title: 'Übungszeit beendet',
      );
    case fixKind:
      final (before, after, note) = (
        data.text('before', Word.maxFix),
        data.text('after', Word.maxFix),
        data.text('note', Word.maxExample),
      );
      if (after.isEmpty) return null;
      final store = TandemStore.of(host);
      return ListenableBuilder(
        listenable: store,
        builder: (context, _) => ChatPanel(
          icon: Icons.spellcheck,
          title: 'Besser so',
          children: [
            FixedText(before, after),
            if (note.isNotEmpty)
              Spoken(note, style: TextStyle(color: skin.textMuted)),
            // Das Eigene muss niemand lernen.
            if (!card.isOwn && before.isNotEmpty)
              _Keep(
                key: Key('learn-${card.id}'),
                kept: store.knowsFix(after),
                onKeep: () => store.learnFix(before, after, note),
              ),
          ],
        ),
      );
    case wordKind:
      final (word, meaning, example) = (
        data.text('word', Word.maxWord),
        data.text('meaning', Word.maxMeaning),
        data.text('example', Word.maxExample),
      );
      if (word.isEmpty || meaning.isEmpty) return null;
      final named = data.text('lang', 8);
      final lang = languages.containsKey(named) ? named : '';
      final store = TandemStore.of(host);
      return ListenableBuilder(
        listenable: store,
        builder: (context, _) => ChatPanel(
          icon: Icons.style_outlined,
          // Fremder Text wird nie zur Überschrift.
          title: lang.isEmpty ? 'Wort' : 'Wort auf ${languages[lang]}',
          children: [
            Spoken(
              word,
              style: TextStyle(
                color: skin.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            Spoken(meaning),
            if (example.isNotEmpty)
              Spoken(example, style: TextStyle(color: skin.textMuted)),
            _Keep(
              key: Key('learn-${card.id}'),
              kept: store.knows(word, meaning, lang: lang),
              onKeep: () =>
                  store.learn(word, meaning, lang: lang, example: example),
            ),
          ],
        ),
      );
    case starterKind:
      final task = taskOf(data.text('task', 40));
      final lines =
          task?.inLanguages(data.texts('languages', max: 2, length: 8)) ??
          // Von älteren Fassungen.
          data.texts('lines', max: 2, length: 300);
      if (lines.isEmpty) return null;
      return ChatPanel(
        icon: Icons.forum_outlined,
        title: 'Gesprächseinstieg',
        children: [
          for (final (i, line) in lines.indexed)
            Spoken(
              line,
              style: TextStyle(
                color: i == 0 ? skin.text : skin.textMuted,
                fontSize: i == 0 ? 16 : null,
                height: 1.4,
              ),
            ),
        ],
      );
    default:
      return null;
  }
}

/// „Merken“, danach „Gemerkt“.
class _Keep extends StatelessWidget {
  const _Keep({super.key, required this.kept, required this.onKeep});

  final bool kept;
  final Future<void> Function() onKeep;

  @override
  Widget build(BuildContext context) => kept
      ? Text('Gemerkt', style: TextStyle(color: context.skin.textMuted))
      : TextButton(
          onPressed: () => attempt(context, onKeep),
          child: const Text('Merken'),
        );
}

Future<void> _fix(
  BuildContext context,
  TandemStore store,
  PluginChat chat,
  String before,
) async {
  final made = await askFix(context, before: before);
  if (made == null || !context.mounted) return;
  await attempt(
    context,
    () => store.correct(
      chat.id,
      before: made.before,
      after: made.after,
      note: made.note,
    ),
  );
}

PluginChatAction fixAction(PluginHost host, PluginChat chat) {
  final store = TandemStore.of(host);
  return PluginChatAction(
    id: 'fix',
    label: 'Verbessern',
    icon: Icons.spellcheck,
    run: (context) async {
      final said = await store.lastSaid(chat);
      if (context.mounted) await _fix(context, store, chat, said);
    },
  );
}

PluginChatAction sessionAction(PluginHost host, PluginChat chat) {
  final store = TandemStore.of(host);
  return PluginChatAction(
    id: 'session',
    label: 'Übungszeit',
    icon: Icons.timer_outlined,
    run: (context) async {
      final pair = await store.pairIn(chat);
      if (!context.mounted) return;
      final made = await showDialog<(String, String, int)>(
        context: context,
        builder: (_) => _SessionDialog(pair: pair),
      );
      if (made == null || !context.mounted) return;
      await attempt(
        context,
        () => store.startSession(
          chat.id,
          first: made.$1,
          second: made.$2,
          minutes: made.$3,
        ),
      );
    },
  );
}

/// Was seltener gebraucht wird, steht hinter einem Knopf.
PluginChatAction moreAction(PluginHost host, PluginChat chat) {
  final store = TandemStore.of(host);
  return PluginChatAction(
    id: 'more',
    label: 'Mehr',
    icon: Icons.more_horiz,
    run: (context) async {
      final pair = await store.pairIn(chat);
      if (!context.mounted) return;
      final codes = [?pair?.$1, ?pair?.$2];
      final chosen = await openSheet<Object>(
        context,
        _MoreSheet(tasks: store.tasksIn(pair), codes: codes),
      );
      if (chosen == null || !context.mounted) return;
      if (chosen is Task) {
        await attempt(context, () => store.sendTask(chat.id, chosen, codes));
        return;
      }
      final word = await askWord(
        context,
        offered: {...codes, ...store.offered},
        // Man schickt eher ein Wort der Sprache, die man beibringt.
        lang: pair?.$2 ?? '',
        action: 'Senden',
      );
      if (word == null || !context.mounted) return;
      await attempt(context, () => store.shareWord(chat.id, word));
    },
  );
}

class _MoreSheet extends StatelessWidget {
  const _MoreSheet({required this.tasks, required this.codes});

  final List<Task> tasks;
  final List<String> codes;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      ListTile(
        key: const Key('more-word'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.style_outlined),
        title: const Text('Wort schicken'),
        onTap: () => Navigator.pop(context, 'word'),
      ),
      const Heading(
        'Worüber reden?',
        hint: 'Tippen schickt die Aufgabe ins Gespräch.',
      ),
      for (final task in tasks)
        ListTile(
          key: Key('task-${task.id}'),
          contentPadding: EdgeInsets.zero,
          title: Spoken(task.inLanguages(codes).first),
          subtitle: Text('${task.goal.label}, ab ${task.from.label}'),
          onTap: () => Navigator.pop(context, task),
        ),
    ],
  );
}

/// Einträge im Menü einer Nachricht.
List<PluginChatAction> tandemMessageActions(
  PluginHost host,
  PluginChat chat,
  PluginMessage message,
) {
  final store = TandemStore.of(host);
  return [
    if (!message.isOwn)
      PluginChatAction(
        id: 'fix',
        label: 'Verbessern',
        icon: Icons.spellcheck,
        run: (context) => _fix(context, store, chat, message.text),
      ),
    PluginChatAction(
      id: 'keep',
      label: 'Wort merken',
      icon: Icons.style_outlined,
      run: (context) async {
        final word = await askWord(
          context,
          offered: store.offered,
          lang: store.profile?.learns.keys.firstOrNull ?? '',
          from: message.text,
        );
        if (word == null || !context.mounted) return;
        await attempt(
          context,
          () => store.learn(
            word.word,
            word.meaning,
            lang: word.lang,
            example: word.example,
          ),
          done: 'Gemerkt',
        );
      },
    ),
  ];
}

class _SessionDialog extends StatefulWidget {
  const _SessionDialog({required this.pair});

  final (String, String)? pair;

  @override
  State<_SessionDialog> createState() => _SessionDialogState();
}

class _SessionDialogState extends State<_SessionDialog> {
  late String _first = widget.pair?.$1 ?? 'en';
  late String _second = widget.pair?.$2 ?? 'de';
  int _minutes = 15;

  Widget _pick(String label, String value, ValueChanged<String> onChanged) =>
      Row(
        children: [
          Expanded(child: Text(label)),
          Expanded(
            flex: 2,
            child: DropdownButton<String>(
              key: Key('session-$label'),
              isExpanded: true,
              value: value,
              underline: const SizedBox.shrink(),
              items: [
                for (final MapEntry(key: code, value: name)
                    in languages.entries)
                  DropdownMenuItem(
                    value: code,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (code) => setState(() => onChanged(code!)),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Übungszeit'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Die Zeit wird gerecht geteilt. Oben im Gespräch seht ihr beide, '
              'welche Sprache dran ist. Sie beginnt sofort.',
              style: TextStyle(color: context.skin.textMuted),
            ),
            const SizedBox(height: 8),
            _pick('Zuerst', _first, (code) => _first = code),
            _pick('Danach', _second, (code) => _second = code),
            const SizedBox(height: 8),
            Choices(
              values: const [5, 10, 15, 20, 30],
              selected: (minutes) => minutes == _minutes,
              label: (minutes) => '$minutes Min.',
              onTap: (minutes) => setState(() => _minutes = minutes),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('session-start'),
        onPressed: _first == _second
            ? null
            : () => Navigator.pop(context, (_first, _second, _minutes)),
        child: const Text('Beginnen'),
      ),
    ],
  );
}

/// Zeigt während einer Übungszeit, welche Sprache dran ist.
class SessionHeader extends StatefulWidget {
  const SessionHeader({super.key, required this.host, required this.chat});

  final PluginHost host;
  final PluginChat chat;

  @override
  State<SessionHeader> createState() => _SessionHeaderState();
}

class _SessionHeaderState extends State<SessionHeader> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  late final _store = TandemStore.of(widget.host);

  void _run(bool runs) {
    if (!runs) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) => ChatCards(
      host: widget.host,
      chatId: widget.chat.id,
      builder: (context, cards) {
        // Noch nichts geladen heißt nicht, dass nichts läuft.
        if (cards.isEmpty) return const SizedBox.shrink();
        final session = Session.latest(cards);
        _store.follow(widget.chat.id, session);
        final part = session?.at(_store.now);
        _run(part != null);
        if (session == null) return const SizedBox.shrink();
        return part == null
            ? _ended(context, session)
            : _running(context, session, part);
      },
    ),
  );

  Widget _bar(BuildContext context, List<Widget> children) {
    final skin = context.skin;
    return Container(
      color: Color.alphaBlend(skin.accent.withValues(alpha: .12), skin.surface),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _running(
    BuildContext context,
    Session session,
    (String, Duration) part,
  ) {
    final (code, left) = part;
    final skin = context.skin;
    return _bar(context, [
      Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 12,
              children: [
                Text(
                  'Jetzt ${languages[code]}',
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'noch ${left.inMinutes}:'
                  '${'${left.inSeconds % 60}'.padLeft(2, '0')}',
                  style: TextStyle(color: skin.textMuted),
                ),
              ],
            ),
          ),
          if (session.key.isNotEmpty)
            TextButton(
              key: const Key('session-stop'),
              onPressed: () => attempt(
                context,
                () => _store.stopSession(widget.chat.id, session),
              ),
              child: const Text('Beenden'),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: LinearProgressIndicator(
          value: 1 - left.inSeconds / (session.minutes * 60),
        ),
      ),
    ]);
  }

  /// Kurz nach dem Üben lässt sich festhalten, wie es war.
  Widget _ended(BuildContext context, Session session) {
    final spent = session.spent;
    if (spent.values.every((minutes) => minutes == 0) ||
        _store.now.difference(session.end) > const Duration(hours: 3) ||
        !_store.loaded ||
        _store.remembers(session) ||
        _store.isSkipped(session)) {
      return const SizedBox.shrink();
    }
    return _bar(context, [
      Row(
        children: [
          Expanded(
            child: Text(
              'Geübt: ${showSpent(spent)}',
              style: TextStyle(color: context.skin.text),
            ),
          ),
          TextButton(
            key: const Key('session-note'),
            onPressed: () async {
              final note = await askText(
                context,
                title: 'Notiz',
                action: 'Speichern',
                label: 'Was willst du behalten?',
                note: 'Steht nur auf diesem Gerät, unter „Profil“.',
                maxLength: 1000,
                lines: 6,
                required: false,
              );
              if (note == null || !context.mounted) return;
              await attempt(
                context,
                () => _store.remember(session, note.trim()),
              );
            },
            child: const Text('Notiz'),
          ),
          IconButton(
            tooltip: 'Schließen',
            onPressed: () => _store.skip(session),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    ]);
  }
}
