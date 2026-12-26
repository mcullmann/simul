import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'post.dart';
import 'store.dart';

const supportBoards = BoardWords(
  one: 'Gruppe',
  many: 'Gruppen',
  newOne: 'Gruppe gründen',
  icon: Icons.spa_outlined,
  headline: 'Reden mit Menschen, die es kennen',
  intro:
      'Kleine Gruppen, in denen man sich unter einem selbst gewählten Namen '
      'austauscht. Eine Gruppe für Fremde braucht einen Träger, der sie '
      'begleitet: eine Kontaktstelle, einen Verein, eine Klinik.',
  searchLabel: 'Thema oder Ort',
  nameHint: 'Leben mit Rheuma',
  options: [closedBoard, requestBoard],
);

BoardsView supportBoardsView(SupportStore store, {bool isStart = false}) =>
    BoardsView(
      store: store,
      words: supportBoards,
      isStart: isStart,
      onCreate: (context, name) => openPage<NewBoard>(
        context,
        CreateGroup(name: name, me: store.host.me.id),
      ),
      beforeJoin: _agree,
    );

Future<bool> _agree(BuildContext context, PluginBoard board) async =>
    await openPage<bool>(context, JoinPage(board: board)) ?? false;

const _noCarer =
    'Diese Gruppe hat keinen Träger. Niemand mit Ausbildung liest mit, und bei '
    'Streit oder in einer Krise ist niemand zuständig. Das passt für Leute, die '
    'sich kennen.';

/// Zeigt vor dem Beitritt, worauf man sich einlässt.
class JoinPage extends StatelessWidget {
  const JoinPage({super.key, required this.board});

  final PluginBoard board;

  @override
  Widget build(BuildContext context) => FormPage(
    title: board.name,
    action: board.access == BoardAccess.onRequest ? 'Weiter' : 'Beitreten',
    onSave: (_) async => true,
    children: [
      if (board.about.isNotEmpty)
        Text(
          board.about,
          style: TextStyle(color: context.skin.text, height: 1.5),
        ),
      if (Carer.of(board) case final carer?)
        Details([('Träger', carer.org), ('Kontakt', carer.contact)])
      // Vor dem Beitritt kennt Simul nur die Beschreibung.
      else
        const Notice(
          icon: Icons.person_off_outlined,
          text:
              'Steht in der Beschreibung kein Träger, begleitet niemand die '
              'Gruppe. Dann passt sie nur für Leute, die sich kennen.',
        ),
      if (board.access == BoardAccess.onRequest)
        const Notice(
          icon: Icons.how_to_reg_outlined,
          text:
              'Du fragst an, und die Gruppe entscheidet. Mitlesen kannst du '
              'erst danach. Schreib in die Anfrage nichts über deine '
              'Gesundheit, sie ist auch für den Server lesbar.',
        )
      else if (board.access == BoardAccess.sealed)
        const Notice(
          strong: true,
          icon: Icons.lock_open_outlined,
          text:
              'Dieser Gruppe kann jeder beitreten und dann mitlesen, ohne dass '
              'jemand zustimmt.',
        ),
      const Notice(
        icon: Icons.badge_outlined,
        title: 'Am besten mit eigenem Konto',
        text:
            'Du schreibst unter einem selbst gewählten Namen, aber deine '
            'Matrix-ID können Mitglieder herausfinden, und der Server sieht, '
            'dass dein Konto in dieser Gruppe ist. Melde deshalb vor dem '
            'Beitritt in den Einstellungen des Bereichs unter „Konto“ ein '
            'zweites Konto an. Dann sehen andere hier nicht deine private Adresse.',
      ),
      const _Rules(),
    ],
  );
}

class _Rules extends StatelessWidget {
  const _Rules();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Heading('Was hier gilt'),
      for (final rule in groupRules)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check, size: 18, color: context.skin.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  rule,
                  style: TextStyle(color: context.skin.text, height: 1.4),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class CreateGroup extends StatefulWidget {
  const CreateGroup({super.key, required this.name, required this.me});

  final String name;
  final String me;

  @override
  State<CreateGroup> createState() => _CreateGroupState();
}

class _CreateGroupState extends State<CreateGroup> {
  late final _name = TextEditingController(text: widget.name);
  final _about = TextEditingController();
  final _org = TextEditingController();
  final _contact = TextEditingController();
  bool _carried = false;
  bool _findable = false;
  bool _confirmed = false;

  static const _neutral = ['Donnerstagsrunde', 'Teekreis', 'Zimmer vier'];

  @override
  void dispose() {
    for (final field in [_name, _about, _org, _contact]) {
      field.dispose();
    }
    super.dispose();
  }

