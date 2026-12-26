import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'calendar.dart';
import 'edit_occasion.dart';
import 'occasion.dart';
import 'store.dart';

class OccasionPage extends StatelessWidget {
  const OccasionPage({
    super.key,
    required this.store,
    required this.words,
    required this.eventKey,
    required this.day,
  });

  final CircleStore store;
  final CalendarWords words;
  final String eventKey;
  final DateTime day;

  Future<void> _off(BuildContext context, Shared<Occasion> item) async {
    final reason = await askText(
      context,
      title: 'Am ${showDay(day)} fällt es aus',
      action: 'Fällt aus',
      label: 'Grund (freiwillig)',
      note: 'Der Tag bleibt durchgestrichen im Kalender. Den Grund lesen alle.',
      maxLength: 100,
      lines: 1,
      required: false,
    );
    if (reason == null || !context.mounted) return;
    await attempt(context, () => store.setOff(item, day, reason.trim()));
  }

  Future<void> _only(BuildContext context, Shared<Occasion> item) async {
    // Der Tag bekommt eine neue Kennung, diese Seite zeigt ihn dann nicht mehr.
    if (await openPage<bool>(
              context,
              EditOccasion(store: store, words: words, item: item, only: day),
            ) ==
            true &&
        context.mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _drop(BuildContext context, Shared<Occasion> item) async {
    final sure = await confirm(
      context,
      title: '${item.value.title} entfernen?',
      text: item.value.repeat == Repeat.none
          ? 'Der Termin verschwindet für alle.'
          : 'Alle Wiederholungen verschwinden für alle.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => store.drop(item)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final item = store.occasion(eventKey);
      if (item == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.event_busy_outlined,
            text: 'Dieser Termin steht nicht mehr im Kalender',
          ),
        );
      }
      final skin = context.skin;
      final occasion = item.value;
      final edits = words.mayEdit(store);
      final repeats = occasion.repeat != Repeat.none;
      final off = occasion.offOn(day);
      return Scaffold(
        appBar: AppBar(
          title: Text(words.types[occasion.type]?.$1 ?? 'Termin'),
          actions: [
            if (edits)
              PopupMenuButton<VoidCallback>(
                key: const Key('event-menu'),
                tooltip: 'Mehr',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('event-edit'),
                    value: () => openPage<bool>(
                      context,
                      EditOccasion(store: store, words: words, item: item),
                    ),
                    child: MenuLine(
                      Icons.edit_outlined,
                      repeats ? 'Alle Tage bearbeiten' : 'Bearbeiten',
                    ),
                  ),
                  if (repeats && off == null && occasion.born == null)
                    PopupMenuItem(
                      key: const Key('event-only'),
                      value: () => _only(context, item),
                      child: const MenuLine(
                        Icons.edit_calendar_outlined,
                        'Nur diesen Tag bearbeiten',
                      ),
                    ),
                  if (off == null)
                    PopupMenuItem(
                      key: const Key('event-off'),
                      value: () => _off(context, item),
                      child: const MenuLine(
                        Icons.event_busy_outlined,
                        'Fällt aus',
                      ),
                    )
                  else
                    PopupMenuItem(
                      key: const Key('event-on'),
                      value: () =>
                          attempt(context, () => store.setOff(item, day, null)),
                      child: const MenuLine(
                        Icons.event_available_outlined,
                        'Findet doch statt',
                      ),
                    ),
                  PopupMenuItem(
                    key: const Key('event-drop'),
                    value: () => _drop(context, item),
                    child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                  ),
                ],
              ),
          ],
        ),
        body: PageList(
          children: [
            SelectableText(
              occasion.titleOn(day),
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            if (off != null)
              Notice(
                icon: Icons.event_busy_outlined,
                strong: true,
                title: 'Fällt aus',
                text: off.isEmpty
                    ? 'An diesem Tag findet es nicht statt.'
                    : off,
              ),
            Panel(
              child: Details([
                ('Tag', showDay(day)),
                ('Zeit', occasion.timeText(day)),
                (
                  'Wiederholung',
                  occasion.repeat == Repeat.none
                      ? null
                      : [
                          occasion.repeatText,
                          if (occasion.until case final until?)
                            'bis ${showDay(until)}',
                        ].join(' '),
                ),
                ('Ort', occasion.place),
                ('Erinnerung', remindText(occasion)),
                (words.groupsTitle, words.groupText(store, occasion)),
                ('Eingetragen von', shortName(item.by)),
              ]),
            ),
            if (occasion.note.isNotEmpty)
              SelectableText(
                occasion.note,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            if (occasion.asks && off == null)
              _Replies(store: store, words: words, item: item, day: day),
          ],
        ),
      );
    },
  );
}

