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
      final edits = store.mayEdit(item);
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
                ('Treffen', occasion.meetText(day)),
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
                (
                  'Antwort bis',
                  switch (occasion.deadlineOn(day)) {
                    final deadline? => sentence(showWhen(deadline, store.now)),
                    null => null,
                  },
                ),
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
            ...?words.more?.call(context, store, Happening(item, day)),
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

  Happening get _next => Happening(item, day);

  /// Bei begrenzten Plätzen bringt niemand jemanden mit.
  bool get _limited => item.value.places != null;

  Future<void> _set(BuildContext context, Askee askee, Answer answer) =>
      attempt(context, () => store.answer(item.value, answer));

  Answer _answerOf(Askee askee) =>
      store.myAnswer(item.key, day, askee.who)?.value ??
      Answer(to: item.key, day: day, reply: Reply.yes, who: askee.who);

  String _who(Entry<Answer> answer, {bool own = true}) =>
      own && answer.isOwn && answer.value.who.isEmpty
      ? 'Du'
      : store.askeeName(answer.sender, answer.value.who);

  String _name(Entry<Answer> answer, {bool own = true}) => [
    _who(answer, own: own),
    if (answer.value.guests > 0 && !_limited) '+${answer.value.guests}',
    if (answer.value.note.isNotEmpty) '(${answer.value.note})',
    if (store.isLate(item.value, answer)) '(nach der Frist)',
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
    final line = _limited ? store.line(item.key, day) : const <String>[];
    final queue = [
      for (final id in line.skip(item.value.places ?? 0))
        ...all.where((answer) => store.answererId(answer) == id),
    ];
    final there = _limited
        ? [
            for (final id in line.take(item.value.places!))
              ...all.where((answer) => store.answererId(answer) == id),
          ]
        : of(Reply.yes);
    final coming = _limited
        ? there.length
        : there.fold(0, (sum, answer) => sum + 1 + answer.value.guests);
    final others = waiting.where((a) => a.userId != store.host.me.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open)
          for (final askee in store.mine(item.value)) _mine(context, askee),
        if (item.value.tasks.isNotEmpty) _tasks(context, of(Reply.yes), open),
        if (item.value.rides) _rides(context, of(Reply.yes), open),
        Heading(
          'Antworten',
          trailing: all.isEmpty
              ? null
              : IconButton(
                  key: const Key('reply-copy'),
                  tooltip: 'Liste kopieren',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _asText(of, queue, waiting)),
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
                    _limited
                        ? 'Dabei ($coming von ${item.value.places})'
                        : 'Dabei${coming > 0 ? ' ($coming)' : ''}',
                    there.map(_name).join(', '),
                  ),
                  (
                    'Warteliste',
                    [
                      for (final (i, answer) in queue.indexed)
                        '${i + 1}. ${_name(answer)}',
                    ].join(', '),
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
        if (open && others.isNotEmpty && store.mayEdit(item)) _nudge(context),
      ],
    );
  }

  /// Bittet um fehlende Antworten, höchstens einmal am Tag.
  Widget _nudge(BuildContext context) {
    final last = store.nudged(_next);
    final done = last != null && dayOf(last) == dayOf(store.now);
    return Align(
      alignment: Alignment.centerLeft,
      child: done
          ? Text(
              'Heute um ${showTime(last)} Uhr an die Antwort erinnert.',
              style: TextStyle(color: context.skin.textMuted),
            )
          : TextButton.icon(
              key: const Key('reply-nudge'),
              onPressed: () => attempt(
                context,
                () => store.nudge(_next),
                done: 'Erinnert wird, wer noch nicht geantwortet hat.',
              ),
              icon: const Icon(Icons.notifications_active_outlined, size: 20),
              label: const Text('An die Antwort erinnern'),
            ),
    );
  }

  /// Wer übernimmt was? Eintragen kann sich, wer dabei ist.
  Widget _tasks(BuildContext context, List<Entry<Answer>> there, bool open) {
    final skin = context.skin;
    final me = store.mine(item.value).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading('Wer übernimmt was?'),
        Panel(
          child: Column(
            children: [
              for (final (i, task) in item.value.tasks.indexed)
                Builder(
                  builder: (context) {
                    final by = [
                      for (final answer in there)
                        if (answer.value.tasks.contains(task)) _who(answer),
                    ];
                    final old = me == null
                        ? null
                        : store.myAnswer(item.key, day, me.who)?.value;
                    final mine = old?.tasks.contains(task) ?? false;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(task, style: TextStyle(color: skin.text)),
                                Text(
                                  by.isEmpty ? 'Noch offen' : by.join(', '),
                                  style: TextStyle(color: skin.textMuted),
                                ),
                              ],
                            ),
                          ),
                          if (open && me != null)
                            TextButton(
                              key: Key('task-$i'),
                              onPressed: () => _set(
                                context,
                                me,
                                _answerOf(me).copyWith(
                                  reply: Reply.yes,
                                  tasks: [
                                    for (final other
                                        in old?.tasks ?? const <String>[])
                                      if (other != task) other,
                                    if (!mine) task,
                                  ],
                                ),
                              ),
                              child: Text(mine ? 'Abgeben' : 'Übernehmen'),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Wer fährt, wer sucht eine Mitfahrt? Ohne Adressen, den Treffpunkt klären
  /// die Beteiligten im Gespräch.
  Widget _rides(BuildContext context, List<Entry<Answer>> there, bool open) {
    final skin = context.skin;
    final me = store.mine(item.value).firstOrNull;
    final old = me == null
        ? null
        : store.myAnswer(item.key, day, me.who)?.value;
    final (seats, sought) = (
      there.fold(0, (sum, answer) => sum + answer.value.seats),
      there.where((answer) => answer.value.ride).length,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          'Fahrten',
          hint: seats == 0 && sought == 0
              ? null
              : seats >= sought
              ? 'Es ist für alle Platz.'
              : 'Es fehlen noch ${sought - seats} Plätze.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Details([
                for (final answer in there)
                  if (answer.value.seats > 0)
                    (
                      _who(answer),
                      answer.value.seats == 1
                          ? 'nimmt 1 Person mit'
                          : 'nimmt ${answer.value.seats} Personen mit',
                    ),
                (
                  'Suchen Mitfahrt',
                  [
                    for (final answer in there)
                      if (answer.value.ride) _who(answer),
                  ].join(', '),
                ),
              ]),
              if (seats == 0 && sought == 0)
                Text(
                  'Noch bietet und sucht niemand eine Fahrt.',
                  style: TextStyle(color: skin.textMuted),
                ),
              if (open && me != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      key: const Key('ride-need'),
                      label: const Text('Ich suche eine Mitfahrt'),
                      selected: old?.ride ?? false,
                      onSelected: (value) => _set(
                        context,
                        me,
                        _answerOf(me)
                            .copyWith(reply: Reply.yes, ride: value, seats: 0),
                      ),
                    ),
                    Text(
                      'Freie Plätze bei mir:',
                      style: TextStyle(color: skin.text),
                    ),
                    for (final n in const [1, 2, 3, 4])
                      FilterChip(
                        key: Key('ride-$n'),
                        label: Text('$n'),
                        tooltip: n == 1
                            ? 'Ich nehme 1 Person mit'
                            : 'Ich nehme $n Personen mit',
                        selected: old?.seats == n,
                        onSelected: (value) => _set(
                          context,
                          me,
                          _answerOf(me).copyWith(
                            reply: Reply.yes,
                            ride: false,
                            seats: value ? n : 0,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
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
        if (mine?.reply == Reply.yes)
          if (store.waitingAt(_next, store.askeeId(askee)) case final place?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Notice(
                icon: Icons.hourglass_empty,
                text:
                    'Alle Plätze sind vergeben. '
                    '${askee.who.isEmpty ? 'Du stehst' : '${askee.name} steht'} '
                    'auf der Warteliste an Stelle $place. Wird ein Platz frei, '
                    'meldet Simul es.',
              ),
            ),
        if (mine != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              if (mine.reply != Reply.no && askee.who.isEmpty && !_limited)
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
    List<Entry<Answer>> queue,
    List<Askee> waiting,
  ) => [
    '${item.value.title}, ${showDay(day)}, ${item.value.timeText(day)}',
    for (final (label, some) in [
      for (final reply in Reply.values)
        (reply.label, of(reply).where((a) => !queue.contains(a))),
      ('Warteliste', queue),
    ])
      if (some.isNotEmpty)
        '$label: ${some.map((a) => _name(a, own: false)).join(', ')}',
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
