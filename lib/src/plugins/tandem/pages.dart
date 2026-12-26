import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'profile.dart';
import 'parts.dart';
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

/// Was gerade nicht so ist, wie es aussehen könnte: verborgen, abgelaufen, noch
/// unterwegs.
class ProfileState extends StatelessWidget {
  const ProfileState({super.key, required this.store});

  final TandemStore store;

  @override
  Widget build(BuildContext context) {
    final me = store.profile;
    if (!store.loaded) {
      return const Notice(
        text:
            'Deine Daten lassen sich gerade nicht lesen. Simul versucht es '
            'weiter, bis dahin wird nichts geändert.',
      );
    }
    if (store.isLeaving) {
      return const Notice(
        key: Key('tandem-leaving'),
        icon: Icons.schedule,
        text:
            'Dein Profil wird noch entfernt. Bis dahin können andere es '
            'vielleicht noch sehen. Simul versucht es von selbst weiter.',
      );
    }
    if (store.elsewhere case final other?) {
      return Notice(
        key: const Key('tandem-elsewhere'),
        icon: Icons.devices_outlined,
        text:
            'Dein Profil ist zu sehen. Ein anderes Gerät von dir hat es '
            'eingestellt.',
        actions: [
          TextButton(
            key: const Key('tandem-withdraw'),
            onPressed: () => attempt(context, store.withdraw),
            child: const Text('Überall entfernen'),
          ),
          TextButton(
            key: const Key('tandem-adopt'),
            onPressed: () => attempt(context, () => store.saveProfile(other)),
            child: const Text('Hier übernehmen'),
          ),
        ],
      );
    }
    if (me == null) return const SizedBox.shrink();
    final edit = TextButton(
      key: const Key('tandem-confirm'),
      onPressed: () => openPage<bool>(context, EditProfile(store: store)),
      child: const Text('Profil öffnen'),
    );
    if (!me.adult) {
      return Notice(
        text:
            'Dein Profil ist nicht zu sehen. Bestätige zuerst, dass du '
            'volljährig bist.',
        actions: [edit],
      );
    }
    if (me.missing case final missing?) {
      return Notice(text: missing, actions: [edit]);
    }
    if (store.paused) {
      return Notice(
        icon: Icons.pause_circle_outline,
        text: 'Dein Profil ist gerade nicht zu sehen.',
        actions: [_show(context, 'Wieder zeigen')],
      );
    }
    if (store.isExpired) {
      return Notice(
        icon: Icons.event_busy_outlined,
        text:
            'Dein Profil ist abgelaufen und nicht mehr zu sehen. So bleiben '
            'nur Leute stehen, die noch suchen.',
        actions: [_show(context, 'Wieder zeigen')],
      );
    }
    if (store.isArriving) {
      return const Notice(
        icon: Icons.schedule,
        text:
            'Dein Profil ist noch nicht überall angekommen. Simul versucht es '
            'von selbst weiter.',
      );
    }
    if (store.isMissing) {
      return Notice(
        key: const Key('tandem-missing'),
        icon: Icons.devices_outlined,
        text:
            'Dein Profil steht auf keinem Treffpunkt mehr. Vielleicht hast du '
            'es auf einem anderen Gerät entfernt.',
        actions: [_show(context, 'Wieder zeigen')],
      );
    }
    if (me.until.difference(store.now) < const Duration(days: 7)) {
      return Notice(
        icon: Icons.event_outlined,
        text: 'Dein Profil ist noch bis ${showDay(me.until)} zu sehen.',
        actions: [_show(context, 'Verlängern')],
      );
    }
    return const SizedBox.shrink();
  }

