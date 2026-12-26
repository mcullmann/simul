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
  options: [closedBoard, sealedBoard],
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
    await openPage<bool>(context, _JoinPage(board: board)) ?? false;

const _noCarer =
    'Diese Gruppe hat keinen Träger. Niemand mit Ausbildung liest mit, und bei '
    'Streit oder in einer Krise ist niemand zuständig. Das passt für Leute, die '
    'sich kennen.';

/// Zeigt vor dem Beitritt, worauf man sich einlässt.
class _JoinPage extends StatelessWidget {
  const _JoinPage({required this.board});

  final PluginBoard board;

  @override
  Widget build(BuildContext context) => FormPage(
    title: board.name,
    action: 'Beitreten',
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
      const _Rules(),
      const Notice(
        icon: Icons.badge_outlined,
        text:
            'Du schreibst unter einem Namen, den du gleich wählst. Deine '
            'Matrix-ID können die anderen Mitglieder trotzdem herausfinden.',
      ),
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
        _carried && _findable ? BoardAccess.onRequest : BoardAccess.closed,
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
          hint: 'Leben mit Rheuma',
          helper: 'Der Server kann den Namen lesen.',
          maxLength: 60,
          onChanged: (_) => setState(() {}),
        ),
        FormText(
          controller: _about,
          label: 'Für wen ist sie?',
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
            const _Rules(),
            const SizedBox(height: 16),
            const Notice(
              text:
                  'Wer neu dazukommt, liest nur, was danach geschrieben wird. '
                  'Nach 90 Tagen zeigt Simul Beiträge nicht mehr an, auf dem '
                  'Server bleiben sie verschlüsselt, bis du sie entfernst.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('group-remove-mine'),
                onPressed: () => _removeMine(context),
                child: const Text('Alles von mir entfernen'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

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
            report.reason.isEmpty ? 'Ohne Begründung' : report.reason,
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
