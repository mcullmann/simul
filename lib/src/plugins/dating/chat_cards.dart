import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'danger.dart';
import 'look.dart';
import 'model.dart';
import 'person_view.dart';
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
              if (dating.personIn(chat) case final person?)
                for (final c in person.fit.common) c.mine.name,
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
        final mode = dating.modeOf(chat);
        final person = dating.personIn(chat);
        final danger = dangerIn(chat.lastText);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (person != null && mode != null)
              _PersonLine(dating: dating, person: person, mode: mode),
            if (mode != null) _NextDate(dating: dating, chat: chat),
            if (dating.isUninvited(chat))
              const Padding(
                key: Key('dating-uninvited'),
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Notice(
                  strong: true,
                  icon: Icons.gpp_maybe_outlined,
                  text:
                      'Bei dieser Person hast du kein Interesse gezeigt. Sie '
                      'schreibt dir trotzdem. Lehne ab, wenn du sie nicht '
                      'kennst.',
                ),
              ),
            if (danger != null)
              Padding(
                key: const Key('dating-scam'),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Notice(
                  strong: true,
                  icon: Icons.gpp_maybe_outlined,
                  text: danger.advice,
                  actions: [
                    if (person != null)
                      ReportButton(dating: dating, person: person),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: RiskNotice(
                  chat: chat,
                  only: const {Risk.code, Risk.remote, Risk.papers, Risk.link},
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Mit wem man schreibt. Antippen öffnet das Profil.
class _PersonLine extends StatelessWidget {
  const _PersonLine({
    required this.dating,
    required this.person,
    required this.mode,
  });

  final DatingController dating;
  final Person person;
  final Mode mode;

  @override
  Widget build(BuildContext context) {
    final p = person.profile;
    return InkWell(
      key: const Key('dating-chat-person'),
      onTap: () => openPage<void>(
        context,
        mode,
        PersonPage(dating: dating, person: person),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                ['${p.name}, ${p.age}', ...p.intents.take(2)].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.chevron_right, color: context.skin.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Die nächste Verabredung, solange sie nicht vorbei ist.
class _NextDate extends StatelessWidget {
  const _NextDate({required this.dating, required this.chat});

  final DatingController dating;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) => ChatCards(
    host: dating.host,
    chatId: chat.id,
    builder: (context, cards) {
      final since = dating.now.subtract(const Duration(hours: 2));
      final next = [
        for (final card in cards)
          if (card.kind == 'date' && planOf(card, cards) == Plan.agreed)
            if (_dateOf(card) case final at? when at.isAfter(since)) (at, card),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      if (next.isEmpty) return const SizedBox.shrink();
      final (at, card) = next.first;
      return Padding(
        key: const Key('dating-next-date'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(
          children: [
            Icon(
              Icons.event_available_outlined,
              size: 20,
              color: context.skin.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: EmojiText(
                [
                  showWhen(at, dating.now),
                  _text(card.data['what'], 60),
                  _text(card.data['place'], 100),
                ].where((t) => t.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Was aus einem Vorschlag geworden ist.
enum Plan { open, agreed, off }

/// Zusagen kann nur die eingeladene Person, absagen können beide.
Plan planOf(PluginCard date, List<PluginCard> cards) {
  var plan = Plan.open;
  for (final c in cards) {
    if (c.kind != 'reply' || c.data['to'] != date.id) continue;
    if (c.data['yes'] != true) return Plan.off;
    if (c.isOwn != date.isOwn) plan = Plan.agreed;
  }
  return plan;
}

DateTime? _dateOf(PluginCard card) => switch (card.data['at']) {
  final int ms when ms > 0 && ms < 1 << 52 =>
    DateTime.fromMillisecondsSinceEpoch(ms),
  _ => null,
};

/// Die Darstellung der eigenen Karten im Gespräch.
Widget? buildDatingCard(PluginHost host, PluginCard card) {
  if (card.data['v'] != 1) return null;
  final dating = DatingController.of(host);
  return switch (card.kind) {
    'match' => _MatchCard(dating: dating, card: card),
    'ask' => ChatCards(
      host: host,
      chatId: card.roomId,
      builder: (context, cards) =>
          _AskCard(host: host, card: card, cards: cards),
    ),
    'date' => ChatCards(
      host: host,
      chatId: card.roomId,
      builder: (context, cards) =>
          _DateCard(dating: dating, card: card, cards: cards),
    ),
    'photos' => _PhotosCard(host: host, card: card),
    // Steht in der Karte, auf die es sich bezieht.
    'answer' || 'reply' => const SizedBox.shrink(),
    _ => null,
  };
}

String _text(Object? value, [int length = 300]) => cleanText(value, length);

/// Eine Karte mit einem einzigen Inhalt.
Widget _frame({
  required IconData icon,
  required String title,
  required Widget child,
}) => ChatPanel(icon: icon, title: title, children: [child]);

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
    String said(String key) => switch (card.data[key]) {
      final Map<dynamic, dynamic> part => _text(part['text'], maxLikeText),
      _ => '',
    };
    final mode = Mode.parse(card.data['mode']);
    final lines = [
      // Den eigenen Gruß kennt dieses Gerät selbst. Was die Karte behauptet,
      // könnte jemand geändert haben.
      card.isOwn
          ? ('Ihr Gruß', said('first'))
          : (
              'Dein Gruß',
              mode == null
                  ? ''
                  : widget.dating.greetingTo(card.sender.id, mode),
            ),
      (starter, said('second')),
    ].where((line) => line.$2.isNotEmpty);
    return _frame(
      icon: Icons.favorite_outline,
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
  Widget build(BuildContext context) => _frame(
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
    return _frame(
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

/// Verabredung mit Bild, ohne Ort.
const _call = 'Videogespräch';

class _DateSheet extends StatefulWidget {
  const _DateSheet({required this.now, required this.ideas});

  final DateTime now;

  /// Was beide gern tun.
  final List<String> ideas;

  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  late DateTime _day = addDays(dayOf(widget.now), 1);
  int _minutes = 18 * 60;
  late String _what = {...widget.ideas.take(3), 'Kaffee trinken'}.first;
  final _place = TextEditingController();
  bool _missing = false;

  bool get _isCall => _what == _call;
  DateTime get _at => timeOn(_day, _minutes);

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _send() {
    final place = _isCall ? '' : _place.text.trim();
    if (place.isEmpty && !_isCall) {
      setState(() => _missing = true);
      return;
    }
    Navigator.of(context).pop(
      CardDraft(
        kind: 'date',
        data: {
          'v': 1,
          'at': _at.millisecondsSinceEpoch,
          'what': _what,
          if (place.isNotEmpty) 'place': place,
        },
        text: [
          'Vorschlag für ein Treffen: $_what',
          dateLabel(_at),
          if (place.isNotEmpty) place,
        ].join(', '),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontWeight: FontWeight.w600);
    final past = _at.isBefore(widget.now);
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
            _call,
          })
            Pick(
              label: what,
              selected: _what == what,
              onTap: () => setState(() => _what = what),
            ),
        ]),
        const SizedBox(height: 16),
        DayTimeField(
          keyName: 'dating-date',
          day: _day,
          minutes: _minutes,
          now: widget.now,
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        if (past)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Dieser Zeitpunkt ist schon vorbei.',
              style: TextStyle(color: context.skin.danger),
            ),
          ),
        const SizedBox(height: 16),
        if (_isCall)
          Text(
            'Ein kurzes Gespräch mit Bild vor dem ersten Treffen zeigt, ob ihr '
            'euch versteht und ob jemand ist, wer er sagt.',
            style: TextStyle(color: context.skin.textMuted),
          )
        else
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
            onPressed: past ? null : _send,
            child: const Text('Vorschlagen'),
          ),
        ),
      ],
    );
  }
}

class _DateCard extends StatelessWidget {
  const _DateCard({
    required this.dating,
    required this.card,
    required this.cards,
  });

  final DatingController dating;
  final PluginCard card;
  final List<PluginCard> cards;

  Future<void> _reply(BuildContext context, bool yes, String text) => attempt(
    context,
    () => dating.host.post(
      card.roomId,
      CardDraft(
        kind: 'reply',
        data: {'v': 1, 'to': card.id, 'yes': yes},
        text: text,
      ),
    ),
  );

  Future<void> _tellSomeone(BuildContext context, String summary) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final chat = dating.chats.where((c) => c.id == card.roomId).firstOrNull;
    final person = chat == null ? null : dating.personIn(chat);
    final who = person == null
        ? 'jemandem, den ich online kennengelernt habe'
        : '${person.profile.name} (Matrix: ${person.id}), online kennengelernt';
    await Clipboard.setData(
      ClipboardData(
        text:
            'Ich treffe mich mit $who. $summary. Ich melde mich danach bei '
            'dir. Falls nicht, ruf mich bitte an.',
      ),
    );
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Text kopiert. Schick ihn jemandem, dem du vertraust.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final at = _dateOf(card);
    final plan = planOf(card, cards);
    final over = at != null && at.isBefore(dating.now);
    final what = _text(card.data['what'], 60);
    final place = _text(card.data['place'], 100);
    return _frame(
      icon: Icons.event_outlined,
      title: switch (plan) {
        Plan.open => 'Vorschlag für ein Treffen',
        Plan.agreed => 'Ihr seid verabredet',
        Plan.off => 'Findet nicht statt',
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText(
            what,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          if (at != null) Text(dateLabel(at)),
          if (place.isNotEmpty)
            EmojiText(place, style: TextStyle(color: skin.textMuted)),
          if (over && plan == Plan.open)
            Text('Vorbei', style: TextStyle(color: skin.textMuted))
          else if (plan == Plan.open)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                children: card.isOwn
                    ? [
                        TextButton(
                          key: const Key('dating-date-withdraw'),
                          onPressed: () => _reply(
                            context,
                            false,
                            'Ich ziehe den Vorschlag zurück.',
                          ),
                          child: const Text('Zurückziehen'),
                        ),
                      ]
                    : [
                        FilledButton(
                          key: const Key('dating-date-yes'),
                          onPressed: () =>
                              _reply(context, true, 'Passt, bis dann!'),
                          child: const Text('Passt'),
                        ),
                        TextButton(
                          key: const Key('dating-date-no'),
                          onPressed: () => _reply(
                            context,
                            false,
                            'Da kann ich leider nicht.',
                          ),
                          child: const Text('Geht nicht'),
                        ),
                      ],
              ),
            ),
          if (plan == Plan.agreed && !over) ...[
            const SizedBox(height: 10),
            if (what == _call)
              Text(
                'Ruf zur vereinbarten Zeit hier im Gespräch an.',
                style: TextStyle(color: skin.textMuted),
              )
            else ...[
              Text(
                'Trefft euch dort, wo andere Menschen sind, und komm mit '
                'eigenem Rückweg.',
                style: TextStyle(color: skin.textMuted),
              ),
              TextButton.icon(
                key: const Key('dating-trust'),
                onPressed: () => _tellSomeone(
                  context,
                  [what, if (at != null) dateLabel(at), place].join(', '),
                ),
                icon: const Icon(Icons.shield_outlined, size: 18),
                label: const Text('Vertrauensperson Bescheid geben'),
              ),
            ],
            TextButton(
              key: const Key('dating-date-cancel'),
              onPressed: () =>
                  _reply(context, false, 'Ich muss leider absagen.'),
              child: const Text('Absagen'),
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
