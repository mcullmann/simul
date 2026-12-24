import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'pages.dart';
import 'profile.dart';
import 'session.dart';
import 'store.dart';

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
          if (text.isNotEmpty) EmojiText(text),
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
    case fixKind:
      final (before, after) = (
        data.text('before', 400),
        data.text('after', 400),
      );
      if (after.isEmpty) return null;
      return ChatPanel(
        icon: Icons.spellcheck,
        title: 'Besser so',
        children: [
          Text.rich(
            TextSpan(
              children: [
                for (final (change, word) in diffWords(before, after))
                  TextSpan(
                    text: '$word ',
                    style: switch (change) {
                      Change.same => TextStyle(color: skin.text),
                      Change.gone => TextStyle(
                        color: skin.textMuted,
                        decoration: TextDecoration.lineThrough,
                      ),
                      Change.added => TextStyle(
                        color: skin.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    },
                  ),
              ],
            ),
            style: const TextStyle(fontSize: 16, height: 1.4),
            semanticsLabel: 'Statt: $before. Besser: $after',
          ),
        ],
      );
    case wordKind:
      final (word, meaning) = (
        data.text('word', 120),
        data.text('meaning', 200),
      );
      if (word.isEmpty || meaning.isEmpty) return null;
      final store = TandemStore.of(host);
      return ListenableBuilder(
        listenable: store,
        builder: (context, _) => ChatPanel(
          icon: Icons.style_outlined,
          title: word,
          children: [
            Text(meaning),
            store.knows(word)
                ? Text('Gemerkt', style: TextStyle(color: skin.textMuted))
                : TextButton(
                    key: Key('learn-${card.id}'),
                    onPressed: () =>
                        attempt(context, () => store.learn(word, meaning)),
                    child: const Text('Merken'),
                  ),
          ],
        ),
      );
    case starterKind:
      final lines = data.texts('lines', max: 2, length: 300);
      if (lines.isEmpty) return null;
      return ChatPanel(
        icon: Icons.forum_outlined,
        title: lines.first,
        children: [
          for (final line in lines.skip(1))
            Text(line, style: TextStyle(color: skin.textMuted)),
        ],
      );
    default:
      return null;
  }
}

List<PluginChatAction> tandemActions(PluginHost host, PluginChat chat) {
  final store = TandemStore.of(host);
  return [
    PluginChatAction(
      id: 'session',
      label: 'Übungszeit',
      icon: Icons.timer_outlined,
      run: (context) async {
        final made = await showDialog<(String, String, int)>(
          context: context,
          builder: (_) => _SessionDialog(pair: store.pairWith(chat.peer)),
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
    ),
    PluginChatAction(
      id: 'fix',
      label: 'Verbessern',
      icon: Icons.spellcheck,
      run: (context) async {
        final made = await askFix(context);
        if (made == null || !context.mounted) return;
        await attempt(
          context,
          () => store.correct(chat.id, before: made.$1, after: made.$2),
        );
      },
    ),
    PluginChatAction(
      id: 'word',
      label: 'Wort',
      icon: Icons.style_outlined,
      run: (context) async {
        final made = await askWord(context);
        if (made == null || !context.mounted) return;
        await attempt(
          context,
          () => store.shareWord(chat.id, made.$1, made.$2),
        );
      },
    ),
    PluginChatAction(
      id: 'starter',
      label: 'Gesprächseinstieg',
      icon: Icons.forum_outlined,
      run: (context) => attempt(
        context,
        () => store.suggestStarter(chat.id, store.pairWith(chat.peer)),
      ),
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
          DropdownButton<String>(
            key: Key('session-$label'),
            value: value,
            underline: const SizedBox.shrink(),
            items: [
              for (final MapEntry(key: code, value: name) in languages.entries)
                DropdownMenuItem(value: code, child: Text(name)),
            ],
            onChanged: (code) => setState(() => onChanged(code!)),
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

  @override
  Widget build(BuildContext context) => ChatCards(
    host: widget.host,
    chatId: widget.chat.id,
    builder: (context, cards) {
      final now = DateTime.now();
      final session = cards.reversed.map(Session.of).nonNulls.firstOrNull;
      final part = session?.at(now);
      if (session == null || part == null) {
        _tick?.cancel();
        _tick = null;
        return const SizedBox.shrink();
      }
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      final (code, left) = part;
      final skin = context.skin;
      return Container(
        color: Color.alphaBlend(
          skin.accent.withValues(alpha: .12),
          skin.surface,
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Jetzt ${languages[code]}',
                    style: TextStyle(
                      color: skin.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'noch ${left.inMinutes}:'
                  '${'${left.inSeconds % 60}'.padLeft(2, '0')}',
                  style: TextStyle(color: skin.text),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: 1 - left.inSeconds / (session.minutes * 60),
            ),
          ],
        ),
      );
    },
  );
}
