import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'matching.dart';
import 'profile_editor.dart' show Pick;

/// Knöpfe über dem Eingabefeld.
List<PluginChatAction> datingChatActions(PluginHost host, PluginChat chat) {
  if (chat.isRequest) return const [];
  final dating = DatingController.of(host);
  final mode = dating.modeOf(chat) ?? Mode.friends;
  return [
    PluginChatAction(
      id: 'ask',
      label: 'Frage für beide',
      icon: Icons.quiz_outlined,
      run: (context) async {
        final question = await openSheet<String>(
          context,
          mode,
          _AskSheet(mode: mode),
        );
        if (question == null || !context.mounted) return;
        await attempt(
          context,
          () => host.post(
            chat.id,
            CardDraft(
              kind: 'ask',
              data: {'v': 1, 'question': question},
              text: 'Frage für beide: $question',
            ),
          ),
        );
      },
    ),
    PluginChatAction(
      id: 'date',
      label: 'Treffen vorschlagen',
      icon: Icons.event_outlined,
      run: (context) async {
        final draft = await openSheet<CardDraft>(
          context,
          mode,
          _DateSheet(
            now: dating.now,
            ideas: [
              if (dating.profileIn(chat) case (_, final profile))
                for (final c in commonInterests(dating.profile(mode), profile))
                  c.mine.name,
            ],
          ),
        );
        if (draft == null || !context.mounted) return;
        await attempt(context, () => host.post(chat.id, draft));
      },
    ),
    if (dating.modeOf(chat) != null &&
        dating.photos(mode).isNotEmpty &&
        dating.profile(mode).effectiveRule.name != 'open' &&
        !dating.photosShared(chat.id))
      PluginChatAction(
        id: 'photos',
        label: 'Bilder freigeben',
        icon: Icons.visibility_outlined,
        run: (context) => attempt(context, () => dating.sharePhotos(chat.id)),
      ),
    PluginChatAction(
      id: 'end',
      label: 'Freundlich beenden',
      icon: Icons.waving_hand_outlined,
      run: (context) async {
        final goodbye = await openSheet<String>(
          context,
          mode,
          const _GoodbyeSheet(),
        );
        if (goodbye == null || !context.mounted) return;
        await attempt(context, () => dating.endChat(chat, goodbye));
      },
    ),
  ];
}

/// Wer es ist, und eine Warnung, wenn es nach Betrug aussieht.
class DatingChatHeader extends StatelessWidget {
  const DatingChatHeader({super.key, required this.host, required this.chat});

