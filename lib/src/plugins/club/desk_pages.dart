import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'desk.dart';
import 'search.dart';
import 'store.dart';

/// Der Weg vom Termin zur Anwesenheit, nur für die Aufsicht.
List<Widget> presenceActions(
  BuildContext context,
  CircleStore store,
  Happening next,
) {
  if (!store.leads || next.off != null) return const [];
  // Vorher gibt es nichts festzuhalten.
  if (next.day.isAfter(dayOf(store.now))) return const [];
  final desk = DeskStore.of(store.host);
  final known = desk.attendance(next.key, next.day);
  return [
    const Heading('Nur für die Aufsicht'),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: const Key('presence'),
        onPressed: () => openPage<void>(
          context,
          desk.circle == null
              ? DeskPage(store: desk)
              : PresencePage(store: desk, next: next),
        ),
        icon: const Icon(Icons.fact_check_outlined, size: 20),
        label: Text(
          known == null
              ? 'Anwesenheit erfassen'
              : 'Anwesend: ${known.here.length} von ${known.all.length}',
        ),
      ),
    ),
  ];
}

/// Wer war da? Vorgewählt ist, wer zugesagt hat.
class PresencePage extends StatefulWidget {
  const PresencePage({super.key, required this.store, required this.next});

  final DeskStore store;
  final Happening next;

  @override
  State<PresencePage> createState() => _PresencePageState();
}

class _PresencePageState extends State<PresencePage> {
  Happening get _next => widget.next;
  ClubStore get _club => widget.store.club;

  String _search = '';
  late final Set<String> _all;
  late final Set<String> _here;

  @override
  void initState() {
    super.initState();
    final known = widget.store.attendance(_next.key, _next.day);
    final expected = [
      for (final askee in _club.expected(_next.occasion)) _club.askeeId(askee),
    ];
    final coming = [
      for (final answer in _club.answers(_next.key, _next.day))
        if (answer.value.reply == Reply.yes) _club.answererId(answer),
    ];
    _all = {...?known?.all, ...?known?.here, ...expected, ...coming};
    _here = known == null ? coming.toSet() : {...known.here};
  }

  @override
  Widget build(BuildContext context) {
    final people = _all.toList()
      ..sort(
        (a, b) => widget.store
            .nameOf(a)
            .toLowerCase()
            .compareTo(widget.store.nameOf(b).toLowerCase()),
      );
    return FormPage(
      title: 'Wer war da?',
      action: 'Speichern',
      onSave: (context) => attempt(
        context,
        () => widget.store.saveAttendance(
          Attendance(
            to: _next.key,
            day: _next.day,
            title: _next.title,
            groups: _next.occasion.groups,
            here: _here,
            all: _all,
          ),
        ),
      ),
      children: [
        Heading(_next.title, hint: showDay(_next.day)),
        PersonSearch(
          count: people.length,
          onChanged: (text) => setState(() => _search = text),
        ),
        for (final id in people.where(
          (id) => matches(widget.store.nameOf(id), _search),
        ))
          CheckboxListTile(
            key: Key('here-$id'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(widget.store.nameOf(id)),
            value: _here.contains(id),
            onChanged: (value) =>
                setState(() => value! ? _here.add(id) : _here.remove(id)),
          ),
        const Notice(
          icon: Icons.lock_outline,
          text:
              'Nur die Aufsicht liest das. Gründe für das Fehlen gehören nicht '
              'hierher.',
        ),
      ],
    );
  }
}

enum _Part { presence, dues }

/// Anwesenheit und Beiträge.
class DeskPage extends StatefulWidget {
  const DeskPage({super.key, required this.store});

  final DeskStore store;

  @override
  State<DeskPage> createState() => _DeskPageState();
}

class _DeskPageState extends State<DeskPage> {
  _Part _part = _Part.presence;
  int _days = 90;
  String? _team;
  bool _busy = false;
  String _search = '';

  DeskStore get _store => widget.store;
  ClubStore get _club => _store.club;

