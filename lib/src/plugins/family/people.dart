import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';

const personKind = 'person';

/// Farben für Personen. Alle sind auf hellem und dunklem Grund zu erkennen und
/// auch bei Farbschwäche möglichst verschieden hell.
const personColors = [
  Color(0xFF3D7DCA),
  Color(0xFFC2703D),
  Color(0xFF3F9C6B),
  Color(0xFFB0569B),
  Color(0xFF8F8A2B),
  Color(0xFF7A6BD1),
  Color(0xFFC95468),
  Color(0xFF3A9AA5),
];

/// Was über jemanden hinterlegt ist: eine Person ohne Konto, etwa ein Kind, oder
/// die gewählte Farbe eines Mitglieds. Mit Name und Matrix-ID ist es eine Person,
/// die inzwischen ein Konto hat.
class Person {
  const Person({required this.name, this.tint, this.user = ''});

  static const maxName = 40;

  final String name;

  /// Stelle in [personColors].
  final int? tint;

  /// Matrix-ID, wenn es um ein Mitglied geht.
  final String user;

  static Person? of(PluginCard card) {
    final data = card.data;
    final (name, user) = (data.text('name', maxName), data.text('user', 255));
    if (name.isEmpty && user.isEmpty) return null;
    return Person(
      name: name,
      tint: data.whole('tint', max: personColors.length - 1),
      user: user,
    );
  }

  Map<String, dynamic> toData() => {
    if (name.isNotEmpty) 'name': name,
    if (tint != null) 'tint': tint,
    if (user.isNotEmpty) 'user': user,
  };
}

/// Jemand aus der Familie, mit oder ohne Konto.
class Kin {
  const Kin({
    required this.id,
    required this.name,
    required this.tint,
    this.isOwn = false,
    this.member,
    this.card,
  });

  /// Kennung einer Person ohne Konto. Eine Matrix-ID beginnt immer mit `@`.
  static String idOf(String key) => 'p-$key';

  final String id;
  final String name;
  final int tint;
  final bool isOwn;

  /// `null`: ohne Konto.
  final PluginUser? member;

  /// Was über die Person hinterlegt ist.
  final Shared<Person>? card;

  Color get color => personColors[tint];

  /// „Du“ beim eigenen Konto.
  String get label => isOwn ? 'Du' : name;
}

/// Anfangsbuchstabe in der Farbe der Person.
class KinMark extends StatelessWidget {
  const KinMark(this.kin, {super.key, this.size = 24});

  final Kin kin;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: kin.label,
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: kin.color, shape: BoxShape.circle),
      child: Text(
        kin.name.isEmpty ? '?' : kin.name.characters.first.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .5,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Auswahl einer oder mehrerer Personen.
class KinChoices extends StatelessWidget {
  const KinChoices({
    super.key,
    required this.store,
    required this.selected,
    required this.onTap,
    this.keyName = 'who',
  });

  final FamilyStore store;
  final bool Function(String id) selected;
  final ValueChanged<String> onTap;
  final String keyName;

  @override
  Widget build(BuildContext context) => Choices(
    values: store.kin,
    selected: (kin) => selected(kin.id),
    label: (kin) => kin.label,
    keyOf: (kin) => Key('$keyName-${kin.id}'),
    onTap: (kin) => onTap(kin.id),
  );
}

/// Farben der Mitglieder und Personen ohne Konto.
class PeoplePage extends StatelessWidget {
  const PeoplePage({super.key, required this.store});

  final FamilyStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Personen und Farben')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => WithAction(
        actionKey: const Key('person-new'),
        label: 'Person hinzufügen',
        icon: Icons.person_add_outlined,
        onPressed: () => openSheet<void>(context, _PersonSheet(store)),
        child: PageList(
          children: [
            Text(
              'Wer kein eigenes Konto hat, etwa ein Kind, bekommt hier einen '
              'Namen. Dann lassen sich Termine und Aufgaben zuordnen.',
              style: TextStyle(color: context.skin.textMuted, height: 1.4),
            ),
            const SizedBox(height: 12),
            for (final kin in store.kin)
              ListTile(
                key: Key('person-${kin.id}'),
                contentPadding: EdgeInsets.zero,
                leading: KinMark(kin, size: 36),
                title: Text(kin.label),
                subtitle: kin.member == null ? const Text('Ohne Konto') : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    openSheet<void>(context, _PersonSheet(store, kin: kin)),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PersonSheet extends StatefulWidget {
  const _PersonSheet(this.store, {this.kin});

  final FamilyStore store;
  final Kin? kin;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  late final _name = TextEditingController(text: widget.kin?.name);
  late int _tint = widget.kin?.tint ?? widget.store.freeTint;
  String _user = '';

  bool get _hasAccount => widget.kin?.member != null;

  /// Andere Mitglieder, denen noch keine Person zugeordnet ist.
  List<Kin> get _free => [
    for (final kin in widget.store.kin)
      if (kin.member != null &&
          !kin.isOwn &&
          (kin.card?.value.name.isEmpty ?? true))
        kin,
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (await attempt(context, action) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_hasAccount)
        Heading(widget.kin!.label)
      else
        FormText(
          key: const Key('person-name'),
          controller: _name,
          label: 'Name',
          helper: 'Ein Vorname genügt.',
          maxLength: Person.maxName,
          onChanged: (_) => setState(() {}),
        ),
      if (widget.kin != null && !_hasAccount && _free.isNotEmpty) ...[
        const Heading(
          'Hat jetzt ein eigenes Konto?',
          hint: 'Termine und Aufgaben bleiben dabei erhalten.',
        ),
        Choices(
          values: _free,
          selected: (kin) => kin.id == _user,
          label: (kin) => kin.name,
          keyOf: (kin) => Key('link-${kin.id}'),
          onTap: (kin) => setState(() => _user = _user == kin.id ? '' : kin.id),
        ),
      ],
      const Heading('Farbe'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, color) in personColors.indexed)
            Semantics(
              button: true,
              selected: i == _tint,
              label: 'Farbe ${i + 1}',
              child: InkWell(
                key: Key('tint-$i'),
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _tint = i),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: i == _tint
                      ? const Icon(Icons.check, color: Colors.white)
                      : null,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 20),
      Row(
        spacing: 12,
        children: [
          if (widget.kin case Kin(member: null, :final card?))
            Expanded(
              child: OutlinedButton(
                key: const Key('person-drop'),
                onPressed: () => _run(() => widget.store.drop(card)),
                child: const Text('Entfernen'),
              ),
            ),
          Expanded(
            child: FilledButton(
              key: const Key('person-save'),
              onPressed: !_hasAccount && _name.text.trim().isEmpty
                  ? null
                  : () => _run(
                      () => widget.store.savePerson(
                        Person(
                          name: _hasAccount
                              ? widget.kin?.card?.value.name ?? ''
                              : _name.text.trim(),
                          tint: _tint,
                          user: widget.kin?.member?.id ?? _user,
                        ),
                        key: widget.kin?.card?.key,
                      ),
                    ),
              child: const Text('Speichern'),
            ),
          ),
        ],
      ),
    ],
  );
}