  final PluginHost host;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) {
    final dating = DatingController.of(host);
    return ListenableBuilder(
      listenable: dating,
      builder: (context, _) {
        final skin = context.skin;
        final mode = dating.modeOf(chat);
        final found = dating.profileIn(chat);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (found case (_, final profile) when mode != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      mode.icon,
                      size: 20,
                      color: mode.accent(
                        dark: Theme.of(context).brightness == Brightness.dark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: EmojiText(
                        [
                          '${profile.name}, ${profile.age}',
                          ...profile.intents.take(2),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            if (looksLikeScam(chat.lastText))
              Container(
                key: const Key('dating-scam'),
                width: double.infinity,
                color: skin.danger.withValues(alpha: 0.14),
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.gpp_maybe_outlined, color: skin.danger),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Vorsicht bei Geld, Gutscheinen, Geldanlagen und dem '
                        'Wechsel zu anderen Messengern. So beginnen die '
                        'meisten Betrugsversuche. Schick nichts, bevor ihr '
                        'euch getroffen habt.',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Die Darstellung der eigenen Karten im Gespräch.
Widget? buildDatingCard(PluginHost host, PluginCard card) {
  if (card.data['v'] != 1) return null;
  final dating = DatingController.of(host);
  return switch (card.kind) {
    'match' => _MatchCard(dating: dating, card: card),
    'ask' => _InChat(
      dating: dating,
      card: card,
      build: (context, cards) => _AskCard(host: host, card: card, cards: cards),
    ),
    'date' => _InChat(
      dating: dating,
      card: card,
      build: (context, cards) =>
          _DateCard(host: host, card: card, cards: cards),
    ),
    'photos' => _PhotosCard(host: host, card: card),
    // Steht in der Karte, auf die es sich bezieht.
    'answer' || 'reply' => const SizedBox.shrink(),
    _ => null,
  };
}

String _text(Object? value, [int length = 300]) => value is String
    ? String.fromCharCodes(value.trim().runes.take(length))
    : '';

/// Gibt einer Karte die übrigen Karten des Gesprächs dazu.
class _InChat extends StatefulWidget {
  const _InChat({
    required this.dating,
    required this.card,
    required this.build,
  });

  final DatingController dating;
  final PluginCard card;
  final Widget Function(BuildContext context, List<PluginCard> cards) build;

  @override
  State<_InChat> createState() => _InChatState();
}

class _InChatState extends State<_InChat> {
  late final _cards = widget.dating.host.cards(widget.card.roomId);

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _cards,
    builder: (context, snapshot) =>
        widget.build(context, snapshot.data ?? const []),
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.divider),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: skin.text),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: skin.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: skin.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _MatchCard extends StatefulWidget {
  const _MatchCard({required this.dating, required this.card});

  final DatingController dating;
  final PluginCard card;

  @override
  State<_MatchCard> createState() => _MatchCardState();
}

class _MatchCardState extends State<_MatchCard> {
  @override
  void initState() {
    super.initState();
    final card = widget.card;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.dating.learnMode(card.roomId, card.data['mode']),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    // Wer das Gespräch begonnen hat, hat als Zweiter geantwortet.
    final starter = card.isOwn ? 'Du' : card.sender.name;
    final first = card.isOwn ? 'Ihr Gruß' : 'Dein Gruß';
    final lines = [
      for (final (key, who) in [('first', first), ('second', starter)])
        if (card.data[key] case final Map<dynamic, dynamic> part)
          if (_text(part['text'], maxLikeText) case final text
              when text.isNotEmpty)
            (who, text),
    ];
    return _Frame(
      icon: Icons.favorite,
      title: 'Ihr habt euch beide gemeldet',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (who, text) in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(
                    who,
                    style: TextStyle(
                      color: context.skin.textMuted,
                      fontSize: 13,
                    ),
                  ),
                  EmojiText(text),
                ],
              ),
            ),
          if (lines.isEmpty) const Text('Schreib den ersten Satz.'),
          if (card.images.isNotEmpty) _Gallery(widget.dating.host, card.images),
        ],
      ),
    );
  }
}

class _PhotosCard extends StatelessWidget {
  const _PhotosCard({required this.host, required this.card});

  final PluginHost host;
  final PluginCard card;

  @override
  Widget build(BuildContext context) => _Frame(
    icon: Icons.visibility_outlined,
    title: card.isOwn
        ? 'Du hast deine Bilder freigegeben'
        : '${card.sender.name} zeigt dir Bilder',
    child: _Gallery(host, card.images),
  );
}

class _Gallery extends StatelessWidget {
  const _Gallery(this.host, this.images);

  final PluginHost host;
  final List<PluginImage> images;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 180,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final image in images)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(context.skin.controlRadius),
              child: SizedBox(width: 140, child: host.picture(image)),
            ),
          ),
      ],
    ),
  );
}

/// Beide antworten, bevor sie die Antwort des anderen sehen. Verdeckt wird sie
/// nur in der Anzeige; wer sein Simul umbaut, könnte sie vorher lesen.
class _AskCard extends StatefulWidget {
  const _AskCard({required this.host, required this.card, required this.cards});

  final PluginHost host;
  final PluginCard card;
  final List<PluginCard> cards;

  @override
  State<_AskCard> createState() => _AskCardState();
}

class _AskCardState extends State<_AskCard> {
  final _answer = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  String? _of({required bool own}) {
    final given = widget.cards
        .where(
          (c) =>
              c.kind == 'answer' &&
              c.isOwn == own &&
              c.data['to'] == widget.card.id,
        )
        .firstOrNull;
    return given == null ? null : _text(given.data['answer'], 1000);
  }