  String? get _missing => _name.text.trim().isEmpty
      ? 'Die Gruppe braucht einen Namen.'
      : !_carried
      ? null
      : _org.text.trim().isEmpty || _contact.text.trim().isEmpty
      ? 'Nenne den Träger und wie man ihn erreicht.'
      : !_confirmed
      ? 'Bestätige noch, dass der Träger die Gruppe begleitet.'
      : null;

  bool get _open => _carried && _findable;

  void _create() {
    final (name, about, org, contact) = (
      _name.text.trim(),
      _about.text.trim(),
      _org.text.trim(),
      _contact.text.trim(),
    );
    Navigator.pop(
      context,
      NewBoard(
        name,
        _open ? BoardAccess.onRequest : BoardAccess.closed,
        // Beim Suchen ist nur die Beschreibung zu sehen, deshalb steht der
        // Träger auch dort.
        about: [
          if (about.isNotEmpty) about,
          if (_carried) 'Träger: $org, Kontakt: $contact',
        ].join('\n'),
        data: {
          'v': 1,
          if (_carried)
            'carer': Carer(
              org: org,
              contact: contact,
              people: [widget.me],
            ).toData(),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gruppe gründen')),
    bottomNavigationBar: BottomActions(
      width: 620,
      note: _missing,
      primary: FilledButton(
        key: const Key('group-create'),
        onPressed: _missing == null ? _create : null,
        child: const Text('Gründen'),
      ),
    ),
    body: PageList(
      width: 620,
      children: [
        FormText(
          key: const Key('group-name'),
          controller: _name,
          label: 'Name',
          hint: _open ? 'Leben mit Rheuma' : _neutral.first,
          helper: _open
              ? 'Jeder kann den Namen lesen.'
              : 'Der Server kann den Namen lesen. Nimm besser einen, der nichts '
                    'über euch verrät.',
          maxLength: 60,
          onChanged: (_) => setState(() {}),
        ),
        if (!_open && _name.text.trim().isEmpty) ...[
          const SizedBox(height: 8),
          Choices(
            values: _neutral,
            selected: (_) => false,
            label: (name) => name,
            keyOf: (name) => Key('group-neutral-$name'),
            onTap: (name) => setState(() => _name.text = name),
          ),
        ],
        FormText(
          controller: _about,
          label: 'Für wen ist sie?',
          helper: 'Auch das kann der Server lesen.',
          maxLength: 300,
          lines: 4,
        ),
        const Heading('Wer steht dahinter?'),
        Segments(
          values: const [false, true],
          selected: _carried,
          label: (carried) => carried ? 'Ein Träger' : 'Wir selbst',
          keyOf: (carried) => Key('group-carried-$carried'),
          onSelected: (carried) => setState(() => _carried = carried),
        ),
        if (!_carried)
          const Notice(
            icon: Icons.person_off_outlined,
            text:
                'Ohne Träger ist die Gruppe nur für Eingeladene, und jedes '
                'Mitglied sieht, dass es keinen gibt. Die '
                'Selbsthilfekontaktstelle in deiner Nähe hilft beim Gründen.',
          )
        else ...[
          FormText(
            key: const Key('group-org'),
            controller: _org,
            label: 'Träger',
            hint: 'Selbsthilfekontaktstelle Hameln',
            maxLength: 120,
            onChanged: (_) => setState(() {}),
          ),
          FormText(
            key: const Key('group-contact'),
            controller: _contact,
            label: 'So erreicht man ihn',
            hint: 'Telefon, E-Mail oder Adresse',
            maxLength: 160,
            onChanged: (_) => setState(() {}),
          ),
          SwitchListTile(
            key: const Key('group-findable'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Jeder darf sie finden und anfragen'),
            subtitle: const Text('Sonst nur, wer eingeladen ist'),
            value: _findable,
            onChanged: (value) => setState(() => _findable = value),
          ),
          CheckboxListTile(
            key: const Key('group-confirm'),
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Ich handle im Auftrag des Trägers. Er liest regelmäßig mit und '
              'bearbeitet Meldungen.',
            ),
            subtitle: const Text(
              'Simul prüft das nicht. Meldungen kommen bei dir an.',
            ),
            value: _confirmed,
            onChanged: (value) => setState(() => _confirmed = value!),
          ),
        ],
      ],
    ),
  );
}

/// Alles zu einer Gruppe: wer sie trägt, was gilt, der eigene Name, Meldungen.
class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.store, required this.boardId});

  final SupportStore store;
  final String boardId;