  Widget _show(BuildContext context, String label) => TextButton(
    key: const Key('tandem-show'),
    onPressed: () => attempt(context, () => store.setPaused(false)),
    child: Text(label),
  );
}

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.host});

  final PluginHost host;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  late final _store = TandemStore.of(widget.host);
  Narrowing _only = const Narrowing();

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: _store,
    start: _start(_store),
    builder: (context) {
      final all = _store.matches;
      final shown = [
        for (final match in all)
          if (_only.fits(match.$2)) match,
      ];
      return PageList(
        children: [
          BoardBar(store: _store, words: tandemBoards),
          ProfileState(store: _store),
          if (_store.loaded && _store.profile == null) ...[
            const Heading('Womit fangen wir an?'),
            Text(
              'Sag, welche Sprache du gut kannst und welche du lernst. Dann '
              'zeigt dir Simul, mit wem es in beide Richtungen passt.',
              style: TextStyle(color: context.skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('tandem-begin'),
              onPressed: () =>
                  openPage<bool>(context, EditProfile(store: _store)),
              child: const Text('Profil anlegen'),
            ),
          ] else if (_store.profile != null) ...[
            if (all.length > 1 || !_only.isEmpty) _filters(all),
            ..._people(shown, all.isNotEmpty),
          ],
        ],
      );
    },
  );

  Widget _filters(List<(Entry<Profile>, Match)> all) {
    // Nur was die Liste auch unterscheidet.
    bool splits(bool Function(Match match) has) {
      final hits = all.where((m) => has(m.$2)).length;
      return hits > 0 && hits < all.length;
    }

    final codes = {
      ..._only.languages,
      for (final code in languages.keys)
        if (splits(
          (m) => m.iLearn.contains(code) || m.theyLearn.contains(code),
        ))
          code,
    };
    final ways = {
      ..._only.ways,
      for (final way in Way.values)
        if (splits((m) => m.ways.contains(way))) way,
    };
    final times = _only.sharedTime || splits((m) => m.slots.isNotEmpty);
    if (codes.isEmpty && ways.isEmpty && !times) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Choices<Object>(
        values: [
          ...codes,
          for (final way in Way.values)
            if (ways.contains(way)) way,
          if (times) 'time',
        ],
        selected: (value) => switch (value) {
          final Way way => _only.ways.contains(way),
          'time' => _only.sharedTime,
          _ => _only.languages.contains(value),
        },
        label: (value) => switch (value) {
          final Way way => way.label,
          'time' => 'Gemeinsame Zeit',
          _ => languages[value]!,
        },
        keyOf: (value) => Key('only-${value is Way ? value.name : value}'),
        onTap: (value) => setState(
          () => _only = switch (value) {
            final Way way => _only.withWay(way),
            'time' => _only.withTime(),
            _ => _only.withLanguage(value as String),
          },
        ),
      ),
    );
  }

  List<Widget> _people(List<(Entry<Profile>, Match)> shown, bool hasOthers) {
    final mutual = shown.where((m) => m.$2.isMutual).toList();
    final oneWay = shown.where((m) => !m.$2.isMutual).toList();
    return [
      if (mutual.isNotEmpty) const Heading('Passt in beide Richtungen'),
      for (final (person, match) in mutual)
        PersonTile(store: _store, person: person, match: match),
      if (mutual.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: _store.isLoading
              ? const Center(child: CircularProgressIndicator())
              : shown.isEmpty && hasOthers
              ? EmptyHint(
                  icon: Icons.filter_alt_off_outlined,
                  text: 'Mit dieser Auswahl passt niemand',
                  action: 'Alle zeigen',
                  onAction: () => setState(() => _only = const Narrowing()),
                )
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
        PersonTile(store: _store, person: person, match: match),
    ];
  }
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
      label: 'Ein paar Worte (freiwillig)',
      hint: 'Woran du gerade arbeitest und wann du Zeit hast',
      note:
          'Das Tandem ist keine Partnersuche. Wird jemand zudringlich oder '
          'will Geld, melde und blockiere die Person im Menü ihres Profils.',
      maxLength: 1000,
      lines: 6,
      required: false,
    );
    if (text == null || !context.mounted) return;
    await attempt(context, () async {
      store.host.openChat(await store.write(person, match, text.trim()));
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final profile = person.value;
    final name = shortName(person.sender);
    final chat = store.chatWith(person.sender.id);
    // Was wohin geht, ist das Wichtigste an der Karte.
    Widget way(String languages, String to, Key key) => Text.rich(
      key: key,
      TextSpan(
        children: [
          TextSpan(
            text: languages,
            style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
          ),
          TextSpan(
            text: ' für $to',
            style: TextStyle(color: skin.textMuted),
          ),
        ],
      ),
      style: const TextStyle(fontSize: 16, height: 1.4),
    );
    final facts = [
      if (match.shift == null)
        'Zeitzone unbekannt'
      else ...[
        if (match.slots.isEmpty) 'Keine gemeinsame Zeit angegeben',
        ?showShift(match.shift!),
      ],
      if (match.ways.contains(Way.meet) && profile.place != null)
        showPlace(profile.place!),
    ];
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
                child: Text(
                  name,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              CardMenu(
                host: store.host,
                onRemove: store.removeCard,
                card: person.card,
                moderates: store.moderates(person.boardId),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (match.iLearn.isNotEmpty)
            way(
              [
                for (final code in match.iLearn)
                  showLevel(MapEntry(code, profile.speaks[code]!)),
              ].join(', '),
              'dich',
              const Key('way-in'),
            ),
          if (match.theyLearn.isNotEmpty)
            way(
              [
                for (final code in match.theyLearn)
                  showLevel(MapEntry(code, profile.learns[code]!)),
              ].join(', '),
              name,
              const Key('way-out'),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final slot in match.slots)
                Tag(slot.label, icon: Icons.schedule),
              for (final way in match.ways) Tag(way.label, icon: way.icon),
              for (final goal in match.goals)
                Tag(goal.label, icon: Icons.flag_outlined),
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Facts([facts.join(' · ')]),
          ],
          if (profile.about.isNotEmpty) ...[
            const SizedBox(height: 10),
            Spoken(
              profile.about,
              maxLines: 5,
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
          ],
          const SizedBox(height: 12),
          if (chat != null)
            OutlinedButton(
              onPressed: () => store.host.openChat(chat.id),
              child: const Text('Zum Gespräch'),
            )
          else if (match.isMutual)
            FilledButton(
              key: Key('write-${person.sender.id}'),
              onPressed: () => _write(context),
              child: const Text('Zusammen üben'),
            )
          else
            OutlinedButton(
              key: Key('write-${person.sender.id}'),
              onPressed: () => _write(context),
              child: Text(
                match.iLearn.isEmpty ? 'Hilfe anbieten' : 'Um Hilfe bitten',
              ),
            ),
        ],
      ),
    );
  }
}

