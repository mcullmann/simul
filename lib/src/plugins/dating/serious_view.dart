import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'model.dart';
import 'person_view.dart';

/// Die ernste Suche: ein Mensch nach dem anderen, zum Lesen statt zum Wischen.
/// Danach lässt sich frei suchen, mit allen Filtern.
class SeriousView extends StatefulWidget {
  const SeriousView({super.key, required this.dating});

  final DatingController dating;

  @override
  State<SeriousView> createState() => _SeriousViewState();
}

class _SeriousViewState extends State<SeriousView> {
  final _scroll = ScrollController();
  bool _browse = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final dating = widget.dating;
    if (_browse) {
      return _Browse(
        dating: dating,
        onBack: () => setState(() => _browse = false),
      );
    }
    final (:people, :surprise, :total) = dating.today();
    if (people.isEmpty) {
      return _Done(
        dating: dating,
        hadAny: total > 0,
        onBrowse: () => setState(() => _browse = true),
      );
    }
    final person = people.first;
    final skin = context.skin;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Row(
                children: [
                  Text(
                    total == 1
                        ? 'Heute für dich'
                        : 'Heute für dich, '
                              '${total - people.length + 1} von $total',
                    style: TextStyle(color: skin.textMuted),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const Key('dating-browse'),
                    onPressed: () => setState(() => _browse = true),
                    child: const Text('Selbst suchen'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(person.id),
            controller: _scroll,
            child: PersonView(
              dating: dating,
              person: person,
              surprise: person.id == surprise,
              onReact: (about) async {
                if (await react(context, dating, person, about)) _top();
              },
              trailing: ReportButton(dating: dating, person: person),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: skin.divider)),
          ),
          padding: const EdgeInsets.all(12),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Row(
                  children: [
                    if (dating.lastPassed != null)
                      IconButton(
                        key: const Key('dating-undo'),
                        tooltip: 'Letzten zurückholen',
                        onPressed: () => dating.undoPass(Mode.serious),
                        icon: const Icon(Icons.undo),
                      ),
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('dating-pass'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: skin.text,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          side: BorderSide(color: skin.divider),
                        ),
                        onPressed: () {
                          dating.pass(Mode.serious, person);
                          _top();
                        },
                        child: const Text('Passt nicht'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const Key('dating-write'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        onPressed: () async {
                          if (await react(
                            context,
                            dating,
                            person,
                            const About(AboutKind.profile),
                          )) {
                            _top();
                          }
                        },
                        child: const Text('Anschreiben'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({
    required this.dating,
    required this.hadAny,
    required this.onBrowse,
  });

  final DatingController dating;
  final bool hadAny;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          children: [
            Text(
              hadAny ? 'Das war es für heute' : 'Gerade niemand Passendes',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              hadAny
                  ? 'Morgen gibt es neue Vorschläge.'
                  : 'Lockere deine Bedingungen, vergrößere den Umkreis oder '
                        'tritt weiteren Treffpunkten bei. Neue Mitglieder '
                        'erscheinen, sobald ihr Simul sich meldet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.skin.textMuted),
            ),
            const SizedBox(height: 24),
            if (dating.lastPassed != null)
              TextButton.icon(
                key: const Key('dating-undo'),
                onPressed: () => dating.undoPass(Mode.serious),
                icon: const Icon(Icons.undo),
                label: const Text('Letzten zurückholen'),
              ),
            FilledButton(
              key: const Key('dating-browse'),
              onPressed: onBrowse,
              child: const Text('Selbst suchen'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Alle, die infrage kommen, mit frei wählbaren Filtern.
class _Browse extends StatefulWidget {
  const _Browse({required this.dating, required this.onBack});

  final DatingController dating;
  final VoidCallback onBack;

  @override
  State<_Browse> createState() => _BrowseState();
}

class _BrowseState extends State<_Browse> {
  final Map<String, String> _facts = {};
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  bool _matches(Person person) {
    final p = person.profile;
    final word = _word.text.trim().toLowerCase();
    return _facts.entries.every((f) => p.facts[f.key] == f.value) &&
        (word.isEmpty ||
            [
              p.about,
              ...p.intents,
              ...p.prompts.values,
              for (final i in p.interests) '${i.name} ${i.note}',
            ].any((t) => t.toLowerCase().contains(word)));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final dating = widget.dating;
    final people = dating.everyone(Mode.serious).where(_matches).toList();
    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - 1040) / 2).clamp(16.0, double.infinity);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Zu den Vorschlägen'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('dating-browse-word'),
                      controller: _word,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'In Profilen suchen',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final fact in factsOf(Mode.serious))
                          _FactFilter(
                            fact: fact,
                            value: _facts[fact.id],
                            onChanged: (value) => setState(() {
                              value == null
                                  ? _facts.remove(fact.id)
                                  : _facts[fact.id] = value;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '${people.length} '
                      '${people.length == 1 ? 'Person' : 'Personen'}. '
                      'Gezeigt wird nur, wer auch dich sehen möchte.',
                      style: TextStyle(color: skin.textMuted),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 24),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 270,
                  childAspectRatio: 0.72,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                ),
                itemCount: people.length,
                itemBuilder: (context, i) =>
                    _Cover(dating: dating, person: people[i]),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FactFilter extends StatelessWidget {
  const _FactFilter({
    required this.fact,
    required this.value,
    required this.onChanged,
  });

  final Fact fact;
  final String? value;
  final void Function(String? value) onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return PopupMenuButton<String>(
      tooltip: fact.label,
      onSelected: (v) => onChanged(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        const PopupMenuItem(value: '', child: Text('Egal')),
        for (final MapEntry(:key, :value) in fact.options.entries)
          PopupMenuItem(value: key, child: Text(value)),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
        decoration: BoxDecoration(
          color: value == null
              ? skin.surfaceRaised
              : skin.accent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(skin.controlRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              fact.options[value] ?? fact.label,
              style: TextStyle(color: value == null ? skin.text : skin.accent),
            ),
            const Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.dating, required this.person});

  final DatingController dating;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    return InkWell(
      key: Key('dating-person-${person.id}'),
      borderRadius: BorderRadius.circular(skin.cardRadius),
      onTap: () => openPage<void>(
        context,
        Mode.serious,
        PersonPage(dating: dating, person: person),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(skin.cardRadius),
              child: SizedBox.expand(
                child: ProfilePhoto(
                  host: dating.host,
                  person: person,
                  showHint: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          EmojiText(
            '${p.name}, ${p.age}',
            maxLines: 1,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            dating.isLiked(Mode.serious, person.id)
                ? 'Angeschrieben'
                : distanceLabel(person.fit.km),
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