  Future<void> _open() async {
    setState(() => _busy = true);
    await attempt(context, _store.open);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final board = _store.circle;
      return Scaffold(
        appBar: AppBar(title: const Text('Anwesenheit und Beiträge')),
        body: !_club.leads
            ? const EmptyHint(
                icon: Icons.lock_outline,
                text: 'Das sieht nur, wer die Aufsicht hat',
              )
            : board == null
            ? _closed(context)
            : WithAction(
                actionKey: const Key('due-new'),
                label: 'Beitrag anlegen',
                icon: Icons.add,
                onPressed: _part == _Part.dues
                    ? () => openPage<bool>(context, EditDue(store: _store))
                    : null,
                child: PageList(
                  children: [
                    ..._people(context),
                    Segments(
                      values: _Part.values,
                      selected: _part,
                      label: (part) => switch (part) {
                        _Part.presence => 'Anwesend',
                        _Part.dues => 'Beiträge',
                      },
                      keyOf: (part) => Key('desk-${part.name}'),
                      onSelected: (part) => setState(() => _part = part),
                    ),
                    const SizedBox(height: 14),
                    ...switch (_part) {
                      _Part.presence => _presence(context),
                      _Part.dues => _dues(context),
                    },
                  ],
                ),
              ),
      );
    },
  );

  Widget _closed(BuildContext context) {
    final skin = context.skin;
    final waits = _club.deskId != null;
    final founds = _club.circle?.isFounder ?? false;
    return PageList(
      children: [
        Text(
          'Eine eigene Tafel für die Aufsicht',
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Anwesenheit und Beiträge stehen getrennt vom Verein auf einer '
          'eigenen, verschlüsselten Tafel. Dort ist nur, wer die Aufsicht hat. '
          'Anwesenheit löscht Simul nach ${DeskStore.keptDays} Tagen.',
          style: TextStyle(color: skin.textMuted, height: 1.4),
        ),
        const SizedBox(height: 16),
        const Notice(
          icon: Icons.privacy_tip_outlined,
          text:
              'Sagt den Mitgliedern, dass ihr das festhaltet und wozu. Auf '
              'Nachfrage bekommt jeder eine Auskunft, sie steht unter '
              'Mitglieder im Menü der Person.',
        ),
        if (waits)
          Text(
            'Die Tafel gibt es schon. Bitte jemanden aus der Aufsicht, dich '
            'dort einzuladen.',
            style: TextStyle(color: skin.text),
          )
        else if (founds)
          FilledButton(
            key: const Key('desk-open'),
            onPressed: _busy ? null : _open,
            child: const Text('Tafel einrichten'),
          )
        else
          Text(
            'Einrichten kann sie, wer den Verein angelegt hat.',
            style: TextStyle(color: skin.text),
          ),
      ],
    );
  }

