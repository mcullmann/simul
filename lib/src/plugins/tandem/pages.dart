import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'profile.dart';
import 'session.dart';
import 'store.dart';

const tandemBoards = BoardWords(
  one: 'Treffpunkt',
  many: 'Treffpunkte',
  newOne: 'Treffpunkt eröffnen',
  icon: Icons.translate,
  headline: 'Deine Sprache gegen meine',
  intro:
      'Du hilfst jemandem bei deiner Sprache, und er hilft dir bei seiner. An '
      'einem Treffpunkt stehen die Profile. Er kann für eine Stadt, eine '
      'Hochschule oder zwei Sprachen da sein.',
  searchLabel: 'Stadt oder Sprache',
  nameHint: 'Deutsch und Türkisch',
  options: [sealedBoard, closedBoard],
);

Widget _start(TandemStore store) =>
    BoardsView(store: store, words: tandemBoards, isStart: true);

/// „Türkisch B1“.
String showLevel(MapEntry<String, Level> entry) =>
    '${languages[entry.key]} ${entry.value == Level.native ? '(Muttersprache)' : entry.value.label}';

class PeoplePage extends StatelessWidget {
  PeoplePage({super.key, required PluginHost host})
    : store = TandemStore.of(host);

  final TandemStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: _start(store),
    builder: (context) {
      final skin = context.skin;
      final matches = store.matches;
      final mutual = [
        for (final match in matches)
          if (match.$2.isMutual) match,
      ];
      final oneWay = [
        for (final match in matches)
          if (!match.$2.isMutual) match,
      ];
      return PageList(
        children: [
          BoardBar(store: store, words: tandemBoards),
          if (store.profile == null) ...[
            const Heading('Womit fangen wir an?'),
            Text(
              'Sag, welche Sprache du gut kannst und welche du lernst. Dann '
              'zeigt dir Simul, mit wem es in beide Richtungen passt.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('tandem-begin'),
              onPressed: () =>
                  openPage<bool>(context, EditProfile(store: store)),
              child: const Text('Profil anlegen'),
            ),
          ] else ...[
            if (store.paused)
              Notice(
                icon: Icons.pause_circle_outline,
                text: 'Dein Profil ist gerade nicht zu sehen.',
                actions: [
                  TextButton(
                    onPressed: () =>
                        attempt(context, () => store.setPaused(false)),
                    child: const Text('Wieder zeigen'),
                  ),
                ],
              ),
            if (mutual.isNotEmpty) const Heading('Passt in beide Richtungen'),
            for (final (person, match) in mutual)
              PersonTile(store: store, person: person, match: match),
            if (mutual.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: store.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : const EmptyHint(
                        icon: Icons.translate,
                        text: 'Noch niemand, der in beide Richtungen passt',
                      ),
              ),
            if (oneWay.isNotEmpty)
              const Heading(
                'Passt in eine Richtung',
                hint: 'Einer von euch hilft, der andere lernt.',
              ),
            for (final (person, match) in oneWay)
              PersonTile(store: store, person: person, match: match),
          ],
        ],
      );
    },
  );
}

class PersonTile extends StatelessWidget {
  const PersonTile({
    super.key,
    required this.store,
    required this.person,
    required this.match,
  });

  final TandemStore store;
  final Entry<Profile> person;
  final Match match;