/// Das eigene Profil, wie andere es sehen, und der private Rückblick.
class MePage extends StatelessWidget {
  MePage({super.key, required PluginHost host}) : store = TandemStore.of(host);

  final TandemStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final me = store.profile;
      return PageList(
        children: [
          const SizedBox(height: 12),
          ProfileState(store: store),
          if (me == null) ...[
            if (store.loaded)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: EmptyHint(
                  icon: Icons.badge_outlined,
                  text: 'Du hast noch kein Profil',
                  action: 'Anlegen',
                  onAction: () =>
                      openPage<bool>(context, EditProfile(store: store)),
                ),
              ),
          ] else ...[
            Heading(
              'Dein Profil',
              hint: store.isShown && !store.isArriving && !store.isMissing
                  ? 'Zu sehen bis ${showDay(me.until)}'
                  : null,
            ),
            Panel(
              child: Details([
                ('Kann', me.speaks.entries.map(showLevel).join('\n')),
                ('Lernt', me.learns.entries.map(showLevel).join('\n')),
                ('Ziel', me.goals.map((goal) => goal.label).join(', ')),
                ('Wie', me.ways.map((way) => way.label).join(', ')),
                ('Wann', me.slots.map((slot) => slot.label).join('\n')),
                ('Ort', me.place == null ? null : showPlace(me.place!)),
                ('Über dich', me.about),
              ]),
            ),
            const SizedBox(height: 4),
            FilledButton(
              key: const Key('tandem-edit'),
              onPressed: () =>
                  openPage<bool>(context, EditProfile(store: store)),
              child: const Text('Bearbeiten'),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('tandem-visible'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Profil zeigen'),
              subtitle: const Text('Aus entfernt es von allen Treffpunkten'),
              value: store.isShown,
              onChanged: !me.adult
                  ? null
                  : (value) => attempt(context, () => store.setPaused(!value)),
            ),
            TextButton(
              key: const Key('tandem-delete'),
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
          if (store.log.isNotEmpty) ..._log(context),
        ],
      );
    },
  );

  List<Widget> _log(BuildContext context) {
    final since = store.now.subtract(const Duration(days: 30));
    final sum = <String, int>{};
    for (final practice in store.log) {
      if (practice.at.isBefore(since)) continue;
      practice.minutes.forEach(
        (code, minutes) => sum[code] = (sum[code] ?? 0) + minutes,
      );
    }
    return [
      Heading(
        'Rückblick',
        hint: [
          if (sum.isNotEmpty) 'In 30 Tagen: ${showSpent(sum)}.',
          'Nur auf diesem Gerät.',
        ].join(' '),
      ),
      for (final practice in store.log)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${showDay(practice.at)}: ${showSpent(practice.minutes)}',
          ),
          subtitle: practice.note.isEmpty ? null : Spoken(practice.note),
          trailing: IconButton(
            tooltip: 'Entfernen',
            onPressed: () =>
                attempt(context, () => store.forgetPractice(practice)),
            icon: const Icon(Icons.close),
          ),
        ),
    ];
  }
}