/// Die eigenen Antworten und die der anderen, mit Namen.
class _Replies extends StatelessWidget {
  const _Replies({
    required this.store,
    required this.words,
    required this.item,
    required this.day,
  });

  final CircleStore store;
  final CalendarWords words;
  final Shared<Occasion> item;
  final DateTime day;

  Future<void> _set(BuildContext context, Askee askee, Answer answer) =>
      attempt(context, () => store.answer(item.value, answer));

  String _name(Entry<Answer> answer, {bool own = true}) => [
    own && answer.isOwn && answer.value.who.isEmpty
        ? 'Du'
        : store.askeeName(answer.sender, answer.value.who),
    if (answer.value.guests > 0) '+${answer.value.guests}',
    if (answer.value.note.isNotEmpty) '(${answer.value.note})',
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final all = store.answers(item.key, day);
    final open = item.value.endOn(day).isAfter(store.now);
    final answered = {for (final answer in all) store.answererId(answer)};
    final waiting = [
      for (final askee in store.expected(item.value))
        if (!answered.contains(store.askeeId(askee))) askee,
    ];
    List<Entry<Answer>> of(Reply reply) => [
      for (final answer in all)
        if (answer.value.reply == reply) answer,
    ];
    final coming = of(Reply.yes)
        .fold(0, (sum, answer) => sum + 1 + answer.value.guests);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open)
          for (final askee in store.mine(item.value)) _mine(context, askee),
        Heading(
          'Antworten',
          trailing: all.isEmpty
              ? null
              : IconButton(
                  key: const Key('reply-copy'),
                  tooltip: 'Liste kopieren',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _asText(of, waiting)),
                    );
                    if (context.mounted) showNote(context, 'Kopiert');
                  },
                  icon: const Icon(Icons.copy_outlined, size: 20),
                ),
        ),
        Panel(
          child: all.isEmpty
              ? Text(
                  'Noch hat niemand geantwortet.',
                  style: TextStyle(color: skin.textMuted),
                )
              : Details([
                  (
                    'Dabei${coming > 0 ? ' ($coming)' : ''}',
                    of(Reply.yes).map(_name).join(', '),
                  ),
                  ('Vielleicht', of(Reply.maybe).map(_name).join(', ')),
                  ('Nicht dabei', of(Reply.no).map(_name).join(', ')),
                  if (open)
                    (
                      'Offen',
                      [
                        for (final askee in waiting)
                          askee.userId == store.host.me.id && askee.who.isEmpty
                              ? 'Du'
                              : askee.name,
                      ].join(', '),
                    ),
                ]),
        ),
      ],
    );
  }

  Widget _mine(BuildContext context, Askee askee) {
    final mine = store.myAnswer(item.key, day, askee.who)?.value;
    final suffix = askee.who.isEmpty ? '' : '-${askee.who}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          askee.who.isEmpty ? 'Bist du dabei?' : 'Ist ${askee.name} dabei?',
        ),
        Choices(
          values: Reply.values,
          selected: (reply) => reply == mine?.reply,
          label: (reply) => reply.label,
          keyOf: (reply) => Key('reply-${reply.name}$suffix'),
          onTap: (reply) => _set(
            context,
            askee,
            mine?.copyWith(reply: reply) ??
                Answer(to: item.key, day: day, reply: reply, who: askee.who),
          ),
        ),
        if (mine != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              if (mine.reply != Reply.no && askee.who.isEmpty)
                TextButton(
                  key: const Key('reply-guest'),
                  onPressed: () => _set(
                    context,
                    askee,
                    mine.copyWith(guests: (mine.guests + 1) % 6),
                  ),
                  child: Text(
                    mine.guests == 0
                        ? 'Ich bringe jemanden mit'
                        : 'Mit ${mine.guests} weiteren',
                  ),
                ),
              TextButton(
                key: Key('reply-note$suffix'),
                onPressed: () async {
                  final note = await askText(
                    context,
                    title: 'Hinweis zur Antwort',
                    action: 'Speichern',
                    hint: 'Komme später',
                    note: 'Den Hinweis lesen alle.',
                    initial: mine.note,
                    maxLength: 200,
                    lines: 2,
                    required: false,
                  );
                  if (note != null && context.mounted) {
                    await _set(context, askee, mine.copyWith(note: note));
                  }
                },
                child: Text(
                  mine.note.isEmpty ? 'Hinweis ergänzen' : 'Hinweis ändern',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _asText(
    List<Entry<Answer>> Function(Reply reply) of,
    List<Askee> waiting,
  ) => [
    '${item.value.title}, ${showDay(day)}, ${item.value.timeText(day)}',
    for (final reply in Reply.values)
      if (of(reply) case final some when some.isNotEmpty)
        '${reply.label}: '
            '${some.map((a) => _name(a, own: false)).join(', ')}',
    if (waiting.isNotEmpty)
      'Offen: ${waiting.map((askee) => askee.name).join(', ')}',
  ].join('\n');
}

/// Ein Termin aus einem fremden Kalender, nur zu lesen.
class ForeignPage extends StatelessWidget {
  const ForeignPage({
    super.key,
    required this.store,
    required this.words,
    required this.next,
  });

  final CircleStore store;
  final CalendarWords words;
  final Happening next;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final occasion = next.occasion;
    return Scaffold(
      appBar: AppBar(title: Text(next.source ?? 'Termin')),
      bottomNavigationBar: !words.mayEdit(store)
          ? null
          : BottomActions(
              primary: FilledButton(
                key: const Key('foreign-take'),
                onPressed: () => openPage<bool>(
                  context,
                  EditOccasion(
                    store: store,
                    words: words,
                    preset: occasion,
                    intro:
                        'Beim Speichern sehen alle in ${store.circle!.name}, '
                        'was hier steht.',
                  ),
                ),
                child: const Text('Für alle eintragen'),
              ),
            ),
      body: PageList(
        children: [
          SelectableText(
            next.title,
            style: TextStyle(
              color: skin.text,
              fontSize: 23,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Panel(
            child: Details([
              ('Tag', showDay(next.day)),
              ('Zeit', occasion.timeText(next.day)),
              ('Ort', occasion.place),
              ('Kalender', next.source),
            ]),
          ),
          if (occasion.note.isNotEmpty)
            SelectableText(
              occasion.note,
              style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
            ),
          const Notice(
            icon: Icons.visibility_off_outlined,
            text:
                'Dieser Termin kommt aus deinem Kalender. Außer dir sieht ihn '
                'hier niemand.',
          ),
        ],
      ),
    );
  }
}

/// Wann erinnert wird, in Worten.
String remindText(Occasion occasion) => switch (occasion.remind) {
  null => 'Am Abend vorher',
  Occasion.noReminder => 'Keine',
  0 => occasion.minutes == null ? 'Am Morgen' : 'Zu Beginn',
  final minutes => '${showSpan(minutes)} vorher',
};