  /// Wer hier nicht (mehr) hingehört oder noch fehlt.
  List<Widget> _people(BuildContext context) => [
    for (final member in _store.strangers)
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${shortName(member.user)} liest hier mit, hat im Verein aber '
              'keine Aufsicht.',
              style: TextStyle(color: context.skin.text),
            ),
            TextButton(
              key: Key('desk-out-${member.user.id}'),
              onPressed: () =>
                  attempt(context, () => _store.dismiss(member.user.id)),
              child: const Text('Von dieser Tafel entfernen'),
            ),
          ],
        ),
      ),
    for (final member in _store.absent)
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${shortName(member.user)} hat die Aufsicht, ist hier aber noch '
              'nicht eingeladen.',
              style: TextStyle(color: context.skin.text),
            ),
            TextButton(
              key: Key('desk-in-${member.user.id}'),
              onPressed: () =>
                  attempt(context, () => _store.admit(member.user.id)),
              child: const Text('Einladen'),
            ),
          ],
        ),
      ),
  ];

  List<Widget> _presence(BuildContext context) {
    final skin = context.skin;
    final teams = _club.teams;
    final team = teams.containsKey(_team) ? _team : null;
    final all = _store.presence(days: _days, team: team).entries.toList()
      ..sort(
        (a, b) => _store
            .nameOf(a.key)
            .toLowerCase()
            .compareTo(_store.nameOf(b.key).toLowerCase()),
      );
    return [
      Choices(
        values: const [30, 90, 365],
        selected: (days) => days == _days,
        label: (days) => switch (days) {
          30 => '30 Tage',
          90 => '3 Monate',
          _ => '12 Monate',
        },
        keyOf: (days) => Key('presence-$days'),
        onTap: (days) => setState(() => _days = days),
      ),
      if (teams.isNotEmpty) ...[
        const SizedBox(height: 8),
        Choices(
          values: teams.keys,
          selected: (id) => id == team,
          label: (id) => 'Nur ${teams[id]!}',
          keyOf: (id) => Key('presence-team-$id'),
          onTap: (id) => setState(() => _team = id == team ? null : id),
        ),
      ],
      const SizedBox(height: 14),
      PersonSearch(
        count: all.length,
        onChanged: (text) => setState(() => _search = text),
      ),
      if (all.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: EmptyHint(
            icon: Icons.fact_check_outlined,
            text:
                'Öffne einen Termin von heute oder früher und wähle '
                '„Anwesenheit erfassen“',
          ),
        )
      else
        Panel(
          child: Column(
            children: [
              for (final MapEntry(key: id, value: (here, total)) in all.where(
                (entry) => matches(_store.nameOf(entry.key), _search),
              ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _store.nameOf(id),
                          style: TextStyle(color: skin.text),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '$here von $total',
                        style: TextStyle(
                          color: skin.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _dues(BuildContext context) {
    final skin = context.skin;
    final all = _store.dues;
    return [
      if (all.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: EmptyHint(
            icon: Icons.payments_outlined,
            text: 'Hier steht, wer welchen Beitrag bezahlt hat',
          ),
        ),
      for (final due in all)
        Panel(
          key: Key('due-${due.key}'),
          onTap: () =>
              openPage<void>(context, DuePage(store: _store, id: due.key)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                due.value.title,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                showCents(due.value.cents),
                style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Facts([
                switch (openPayers(_store, due).length) {
                  0 => 'nichts offen',
                  final n => '$n offen',
                },
                if (due.value.until case final until?)
                  'bis ${showDay(until, now: _store.now)}',
                _club.teamNames(due.value.groups),
              ]),
            ],
          ),
        ),
    ];
  }
}

List<Askee> openPayers(DeskStore store, Shared<Due> due) => [
  for (final askee in store.payers(due.value))
    if (store.stateOf(due.key, store.askeeId(askee)) == PaidState.open) askee,
];

class DuePage extends StatelessWidget {
  const DuePage({super.key, required this.store, required this.id});

  final DeskStore store;
  final String id;

  Future<void> _drop(BuildContext context, Shared<Due> due) async {
    final sure = await confirm(
      context,
      title: '${due.value.title} entfernen?',
      text: 'Auch die Vermerke, wer bezahlt hat, verschwinden.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => store.drop(due)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final due = store.due(id);
      if (due == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.payments_outlined,
            text: 'Diesen Beitrag gibt es nicht mehr',
          ),
        );
      }
      final skin = context.skin;
      final open = openPayers(store, due);
      final payers = store.payers(due.value);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Beitrag'),
          actions: [
            PopupMenuButton<VoidCallback>(
              key: const Key('due-menu'),
              tooltip: 'Mehr',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () =>
                      openPage<bool>(context, EditDue(store: store, due: due)),
                  child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
                ),
                if (open.isNotEmpty)
                  PopupMenuItem(
                    key: const Key('due-copy'),
                    value: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: [
                            '${due.value.title}, ${showCents(due.value.cents)}, '
                                'offen:',
                            for (final askee in open) askee.name,
                          ].join('\n'),
                        ),
                      );
                      if (context.mounted) showNote(context, 'Kopiert');
                    },
                    child: const MenuLine(
                      Icons.copy_outlined,
                      'Offene kopieren',
                    ),
                  ),
                PopupMenuItem(
                  key: const Key('due-drop'),
                  value: () => _drop(context, due),
                  child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                ),
              ],
            ),
          ],
        ),
        body: PageList(
          children: [
            Text(
              due.value.title,
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              [
                showCents(due.value.cents),
                if (due.value.until case final until?) 'bis ${showDay(until)}',
              ].join(', '),
              style: TextStyle(color: skin.text, fontSize: 16),
            ),
            const SizedBox(height: 16),
            const Text(
              'Simul merkt sich nur, was ihr hier eintragt. Geld bewegt es '
              'nicht, und eine Buchführung ersetzt es nicht.',
            ),
            const SizedBox(height: 16),
            Details([
              ('Offen', showCents(open.length * due.value.cents)),
              (
                'Bezahlt',
                showCents(
                  [
                        for (final askee in payers)
                          if (store.stateOf(id, store.askeeId(askee)) ==
                              PaidState.paid)
                            askee,
                      ].length *
                      due.value.cents,
                ),
              ),
            ]),
            const SizedBox(height: 12),
            _Payers(store: store, due: due, payers: payers),
          ],
        ),
      );
    },
  );
}

/// Eine Zeile je Person: ein Tipp für „bezahlt“, der Rest im Menü. Offene stehen
/// oben. Die Reihenfolge gilt, solange die Seite offen ist, damit beim Antippen
/// nichts springt.
class _Payers extends StatefulWidget {
  const _Payers({required this.store, required this.due, required this.payers});

  final DeskStore store;
  final Shared<Due> due;
  final List<Askee> payers;