  Future<void> _send() async {
    final answer = _answer.text.trim();
    if (answer.isEmpty) return;
    setState(() => _busy = true);
    await attempt(
      context,
      () => widget.host.post(
        widget.card.roomId,
        CardDraft(
          kind: 'answer',
          data: {'v': 1, 'to': widget.card.id, 'answer': answer},
          // Der Text verrät die Antwort nicht, auch nicht in Meldungen.
          text: 'Hat eine Frage beantwortet',
        ),
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final mine = _of(own: true);
    final theirs = _of(own: false);
    Widget answer(String who, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(who, style: TextStyle(color: skin.textMuted, fontSize: 13)),
          EmojiText(text),
        ],
      ),
    );
    return _Frame(
      icon: Icons.quiz_outlined,
      title: 'Frage für beide',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText(
            _text(widget.card.data['question']),
            style: const TextStyle(fontSize: 18, height: 1.35),
          ),
          if (mine == null) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('dating-answer'),
              controller: _answer,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'Deine Antwort',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              theirs == null
                  ? 'Aufgedeckt wird, wenn ihr beide geantwortet habt.'
                  : 'Die andere Antwort ist da. Antworte, um sie zu sehen.',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('dating-answer-send'),
              onPressed: _busy ? null : _send,
              child: const Text('Antworten'),
            ),
          ] else ...[
            answer('Du', mine),
            if (theirs != null)
              answer('Gegenüber', theirs)
            else
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Die andere Antwort steht noch aus.',
                  style: TextStyle(color: skin.textMuted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AskSheet extends StatefulWidget {
  const _AskSheet({required this.mode});

  final Mode mode;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _own = TextEditingController();
  late final List<String> _ideas = ([
    ...chatQuestions[widget.mode]!,
  ]..shuffle(Random())).take(4).toList();

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _send(String question) {
    if (question.trim().isNotEmpty) Navigator.of(context).pop(question.trim());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Frage für beide',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Text(
        'Ihr antwortet beide, erst dann seht ihr die Antwort des anderen.',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const SizedBox(height: 10),
      for (final (i, idea) in _ideas.indexed)
        ListTile(
          key: Key('dating-idea-$i'),
          contentPadding: EdgeInsets.zero,
          title: Text(idea),
          trailing: const Icon(Icons.send_outlined, size: 20),
          onTap: () => _send(idea),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _own,
        maxLength: 200,
        onSubmitted: _send,
        decoration: InputDecoration(
          hintText: 'Eigene Frage',
          suffixIcon: IconButton(
            tooltip: 'Senden',
            onPressed: () => _send(_own.text),
            icon: const Icon(Icons.send),
          ),
        ),
      ),
    ],
  );
}

String _two(int n) => n.toString().padLeft(2, '0');

String dateLabel(DateTime at) =>
    '${dayNames[at.weekday - 1]}, ${at.day}.${at.month}., '
    '${_two(at.hour)}:${_two(at.minute)} Uhr';

class _DateSheet extends StatefulWidget {
  const _DateSheet({required this.now, required this.ideas});

  final DateTime now;

  /// Was beide gern tun.
  final List<String> ideas;

  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  int _day = 1;
  int _hour = 18;
  late String _what = {...widget.ideas.take(3), 'Kaffee trinken'}.first;
  final _place = TextEditingController();
  bool _missing = false;

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  DateTime _date(int day, [int hour = 0]) =>
      DateTime(widget.now.year, widget.now.month, widget.now.day + day, hour);

  void _send() {
    final place = _place.text.trim();
    if (place.isEmpty) {
      setState(() => _missing = true);
      return;
    }
    final at = _date(_day, _hour);
    Navigator.of(context).pop(
      CardDraft(
        kind: 'date',
        data: {
          'v': 1,
          'at': at.millisecondsSinceEpoch,
          'what': _what,
          'place': place,
        },
        text: 'Vorschlag für ein Treffen: $_what, ${dateLabel(at)}, $place',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Treffen vorschlagen',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        const Text('Was', style: label),
        const SizedBox(height: 8),
        Tags([
          for (final what in {
            ...widget.ideas.take(3),
            'Kaffee trinken',
            'Spazieren gehen',
            'Essen gehen',
            'Etwas trinken',
          })
            Pick(
              label: what,
              selected: _what == what,
              onTap: () => setState(() => _what = what),
            ),
        ]),
        const SizedBox(height: 16),
        const Text('Wann', style: label),
        const SizedBox(height: 8),
        Tags([
          for (var day = 0; day < 10; day++)
            Pick(
              label: switch (day) {
                0 => 'Heute',
                1 => 'Morgen',
                _ =>
                  '${dayNames[_date(day).weekday - 1]}, '
                      '${_date(day).day}.${_date(day).month}.',
              },
              selected: _day == day,
              onTap: () => setState(() => _day = day),
            ),
        ]),
        const SizedBox(height: 10),
        Tags([
          for (final hour in const [10, 12, 15, 17, 18, 19, 20, 21])
            Pick(
              label: '$hour Uhr',
              selected: _hour == hour,
              onTap: () => setState(() => _hour = hour),
            ),
        ]),
        const SizedBox(height: 16),
        TextField(
          key: const Key('dating-date-place'),
          controller: _place,
          maxLength: 100,
          decoration: InputDecoration(
            labelText: 'Wo',
            hintText: 'Am besten ein belebter, öffentlicher Ort',
            errorText: _missing ? 'Nenne einen Ort' : null,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('dating-date-send'),
            onPressed: _send,
            child: const Text('Vorschlagen'),
          ),
        ),
      ],
    );
  }
}

class _DateCard extends StatelessWidget {
  const _DateCard({
    required this.host,
    required this.card,
    required this.cards,
  });

  final PluginHost host;
  final PluginCard card;
  final List<PluginCard> cards;

  Future<void> _reply(BuildContext context, bool yes) => attempt(
    context,
    () => host.post(
      card.roomId,
      CardDraft(
        kind: 'reply',
        data: {'v': 1, 'to': card.id, 'yes': yes},
        text: yes ? 'Passt, bis dann!' : 'Da kann ich leider nicht.',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final at = switch (card.data['at']) {
      final int ms when ms > 0 && ms < 1 << 52 =>
        DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    };
    // Nur die eingeladene Person kann zusagen.
    final reply = cards
        .where(
          (c) =>
              c.kind == 'reply' &&
              c.isOwn != card.isOwn &&
              c.data['to'] == card.id,
        )
        .lastOrNull;
    final yes = reply?.data['yes'] == true;
    final what = _text(card.data['what'], 60);
    final place = _text(card.data['place'], 100);
    return _Frame(
      icon: Icons.event_outlined,
      title: reply == null
          ? 'Vorschlag für ein Treffen'
          : yes
          ? 'Ihr seid verabredet'
          : 'Dieser Termin passt nicht',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText(
            what,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          if (at != null) Text(dateLabel(at)),
          EmojiText(place, style: TextStyle(color: skin.textMuted)),
          if (reply == null && !card.isOwn) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('dating-date-yes'),
                  onPressed: () => _reply(context, true),
                  child: const Text('Passt'),
                ),
                TextButton(
                  key: const Key('dating-date-no'),
                  onPressed: () => _reply(context, false),
                  child: const Text('Geht nicht'),
                ),
              ],
            ),
          ],
          if (yes) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              key: const Key('dating-trust'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                await Clipboard.setData(
                  ClipboardData(
                    text:
                        'Ich treffe mich am ${at == null ? '' : dateLabel(at)} '
                        'mit jemandem, den ich online kennengelernt habe '
                        '($what, $place). Ich melde mich danach bei dir. '
                        'Falls nicht, ruf mich bitte an.',
                  ),
                );
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Text kopiert. Schick ihn jemandem, dem du vertraust.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: const Text('Vertrauensperson Bescheid geben'),
            ),
          ],
        ],
      ),
    );
  }
}

class _GoodbyeSheet extends StatefulWidget {
  const _GoodbyeSheet();

  @override
  State<_GoodbyeSheet> createState() => _GoodbyeSheetState();
}

class _GoodbyeSheetState extends State<_GoodbyeSheet> {
  final _text = TextEditingController(
    text:
        'Danke für das nette Gespräch. Für mich passt es nicht, ich wünsche '
        'dir alles Gute.',
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Gespräch beenden',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Text(
        'Ein Satz zum Abschied ist netter als Funkstille. Danach verlässt du '
        'das Gespräch.',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const SizedBox(height: 14),
      TextField(
        key: const Key('dating-goodbye'),
        controller: _text,
        minLines: 2,
        maxLines: 5,
        maxLength: 300,
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('dating-goodbye-send'),
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: const Text('Senden und beenden'),
        ),
      ),
    ],
  );
}