/// „15 Min. Türkisch, 10 Min. Deutsch“.
String showSpent(Map<String, int> minutes) => [
  for (final MapEntry(key: code, value: count) in minutes.entries)
    '$count Min. ${languages[code]}',
].join(', ');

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
        adult: false,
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
        LayoutBuilder(
          builder: (context, box) {
            final name = Text(
              languages[code]!,
              style: TextStyle(color: context.skin.text),
            );
            final pick = DropdownButton<Level>(
              key: Key('$key-level-$code'),
              isExpanded: true,
              value: level,
              underline: const SizedBox.shrink(),
              items: [
                for (final option in {...levels, level})
                  DropdownMenuItem(
                    value: option,
                    child: Text(
                      overflow: TextOverflow.ellipsis,
                      option == Level.native
                          ? option.label
                          : '${option.label}, ${option.hint}',
                    ),
                  ),
              ],
              onChanged: (value) => onChanged({...all, code: value!}),
            );
            // Bei großer Schrift passt nur eins in die Zeile.
            final narrow =
                MediaQuery.textScalerOf(context).scale(box.maxWidth) >
                    box.maxWidth * 1.4 ||
                box.maxWidth < 320;
            return Row(
              children: [
                Expanded(
                  child: narrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: name,
                            ),
                            pick,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: name),
                            Expanded(flex: 2, child: pick),
                          ],
                        ),
                ),
                IconButton(
                  tooltip: '${languages[code]} entfernen',
                  onPressed: () => onChanged({...all}..remove(code)),
                  icon: const Icon(Icons.close),
                ),
              ],
            );
          },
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
      const SizedBox(height: 8),
      ExpansionTile(
        key: const Key('tandem-more'),
        title: const Text('Mehr angeben'),
        subtitle: const Text('Zeiten, Ziele und ein paar Worte'),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        maintainState: true,
        initiallyExpanded:
            _me.slots.isNotEmpty || _me.goals.isNotEmpty || _me.about != '',
        children: [
          const Heading(
            'Wann?',
            hint:
                'Nach deiner Uhr. Damit die Zeiten auch über Zeitzonen passen, '
                'steht im Profil dein Abstand zur Weltzeit.',
          ),
          for (final weekend in const [false, true]) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                weekend ? 'Wochenende' : 'Werktags',
                style: TextStyle(color: context.skin.textMuted),
              ),
            ),
            Choices(
              values: Slot.values.where((slot) => slot.weekend == weekend),
              selected: _me.slots.contains,
              label: (slot) => slot.label.split(' ').last,
              keyOf: (slot) => Key('slot-${slot.name}'),
              onTap: (slot) => setState(
                () => _me = _me.copyWith(slots: _toggle(_me.slots, slot)),
              ),
            ),
          ],
          const Heading('Woran möchtest du arbeiten?'),
          Choices(
            values: Goal.values,
            selected: _me.goals.contains,
            label: (goal) => goal.label,
            onTap: (goal) => setState(
              () => _me = _me.copyWith(goals: _toggle(_me.goals, goal)),
            ),
          ),
          FormText(
            controller: _about,
            label: 'Über dich',
            hint: 'Worüber du gern redest',
            maxLength: Profile.maxAbout,
            lines: 6,
          ),
        ],
      ),
      const SizedBox(height: 8),
      CheckboxListTile(
        key: const Key('tandem-adult'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Ich bin mindestens 18 Jahre alt'),
        subtitle: const Text(
          'Hier schreiben sich Fremde. Simul kann die Angabe nicht prüfen.',
        ),
        value: _me.adult,
        onChanged: (value) => setState(() => _me = _me.copyWith(adult: value!)),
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
      for (final code in languages.keys)
        if (!widget.without.contains(code) && isNamed(code, _words)) code,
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
                  for (final code in found)
                    ListTile(
                      key: Key('language-$code'),
                      title: Text(fullName(code)),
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