  @override
  State<_Payers> createState() => _PayersState();
}

class _PayersState extends State<_Payers> {
  late final Set<String> _done = {
    for (final askee in widget.payers)
      if (_state(_id(askee)) != PaidState.open) _id(askee),
  };
  String _search = '';

  String _id(Askee askee) => widget.store.askeeId(askee);
  PaidState _state(String who) => widget.store.stateOf(widget.due.key, who);

  void _set(String who, PaidState state) =>
      attempt(context, () => widget.store.setPaid(widget.due, who, state));

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final askee in widget.payers)
        if (matches(askee.name, _search)) askee,
    ];
    return Column(
      children: [
        PersonSearch(
          count: widget.payers.length,
          onChanged: (text) => setState(() => _search = text),
        ),
        for (final askee in [
          ...shown.where((a) => !_done.contains(_id(a))),
          ...shown.where((a) => _done.contains(_id(a))),
        ])
          _tile(askee, _id(askee)),
      ],
    );
  }

  Widget _tile(Askee askee, String who) {
    final state = _state(who);
    final day = widget.store.paid(widget.due.key, who)?.day;
    return CheckboxListTile(
      key: Key('paid-$who'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(askee.name),
      subtitle: switch (state) {
        PaidState.open => null,
        PaidState.paid => Text(
          day == null ? 'Bezahlt' : 'Bezahlt, eingetragen am ${showDay(day)}',
        ),
        PaidState.free => const Text('Befreit'),
      },
      value: state == PaidState.paid,
      onChanged: (value) => _set(who, value! ? PaidState.paid : PaidState.open),
      secondary: PopupMenuButton<PaidState>(
        key: Key('paid-menu-$who'),
        tooltip: 'Mehr',
        onSelected: (state) => _set(who, state),
        itemBuilder: (_) => [
          for (final other in PaidState.values)
            if (other != state)
              PopupMenuItem(
                key: Key('paid-${other.name}-$who'),
                value: other,
                child: Text(other.label),
              ),
        ],
      ),
    );
  }
}

class EditDue extends StatefulWidget {
  const EditDue({super.key, required this.store, this.due});

  final DeskStore store;
  final Shared<Due>? due;

  @override
  State<EditDue> createState() => _EditDueState();
}

class _EditDueState extends State<EditDue> {
  late final Due? _old = widget.due?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _amount = TextEditingController(
    text: _old == null ? '' : showCents(_old.cents).replaceAll(' €', ''),
  );
  late DateTime? _until = _old?.until;
  late final _groups = {...?_old?.groups};

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final teams = widget.store.club.teams;
    final cents = readCents(_amount.text);
    return FormPage(
      title: _old == null ? 'Beitrag anlegen' : 'Beitrag bearbeiten',
      action: 'Speichern',
      missing: _title.text.trim().isEmpty
          ? 'Gib eine Bezeichnung an.'
          : cents == null
          ? 'Gib den Betrag an, etwa 12,50.'
          : null,
      onSave: (context) => attempt(
        context,
        () => widget.store.saveDue(
          Due(
            title: _title.text.trim(),
            cents: cents!,
            until: _until,
            groups: _groups.where(teams.containsKey).toList(),
          ),
          key: widget.due?.key,
        ),
      ),
      children: [
        FormText(
          key: const Key('due-title'),
          controller: _title,
          label: 'Bezeichnung',
          hint: 'Mitgliedsbeitrag 2027',
          maxLength: Due.maxTitle,
          onChanged: (_) => setState(() {}),
        ),
        FormText(
          key: const Key('due-amount'),
          controller: _amount,
          label: 'Betrag je Person',
          suffix: '€',
          number: true,
          maxLength: 10,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        PickField(
          key: const Key('due-until'),
          label: 'Zu zahlen bis (freiwillig)',
          value: _until == null ? null : showDay(_until!),
          icon: Icons.event_outlined,
          onClear: () => setState(() => _until = null),
          onTap: () async {
            final day = await pickDay(
              context,
              now: widget.store.now,
              initial: _until,
            );
            if (day != null) setState(() => _until = day);
          },
        ),
        if (teams.isNotEmpty) ...[
          const Heading('Gruppen', hint: 'Ohne Auswahl zahlen alle.'),
          Choices(
            values: teams.keys,
            selected: _groups.contains,
            label: (id) => teams[id]!,
            keyOf: (id) => Key('due-group-$id'),
            onTap: (id) => setState(() {
              if (!_groups.remove(id)) _groups.add(id);
            }),
          ),
        ],
      ],
    );
  }
}