  Future<void> _write(BuildContext context) async {
    final text = await askText(
      context,
      title: '${shortName(person.sender)} schreiben',
      action: 'Senden',
      label: 'Ein paar Worte',
      hint: 'Woran du gerade arbeitest und wann du Zeit hast',
      maxLength: 1000,
      lines: 6,
      required: false,
    );
    if (text == null || !context.mounted) return;
    await attempt(context, () async {
      store.host.openChat(await store.write(person, match, text));
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final profile = person.value;
    final chat = store.chatWith(person.sender.id);
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: skin.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: skin.text, height: 1.35)),
          ),
        ],
      ),
    );
    return Panel(
      key: Key('person-${person.sender.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(person.sender),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shortName(person.sender),
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Facts([profile.speaks.entries.map(showLevel).join(', ')]),
                  ],
                ),
              ),
              CardMenu(
                host: store.host,
                card: person.card,
                moderates: store.moderates(person.boardId),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (match.iLearn.isNotEmpty)
            line(
              Icons.south_west,
              'Hilft dir bei ${Profile.names(match.iLearn)}',
            ),
          if (match.theyLearn.isNotEmpty)
            line(
              Icons.north_east,
              'Lernt ${match.theyLearn.map((code) => '${languages[code]} (${profile.learns[code]!.label})').join(', ')} von dir',
            ),
          line(
            Icons.schedule,
            [
              match.ways.map((way) => way.label).join(', '),
              match.slots.isEmpty
                  ? 'keine gemeinsame Zeit angegeben'
                  : match.slots.map((slot) => slot.label).join(', '),
            ].join(' · '),
          ),
          if (match.goals.isNotEmpty)
            line(
              Icons.flag_outlined,
              'Beide: ${match.goals.map((goal) => goal.label).join(', ')}',
            ),
          if (profile.about.isNotEmpty) ...[
            const SizedBox(height: 10),
            EmojiText(
              profile.about,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
          ],
          const SizedBox(height: 12),
          if (chat != null)
            OutlinedButton(
              onPressed: () => store.host.openChat(chat.id),
              child: const Text('Zum Gespräch'),
            )
          else
            FilledButton(
              key: Key('write-${person.sender.id}'),
              onPressed: () => _write(context),
              child: const Text('Zusammen üben'),
            ),
        ],
      ),
    );
  }
}

/// Das eigene Profil, wie andere es sehen.
class MePage extends StatelessWidget {
  MePage({super.key, required PluginHost host}) : store = TandemStore.of(host);

  final TandemStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final me = store.profile;
      if (me == null) {
        return Center(
          child: EmptyHint(
            icon: Icons.badge_outlined,
            text: 'Du hast noch kein Profil',
            action: 'Anlegen',
            onAction: () => openPage<bool>(context, EditProfile(store: store)),
          ),
        );
      }
      Widget row(String label, String value) => value.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(label, style: TextStyle(color: skin.textMuted)),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: TextStyle(color: skin.text, height: 1.35),
                    ),
                  ),
                ],
              ),
            );
      return PageList(
        children: [
          Heading(
            'Dein Profil',
            hint: store.paused
                ? 'Gerade nicht zu sehen'
                : 'Zu sehen bis ${showDay(me.until)}',
          ),
          row('Kann', me.speaks.entries.map(showLevel).join('\n')),
          row('Lernt', me.learns.entries.map(showLevel).join('\n')),
          row('Ziel', me.goals.map((goal) => goal.label).join(', ')),
          row('Wie', me.ways.map((way) => way.label).join(', ')),
          row('Wann', me.slots.map((slot) => slot.label).join('\n')),
          row('Ort', me.place == null ? '' : showPlace(me.place!)),
          row('Über dich', me.about),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('tandem-edit'),
            onPressed: () => openPage<bool>(context, EditProfile(store: store)),
            child: const Text('Bearbeiten'),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('tandem-visible'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Profil zeigen'),
            subtitle: const Text('Aus entfernt es von allen Treffpunkten'),
            value: !store.paused,
            onChanged: (value) =>
                attempt(context, () => store.setPaused(!value)),
          ),
          TextButton(
            onPressed: () async {
              final sure = await confirm(
                context,
                title: 'Profil löschen?',
                text: 'Gespräche und deine Wörter bleiben.',
                action: 'Löschen',
              );
              if (sure && context.mounted) {
                await attempt(context, store.deleteProfile);
              }
            },
            child: const Text('Profil löschen'),
          ),
        ],
      );
    },
  );
}

class EditProfile extends StatefulWidget {
  const EditProfile({super.key, required this.store});

  final TandemStore store;