  Future<void> _removeMine(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Alles von dir entfernen?',
      text:
          'Deine Beiträge und Antworten in dieser Gruppe verschwinden für '
          'alle. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () async {
      final count = await store.removeMine(boardId);
      if (context.mounted) {
        showNote(
          context,
          count == 1 ? '1 Eintrag entfernt' : '$count Einträge entfernt',
        );
      }
    });
  }

  Future<void> _leave(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Gruppe verlassen?',
      text:
          'Simul entfernt zuerst deine Beiträge und Antworten für alle. Danach '
          'liest du nicht mehr mit. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen und verlassen',
    );
    if (!sure || !context.mounted) return;
    // Scheitert das Entfernen, bleibt man, um es noch einmal zu versuchen.
    final left = await attempt(context, () async {
      await store.removeMine(boardId);
      await store.host.leaveBoard(boardId);
    });
    if (left && context.mounted) Navigator.pop(context);
  }

  Future<void> _addCarer(BuildContext context, PluginBoard board) async {
    final others = [
      for (final member in store.people(boardId))
        if (!member.invited && !store.isCarer(board, member.user.id)) member,
    ];
    final member = await showDialog<PluginMember>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Wer begleitet mit?'),
        children: [
          for (final member in others)
            SimpleDialogOption(
              key: Key('carer-pick-${member.user.id}'),
              onPressed: () => Navigator.pop(context, member),
              child: Text(_known(member.user)),
            ),
          if (others.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text('Lade die Person zuerst in die Gruppe ein.'),
            ),
        ],
      ),
    );
    if (member == null || !context.mounted) return;
    final sure = await confirm(
      context,
      title: 'Begleitung übertragen?',
      text:
          '${_known(member.user)} bekommt dann Meldungen samt Matrix-ID, lässt '
          'Leute herein, entfernt Einträge und schließt aus. Gib das nur '
          'jemandem, den der Träger dafür vorsieht.',
      action: 'Übertragen',
    );
    if (!sure || !context.mounted) return;
    await attempt(
      context,
      () => store.host.setModerator(boardId, member.user.id, true),
      done: 'Begleitet jetzt mit',
    );
  }

  /// Der Name in der Gruppe und die Matrix-ID, denn den Namen wählt jeder
  /// selbst.
  String _known(PluginUser user) =>
      [?store.aliasOf(boardId, user.id), user.id].join(', ');

  List<Widget> _care(BuildContext context, PluginBoard board) => [
    const Heading('Wer begleitet'),
    for (final member in store.people(boardId))
      if (store.isCarer(board, member.user.id))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_known(member.user)),
          trailing: member.isOwn || !member.moderates
              ? null
              : TextButton(
                  onPressed: () => attempt(
                    context,
                    () =>
                        store.host.setModerator(boardId, member.user.id, false),
                  ),
                  child: const Text('Beenden'),
                ),
        ),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        key: const Key('carer-add'),
        onPressed: () => _addCarer(context, board),
        child: const Text('Vertretung bestimmen'),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(store.board(boardId)?.name ?? 'Gruppe')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final board = store.board(boardId);
        if (board == null) return const SizedBox.shrink();
        final carer = Carer.of(board);
        final reports = [
          for (final report in store.reports)
            if (report.board.id == boardId) report,
        ];
        return PageList(
          children: [
            if (reports.isNotEmpty) ...[
              const Heading('Meldungen'),
              for (final report in reports)
                _ReportTile(store: store, report: report),
            ],
            for (final request in board.requests)
              _RequestTile(store: store, board: board, request: request),
            if (carer != null)
              Panel(
                title: 'Begleitet',
                child: Details([
                  ('Träger', carer.org),
                  ('Kontakt', carer.contact),
                  ('Mitglieder', '${board.members}'),
                ]),
              )
            else if (Carer.isKnown(board))
              const Notice(icon: Icons.person_off_outlined, text: _noCarer)
            else
              const Notice(
                text:
                    'Ob die Gruppe einen Träger hat, wird gerade beim Server '
                    'erfragt.',
              ),
            ListTile(
              key: const Key('group-alias'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Dein Name hier'),
              subtitle: Text(store.aliases[boardId] ?? 'Noch keiner'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => askAlias(context, store, boardId),
            ),
            SwitchListTile(
              key: const Key('group-loud'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Neue Beiträge melden'),
              subtitle: const Text(
                'Antworten auf deine Beiträge meldet Simul immer, ohne Inhalt.',
              ),
              value: store.loud.contains(boardId),
              onChanged: (value) => attempt(
                context,
                () => store.choose(
                  loud: value
                      ? {...store.loud, boardId}
                      : ({...store.loud}..remove(boardId)),
                ),
              ),
            ),
            if (carer != null && board.canModerate) ..._care(context, board),
            const _Rules(),
            const Heading(
              'Das möchte ich nicht sehen',
              hint: 'Gilt nur bei dir und in allen Gruppen.',
            ),
            Choices(
              values: Topic.values,
              selected: store.hidden.contains,
              label: (topic) => topic.label,
              keyOf: (topic) => Key('hide-${topic.name}'),
              onTap: (topic) => attempt(
                context,
                () => store.choose(
                  hidden: store.hidden.contains(topic)
                      ? ({...store.hidden}..remove(topic))
                      : {...store.hidden, topic},
                ),
              ),
            ),
            const Heading('Was von mir bleibt'),
            Text(
              'Wer neu dazukommt, liest nur, was danach geschrieben wird. '
              'Beiträge, zu denen 90 Tage lang nichts kam, zeigt Simul nicht '
              'mehr.',
              style: TextStyle(color: context.skin.textMuted, height: 1.4),
            ),
            SwitchListTile(
              key: const Key('group-sweep'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Meine alten Beiträge entfernen'),
              subtitle: const Text(
                'Dann verschwinden sie nach dieser Zeit auch vom Server, sobald '
                'Simul läuft. Gilt für alle Gruppen.',
              ),
              value: store.sweeps,
              onChanged: (value) =>
                  attempt(context, () => store.choose(sweeps: value)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('group-remove-mine'),
                  onPressed: () => _removeMine(context),
                  child: const Text('Alles von mir entfernen'),
                ),
                OutlinedButton(
                  key: const Key('group-leave'),
                  onPressed: () => _leave(context),
                  child: const Text('Gruppe verlassen'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

/// Fragt nach einem Namen, falls es noch keinen gibt. `false`: abgebrochen.
Future<bool> ensureAlias(
  BuildContext context,
  SupportStore store,
  String boardId,
) async =>
    store.aliases[boardId] != null || await askAlias(context, store, boardId);

/// Fragt nach dem Namen in einer Gruppe. `false`: abgebrochen.
Future<bool> askAlias(
  BuildContext context,
  SupportStore store,
  String boardId,
) async {
  final alias = await askText(
    context,
    title: 'Dein Name in dieser Gruppe',
    action: 'Speichern',
    label: 'Name',
    note:
        'Er steht über deinen Beiträgen. Nimm nicht deinen echten. Deine '
        'Matrix-ID können Mitglieder mit etwas Mühe trotzdem sehen.',
    initial: store.aliases[boardId] ?? '',
    maxLength: Post.maxAlias,
    lines: 1,
  );
  if (alias == null || !context.mounted) return false;
  return attempt(context, () => store.setAlias(boardId, alias));
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({required this.store, required this.report});

  final SupportStore store;
  final Report report;

  @override
  Widget build(BuildContext context) {
    final card = report.card;
    final text = card?.data.text('text', 400) ?? '';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Facts(['Gemeldet', showAgo(report.signal.at)])),
              if (card != null)
                CardMenu(
                  host: store.host,
                  card: card,
                  moderates: true,
                  onRemove: store.removeCard,
                ),
            ],
          ),
          Text(
            report.reason.isEmpty
                ? 'Ohne Begründung'
                : 'Ein Mitglied schreibt: „${report.reason}“',
            style: TextStyle(
              color: context.skin.text,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            text.isEmpty ? 'Der Eintrag ist nicht mehr da.' : text,
            style: TextStyle(color: context.skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            key: Key('report-done-${report.signal.id}'),
            onPressed: () => attempt(
              context,
              () => store.host.forgetSignal(report.signal.id),
            ),
            child: const Text('Erledigt'),
          ),
        ],
      ),
    );
  }
}

/// Jemand bittet um Einlass.
class _RequestTile extends StatelessWidget {
  const _RequestTile({
    required this.store,
    required this.board,
    required this.request,
  });

  final SupportStore store;
  final PluginBoard board;
  final BoardRequest request;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final id = request.user.id;
    Future<void> answer(bool accept) => attempt(
      context,
      () => store.host.answerRequest(board.id, id, accept: accept),
      done: accept ? 'Eingeladen' : 'Abgelehnt',
    );
    return Panel(
      title: 'Anfrage',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(id, style: TextStyle(color: skin.text)),
          if (request.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Die Person schreibt: „${request.reason}“',
              style: TextStyle(color: skin.text, height: 1.4),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: Key('ask-accept-$id'),
                onPressed: () => answer(true),
                child: const Text('Hereinlassen'),
              ),
              OutlinedButton(
                key: Key('ask-decline-$id'),
                onPressed: () => answer(false),
                child: const Text('Ablehnen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