  @override
  State<EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<EditProfile> {
  late Profile _me =
      widget.store.profile ??
      Profile(
        speaks: const {'de': Level.native},
        ways: const {Way.text, Way.call},
        until: widget.store.now,
      );
  late final _about = TextEditingController(text: _me.about);

  @override
  void dispose() {
    _about.dispose();
    super.dispose();
  }

  Set<T> _toggle<T>(Set<T> all, T value) =>
      all.contains(value) ? ({...all}..remove(value)) : {...all, value};

  Widget _languages(
    String key,
    Map<String, Level> all,
    Iterable<Level> levels,
    Level initial,
    ValueChanged<Map<String, Level>> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final MapEntry(key: code, value: level) in all.entries)
        Row(
          children: [
            Expanded(child: Text(languages[code]!)),
            DropdownButton<Level>(
              key: Key('$key-level-$code'),
              value: level,
              underline: const SizedBox.shrink(),
              items: [
                for (final option in {...levels, level})
                  DropdownMenuItem(
                    value: option,
                    child: Text(
                      option == Level.native
                          ? option.label
                          : '${option.label}, ${option.hint}',
                    ),
                  ),
              ],
              onChanged: (value) => onChanged({...all, code: value!}),
            ),
            IconButton(
              tooltip: '${languages[code]} entfernen',
              onPressed: () => onChanged({...all}..remove(code)),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      TextButton.icon(
        key: Key('$key-add'),
        onPressed: () async {
          final code = await showDialog<String>(
            context: context,
            builder: (_) => _LanguageDialog(without: all.keys.toSet()),
          );
          if (code != null) onChanged({...all, code: initial});
        },
        icon: const Icon(Icons.add),
        label: const Text('Sprache hinzufügen'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Dein Profil',
    action: 'Zeigen',
    missing: _me.missing,
    onSave: (context) async {
      final about = _about.text.trim();
      if (!await checkPersonal(context, about) || !context.mounted) {
        return false;
      }
      return attempt(
        context,
        () => widget.store.saveProfile(_me.copyWith(about: about)),
      );
    },
    children: [
      const Heading('Das kann ich gut'),
      _languages(
        'speaks',
        _me.speaks,
        const [Level.b2, Level.c1, Level.c2, Level.native],
        Level.native,
        (value) => setState(() => _me = _me.copyWith(speaks: value)),
      ),
      const Heading('Das lerne ich'),
      _languages(
        'learns',
        _me.learns,
        const [Level.a1, Level.a2, Level.b1, Level.b2, Level.c1],
        Level.a2,
        (value) => setState(() => _me = _me.copyWith(learns: value)),
      ),
      const Heading('Woran möchtest du arbeiten?'),
      Choices(
        values: Goal.values,
        selected: _me.goals.contains,
        label: (goal) => goal.label,
        onTap: (goal) =>
            setState(() => _me = _me.copyWith(goals: _toggle(_me.goals, goal))),
      ),
      const Heading('Wie?'),
      Choices(
        values: Way.values,
        selected: _me.ways.contains,
        label: (way) => way.label,
        icon: (way) => way.icon,
        keyOf: (way) => Key('tandem-way-${way.name}'),
        onTap: (way) =>
            setState(() => _me = _me.copyWith(ways: _toggle(_me.ways, way))),
      ),
      if (_me.ways.contains(Way.meet)) ...[
        const SizedBox(height: 12),
        PlaceField(
          host: widget.store.host,
          value: _me.place,
          onChanged: (place) =>
              setState(() => _me = _me.copyWith(place: () => place)),
        ),
      ],
      const Heading('Wann?'),
      Choices(
        values: Slot.values,
        selected: _me.slots.contains,
        label: (slot) => slot.label,
        onTap: (slot) =>
            setState(() => _me = _me.copyWith(slots: _toggle(_me.slots, slot))),
      ),
      FormText(
        controller: _about,
        label: 'Über dich',
        hint: 'Worüber du gern redest',
        maxLength: Profile.maxAbout,
        lines: 6,
      ),
      const SizedBox(height: 8),
      const Notice(
        text:
            'Das Tandem ist keine Partnersuche. Deshalb gibt es hier weder '
            'Bild noch Alter noch Geschlecht. Wer das missversteht, lässt sich '
            'melden und blockieren.',
      ),
    ],
  );
}

class _LanguageDialog extends StatefulWidget {
  const _LanguageDialog({required this.without});

  final Set<String> without;

  @override
  State<_LanguageDialog> createState() => _LanguageDialogState();
}

class _LanguageDialogState extends State<_LanguageDialog> {
  String _words = '';

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final MapEntry(key: code, value: name) in languages.entries)
        if (!widget.without.contains(code) &&
            name.toLowerCase().contains(_words.toLowerCase()))
          (code, name),
    ];
    return AlertDialog(
      title: const Text('Sprache'),
      content: SizedBox(
        width: 360,
        height: 420,
        child: Column(
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('language-search'),
              autofocus: true,
              onChanged: (words) => setState(() => _words = words.trim()),
              decoration: const InputDecoration(
                labelText: 'Suchen',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final (code, name) in found)
                    ListTile(
                      key: Key('language-$code'),
                      title: Text(name),
                      onTap: () => Navigator.pop(context, code),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gemerkte Wörter und das Wiederholen. Ist alles durch, ist Schluss.
class WordsPage extends StatefulWidget {
  const WordsPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends State<WordsPage> {
  late final _store = TandemStore.of(widget.host);
  bool _open = false;

  Future<void> _answer(Word word, bool knew) async {
    setState(() => _open = false);
    await attempt(context, () => _store.answer(word, knew: knew));
  }

  Future<void> _add() async {
    final made = await askWord(context);
    if (made == null || !mounted) return;
    await attempt(context, () => _store.learn(made.$1, made.$2));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final skin = context.skin;
      final due = _store.due;
      final word = due.firstOrNull;
      return WithAction(
        actionKey: const Key('word-new'),
        label: 'Wort',
        icon: Icons.add,
        onPressed: _add,
        child: PageList(
          children: [
            if (word != null) ...[
              Heading(
                due.length == 1
                    ? '1 Wort zum Wiederholen'
                    : '${due.length} Wörter zum Wiederholen',
              ),
              Panel(
                key: const Key('word-card'),
                onTap: _open ? null : () => setState(() => _open = true),
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Text(
                      word.word,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _open ? word.meaning : 'Antippen zum Aufdecken',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _open ? skin.text : skin.textMuted,
                        fontSize: _open ? 18 : 14,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_open)
                      Wrap(
                        spacing: 10,
                        children: [
                          OutlinedButton(
                            key: const Key('word-unknown'),
                            onPressed: () => _answer(word, false),
                            child: const Text('Noch nicht'),
                          ),
                          FilledButton(
                            key: const Key('word-known'),
                            onPressed: () => _answer(word, true),
                            child: const Text('Gewusst'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ] else if (_store.words.isNotEmpty)
              const Notice(
                icon: Icons.check_circle_outline,
                text: 'Für heute ist alles wiederholt.',
              ),
            if (_store.words.isNotEmpty)
              Heading(
                'Alle Wörter',
                trailing: IconButton(
                  tooltip: 'Alle kopieren',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: [
                          for (final word in _store.words)
                            '${word.word}\t${word.meaning}',
                        ].join('\n'),
                      ),
                    );
                    if (context.mounted) showNote(context, 'Kopiert');
                  },
                  icon: const Icon(Icons.copy_outlined),
                ),
              ),
            for (final word in _store.words)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(word.word),
                subtitle: Text(word.meaning),
                trailing: IconButton(
                  tooltip: 'Entfernen',
                  onPressed: () => attempt(context, () => _store.forget(word)),
                  icon: const Icon(Icons.close),
                ),
              ),
            if (_store.words.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.style_outlined,
                  text: 'Hier landen Wörter aus deinen Gesprächen',
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Fragt nach einem Wort und seiner Bedeutung.
Future<(String, String)?> askWord(BuildContext context) =>
    showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PairDialog(
        title: 'Wort',
        labels: ('Wort oder Wendung', 'Bedeutung'),
        action: 'Speichern',
      ),
    );

/// Fragt nach einem Satz und seiner besseren Fassung.
Future<(String, String)?> askFix(BuildContext context) =>
    showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PairDialog(
        title: 'Satz verbessern',
        labels: ('So stand es da', 'So ist es besser'),
        action: 'Senden',
        copies: true,
      ),
    );

class _PairDialog extends StatefulWidget {
  const _PairDialog({
    required this.title,
    required this.labels,
    required this.action,
    this.copies = false,
  });

  final String title;
  final (String, String) labels;
  final String action;

  /// Übernimmt das erste Feld ins zweite, solange das unberührt ist.
  final bool copies;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  bool _touched = false;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (first, second) = (_first.text.trim(), _second.text.trim());
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FormText(
                key: const Key('pair-first'),
                controller: _first,
                label: widget.labels.$1,
                maxLength: 400,
                lines: 4,
                onChanged: (text) => setState(() {
                  if (widget.copies && !_touched) _second.text = text;
                }),
              ),
              FormText(
                key: const Key('pair-second'),
                controller: _second,
                label: widget.labels.$2,
                maxLength: 400,
                lines: 4,
                onChanged: (_) => setState(() => _touched = true),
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
          key: const Key('pair-ok'),
          onPressed: first.isEmpty || second.isEmpty || first == second
              ? null
              : () => Navigator.pop(context, (first, second)),
          child: Text(widget.action),
        ),
      ],
    );
  }
}
