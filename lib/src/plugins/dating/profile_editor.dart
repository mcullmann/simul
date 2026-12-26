import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'matching.dart';
import 'model.dart';
import 'person_view.dart';

Future<void> editProfile(
  BuildContext context,
  DatingController dating,
  Mode mode,
) => openPage<void>(context, mode, ProfileEditor(dating: dating, mode: mode));

/// Alles, was sich angeben lässt, für eine Art der Suche. Nur Name, Alter und
/// Gegend sind überall nötig, der Rest ist freiwillig.
class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.dating, required this.mode});

  final DatingController dating;
  final Mode mode;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late Profile _p;
  late List<Uint8List> _photos;
  bool _photosChanged = false;
  bool _busy = false;
  late final _name = TextEditingController(text: _p.name);
  late final _about = TextEditingController(text: _p.about);
  late final _later = TextEditingController(text: _p.later);
  late final String _before;

  /// Beim ersten Mal geht es Schritt für Schritt, später steht alles
  /// untereinander.
  late final bool _isNew;
  int _step = 0;

  Mode get mode => widget.mode;

  @override
  void initState() {
    super.initState();
    _p = widget.dating.startingProfile(mode);
    _photos = [...widget.dating.photos(mode)];
    _isNew = !widget.dating.hasProfile(mode);
    _before = jsonEncode(_current.toJson());
  }

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    _later.dispose();
    super.dispose();
  }

  bool get _isChanged =>
      _photosChanged || jsonEncode(_current.toJson()) != _before;

  Future<void> _leave() async {
    if (_isNew && _step > 0) {
      setState(() => _step--);
      return;
    }
    final navigator = Navigator.of(context);
    if (!_isChanged) return navigator.pop();
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Änderungen behalten?'),
        actions: [
          TextButton(
            key: const Key('dating-discard'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Verwerfen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    choice ? await _save() : navigator.pop();
  }

  void _set(Profile profile) => setState(() => _p = profile);

  Profile get _current => _p.copyWith(
    name: _name.text,
    about: _about.text,
    later: _later.text.trim(),
    photoCount: _photos.length,
  );

  Future<void> _save() async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final done = await attempt(context, () async {
      var profile = _current;
      if (profile.effectiveRule != PhotoRule.open) {
        profile = profile.copyWith(
          veil: [for (final p in _photos) await veilOf(p)],
        );
      }
      await widget.dating.saveProfile(
        profile,
        photos: _photosChanged ? _photos : null,
      );
      return true;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (done ?? false) navigator.pop();
  }

  Future<void> _addPhotos() async {
    final picked = await attempt(context, widget.dating.host.pickImages);
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      _photos = [
        ..._photos,
        ...picked.map((p) => p.bytes),
      ].take(maxPhotos).toList();
      _photosChanged = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final missing = _current.missing;
    final sections = _sections();
    final isLast = !_isNew || _step == sections.length - 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Dein Profil: ${mode.label}'),
          bottom: !_isNew
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(
                    value: (_step + 1) / sections.length,
                    semanticsLabel:
                        'Schritt ${_step + 1} von '
                        '${sections.length}',
                    backgroundColor: context.skin.surfaceRaised,
                  ),
                ),
          actions: [
            if (!isLast)
              TextButton(
                key: const Key('dating-save-later'),
                onPressed: _busy ? null : _save,
                child: const Text('Später weiter'),
              ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) => ListView(
            key: _isNew
                ? Key('dating-step-$_step')
                : const Key('dating-editor'),
            padding: EdgeInsets.symmetric(
              horizontal: ((box.maxWidth - 680) / 2).clamp(12, double.infinity),
              vertical: 12,
            ),
            children: _isNew ? [sections[_step]] : sections,
          ),
        ),
        bottomNavigationBar: BottomActions(
          note: !isLast
              ? 'Schritt ${_step + 1} von ${sections.length}'
              : missing.isNotEmpty
              ? 'Es fehlt noch: ${missing.join(', ')}'
              : _p.isInvisible
              ? 'Bereit. Es geht nur an Leute, denen du schreibst.'
              : 'Bereit. Sichtbar wird es an deinen Treffpunkten.',
          primary: isLast
              ? FilledButton(
                  key: const Key('dating-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(_isNew ? 'Fertig' : 'Speichern'),
                )
              : FilledButton(
                  key: const Key('dating-next-step'),
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() => _step++);
                  },
                  child: const Text('Weiter'),
                ),
        ),
      ),
    );
  }

  List<Widget> _sections() {
    final love = mode != Mode.friends;
    return [
      _basics(love: love),
      if (mode == Mode.friends) _interestsPanel(),
      if (mode == Mode.tonight) _photosPanel(),
      _intentsPanel(),
      if (love) _limitsPanel(),
      _aboutPanel(),
      if (mode == Mode.serious) ...[_questionsPanel(), _factsPanel()],
      if (mode == Mode.serious) _interestsPanel(),
      if (mode != Mode.serious) _factsPanel(),
      if (mode != Mode.tonight) _timesPanel(),
      if (mode != Mode.tonight) _photosPanel(),
      _laterPanel(),
      if (mode != Mode.tonight) _visibilityPanel(),
    ];
  }

  Widget _basics({required bool love}) {
    final skin = context.skin;
    return Panel(
      title: 'Du',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('dating-name'),
            controller: _name,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Vorname oder Spitzname',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          _PlaceField(
            host: widget.dating.host,
            place: _p.place,
            onPicked: (place) => _set(
              _p.copyWith(
                area: Area.around(place.lat, place.lon),
                place: '${place.postcode} ${place.name}',
              ),
            ),
          ),
          const SizedBox(height: 18),
          _Label(love ? 'Ich bin' : 'Ich bin (freiwillig)'),
          _Choice(
            options: genders,
            selected: {?_p.gender},
            onTap: (g) =>
                _set(_p.copyWith(gender: !love && _p.gender == g ? '' : g)),
          ),
          if (!love)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Ohne Angabe finden dich auch Leute, die nur ein Geschlecht '
                'suchen. Bei ihnen steht dann „Keine Angabe“.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ),
          const SizedBox(height: 14),
          _Label(love ? 'Ich suche' : 'Ich möchte kennenlernen'),
          _Choice(
            options: {'': 'Alle', ...gendersWanted},
            selected: _p.seeks.isEmpty ? {''} : _p.seeks,
            onTap: (g) => _set(
              _p.copyWith(seeks: g.isEmpty ? {} : _toggled(_p.seeks, g)),
            ),
          ),
          const SizedBox(height: 14),
          _Label('Alter: ${_p.ageFrom} bis ${_p.ageTo}'),
          RangeSlider(
            min: minAge.toDouble(),
            max: 99,
            divisions: 99 - minAge,
            values: RangeValues(_p.ageFrom.toDouble(), _p.ageTo.toDouble()),
            onChanged: (v) => _set(
              _p.copyWith(ageFrom: v.start.round(), ageTo: v.end.round()),
            ),
          ),
          _Label('Umkreis: ${_p.maxKm} km'),
          Slider(
            min: 5,
            max: 300,
            divisions: 59,
            value: _p.maxKm.toDouble().clamp(5, 300),
            onChanged: (v) => _set(_p.copyWith(maxKm: v.round())),
          ),
          Text(
            'Diese drei gelten in beide Richtungen: Wer nach Geschlecht, Alter '
            'oder Umkreis nicht passt, bekommt dich nicht angezeigt. Deshalb '
            'stehen sie in deinem Profil.',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _photosPanel() {
    final skin = context.skin;
    return Panel(
      title: 'Bilder',
      hint: switch (mode) {
        Mode.tonight =>
          'Hier sind Bilder für alle am Treffpunkt sofort zu sehen, das '
              'lässt sich nicht abschalten. Aufnahmeort und Kameradaten '
              'entfernt Simul.',
        _ => 'Freiwillig. Aufnahmeort und Kameradaten entfernt Simul.',
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (i, photo) in _photos.indexed)
                SizedBox(
                  width: 96,
                  height: 120,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(skin.controlRadius),
                        child: Image.memory(
                          photo,
                          fit: BoxFit.cover,
                          cacheWidth: 300,
                          errorBuilder: (_, _, _) =>
                              ColoredBox(color: skin.surfaceRaised),
                        ),
                      ),
                      Positioned(
                        right: 2,
                        top: 2,
                        child: IconButton.filled(
                          tooltip: 'Bild entfernen',
                          iconSize: 16,
                          constraints: const BoxConstraints.tightFor(
                            width: 32,
                            height: 32,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () => setState(() {
                            _photos = [..._photos]..removeAt(i);
                            _photosChanged = true;
                          }),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_photos.length < maxPhotos)
                InkWell(
                  key: const Key('dating-add-photo'),
                  onTap: _addPhotos,
                  borderRadius: BorderRadius.circular(skin.controlRadius),
                  child: Ink(
                    width: 96,
                    height: 120,
                    decoration: BoxDecoration(
                      color: skin.surfaceRaised,
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                    ),
                    child: Icon(
                      Icons.add_a_photo_outlined,
                      color: skin.accent,
                      semanticLabel: 'Bild hinzufügen',
                    ),
                  ),
                ),
            ],
          ),
          if (mode != Mode.tonight) ...[
            const SizedBox(height: 18),
            const _Label('Wann sehen andere deine Bilder?'),
            RadioGroup<PhotoRule>(
              groupValue: _p.effectiveRule,
              onChanged: (rule) => _set(_p.copyWith(photoRule: rule)),
              child: Column(
                children: [
                  for (final rule in PhotoRule.values)
                    if (rule != PhotoRule.open || !_p.isInvisible)
                      RadioListTile<PhotoRule>(
                        key: Key('dating-photos-${rule.name}'),
                        contentPadding: EdgeInsets.zero,
                        value: rule,
                        title: Text(rule.label),
                        subtitle: Text(rule.detail),
                      ),
                ],
              ),
            ),
            if (_p.effectiveRule != PhotoRule.open)
              Text(
                'Bis dahin sehen andere nur weiche Farbflächen. Die Bilder '
                'selbst bleiben auf deinem Gerät.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
          ],
        ],
      ),
    );
  }

  Widget _intentsPanel() => Panel(
    title: 'Was genau suchst du?',
    child: _OwnWords(
      key: const Key('dating-intents'),
      suggestions: intents[mode]!,
      selected: _p.intents,
      onChanged: (v) => _set(_p.copyWith(intents: v)),
    ),
  );

  Widget _limitsPanel() => Panel(
    title: 'Was geht nicht?',
    hint: 'Steht gleich vorn, damit niemand fragen muss.',
    child: _OwnWords(
      suggestions: limits,
      selected: _p.limits,
      onChanged: (v) => _set(_p.copyWith(limits: v)),
    ),
  );

  Widget _aboutPanel() => Panel(
    title: 'In deinen Worten',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _about,
          minLines: 2,
          maxLines: 8,
          maxLength: maxAbout,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Über dich'),
        ),
        const SizedBox(height: 8),
        for (final question in prompts[mode]!)
          _PromptLine(
            question: question,
            answer: _p.prompts[question],
            onTap: () async {
              final answer = await openSheet<String>(
                context,
                mode,
                _PromptSheet(
                  question: question,
                  answer: _p.prompts[question] ?? '',
                ),
              );
              if (answer == null) return;
              final next = {..._p.prompts};
              answer.isEmpty ? next.remove(question) : next[question] = answer;
              _set(_p.copyWith(prompts: next));
            },
          ),
      ],
    ),
  );

  Widget _questionsPanel() => Panel(
    title: 'Fragen zu Werten und Alltag',
    hint:
        '${_p.answers.length} von ${questions.length} beantwortet. Du legst '
        'fest, welche Antworten für dich passen und wie wichtig dir das ist. '
        'Andere können deine Antwort lesen, aber nicht, was dir recht wäre.',
    child: _QuestionStepper(
      answers: _p.answers,
      onChanged: (a) => _set(_p.copyWith(answers: a)),
    ),
  );

  Widget _factsPanel() => Panel(
    title: 'Angaben und Bedingungen',
    hint:
        'Links, was für dich stimmt. Rechts, was beim anderen infrage kommt. '
        'Deine Bedingungen bleiben auf diesem Gerät. Wen sie ausschließen, der '
        'sieht dein Profil trotzdem und bekommt keine Antwort.',
    child: Column(
      children: [
        for (final fact in factsOf(mode))
          if (!fact.inChat)
            _FactLine(
              fact: fact,
              own: _p.facts[fact.id],
              wants: _p.wants[fact.id] ?? const {},
              onOwn: (v) {
                final next = {..._p.facts};
                v == null ? next.remove(fact.id) : next[fact.id] = v;
                _set(_p.copyWith(facts: next));
              },
              onWants: (v) =>
                  _set(_p.copyWith(wants: {..._p.wants, fact.id: v})),
            ),
      ],
    ),
  );

  /// Was nur in ein Gespräch geht, wenn man es dort sendet.
  Widget _laterPanel() => Panel(
    title: 'Erst im Gespräch',
    hint:
        'Freiwillig. Es steht nicht in deinem Profil und bleibt auf diesem '
        'Gerät, bis du es in einem Gespräch unter „Mehr von dir erzählen“ '
        'sendest.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final fact in factsOf(mode))
          if (fact.inChat) ...[
            _Label(fact.label),
            _Choice(
              options: fact.options,
              selected: {?_p.facts[fact.id]},
              onTap: (v) {
                final next = {..._p.facts};
                next[fact.id] == v ? next.remove(fact.id) : next[fact.id] = v;
                _set(_p.copyWith(facts: next));
              },
            ),
            const SizedBox(height: 14),
          ],
        TextField(
          key: const Key('dating-later'),
          controller: _later,
          minLines: 2,
          maxLines: 6,
          maxLength: maxAnswer,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Etwas, das nicht jeder lesen soll',
          ),
        ),
      ],
    ),
  );

  Widget _visibilityPanel() => Panel(
    title: 'Wer sieht dein Profil?',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RadioGroup<bool>(
          groupValue: _p.invisible,
          onChanged: (v) => _set(_p.copyWith(invisible: v)),
          child: const Column(
            children: [
              RadioListTile<bool>(
                key: Key('dating-visible'),
                contentPadding: EdgeInsets.zero,
                value: false,
                title: Text('Alle an meinen Treffpunkten'),
                subtitle: Text('Andere finden dich und können dir schreiben.'),
              ),
              RadioListTile<bool>(
                key: Key('dating-invisible'),
                contentPadding: EdgeInsets.zero,
                value: true,
                title: Text('Nur, wem ich schreibe'),
                subtitle: Text(
                  'Unsichtbar suchen: Dein Profil geht verschlüsselt mit deiner '
                  'Nachricht an diese eine Person.',
                ),
              ),
            ],
          ),
        ),
        if (_p.invisible)
          Text(
            'Dass du Mitglied der Treffpunkte bist und deine Matrix-ID sehen '
            'andere weiterhin. Wem du schreibst, der kann dein Profil behalten. '
            'Bilder gehen frühestens ins Gespräch.',
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
      ],
    ),
  );

  Widget _interestsPanel() => Panel(
    title: 'Interessen',
    hint: mode == Mode.friends
        ? 'Je genauer, desto besser. Tipp ein gewähltes Interesse an, um zu '
              'sagen, wie ernst es dir ist und was du suchst.'
        : null,
    child: _InterestPicker(
      mode: mode,
      interests: _p.interests,
      onChanged: (v) => _set(_p.copyWith(interests: v)),
    ),
  );

  Widget _timesPanel() => Panel(
    title: 'Wann hast du meist Zeit?',
    child: _TimeGrid(
      times: _p.times,
      onChanged: (v) => _set(_p.copyWith(times: v)),
    ),
  );
}

Set<T> _toggled<T>(Set<T> set, T value) =>
    set.contains(value) ? ({...set}..remove(value)) : {...set, value};

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.options,
    required this.selected,
    required this.onTap,
  });

  final Map<String, String> options;
  final Set<String> selected;
  final void Function(String key) onTap;

  @override
  Widget build(BuildContext context) => Tags([
    for (final MapEntry(:key, :value) in options.entries)
      Pick(
        label: value,
        selected: selected.contains(key),
        onTap: () => onTap(key),
      ),
  ]);
}

/// Eine Auswahl, die groß genug zum Antippen ist.
class Pick extends StatelessWidget {
  const Pick({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final color = this.color ?? skin.accent;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(skin.controlRadius),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.18)
                : skin.surfaceRaised,
            borderRadius: BorderRadius.circular(skin.controlRadius),
            border: Border.all(
              color: selected ? color : skin.surfaceRaised,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: selected ? color : skin.textMuted),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: EmojiText(
                  label,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vorschläge zum Antippen und dazu eigene Worte.
class _OwnWords extends StatefulWidget {
  const _OwnWords({
    super.key,
    required this.suggestions,
    required this.selected,
    required this.onChanged,
  });

  final List<String> suggestions;
  final List<String> selected;
  final void Function(List<String> value) onChanged;

  @override
  State<_OwnWords> createState() => _OwnWordsState();
}

class _OwnWordsState extends State<_OwnWords> {
  final _own = TextEditingController();

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _add() {
    final text = _own.text.trim();
    if (text.isEmpty) return;
    _own.clear();
    if (!widget.selected.contains(text)) {
      widget.onChanged([...widget.selected, text]);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Tags([
        for (final s in {...widget.suggestions, ...widget.selected})
          Pick(
            label: s,
            selected: widget.selected.contains(s),
            onTap: () =>
                widget.onChanged(_toggled(widget.selected.toSet(), s).toList()),
          ),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: _own,
        maxLength: maxOwnText,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          hintText: 'Eigene Angabe',
          counterText: '',
          suffixIcon: IconButton(
            tooltip: 'Hinzufügen',
            onPressed: _add,
            icon: const Icon(Icons.add),
          ),
        ),
      ),
    ],
  );
}

class _PlaceField extends StatefulWidget {
  const _PlaceField({
    required this.host,
    required this.place,
    required this.onPicked,
  });

  final PluginHost host;
  final String place;
  final void Function(PluginPlace place) onPicked;

  @override
  State<_PlaceField> createState() => _PlaceFieldState();
}

class _PlaceFieldState extends State<_PlaceField> {
  late final _text = TextEditingController(text: widget.place);
  List<PluginPlace> _found = const [];
  int _request = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final request = ++_request;
    var found = const <PluginPlace>[];
    if (query.trim().length >= 2) {
      try {
        found = await widget.host.places(query.trim());
      } on PluginException {
        // Ohne Verzeichnis bleibt die Liste leer.
      }
    }
    if (mounted && request == _request) setState(() => _found = found);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        key: const Key('dating-place'),
        controller: _text,
        onChanged: _search,
        decoration: const InputDecoration(
          labelText: 'Postleitzahl oder Ort',
          helperText:
              'Hinaus geht nur eine Gegend von rund 5 km, andere sehen eine '
              'grobe Entfernung.',
          helperMaxLines: 2,
        ),
      ),
      for (final place in _found.take(6))
        ListTile(
          key: Key('dating-place-${place.postcode}-${place.name}'),
          title: Text('${place.postcode} ${place.name}'),
          subtitle: switch (place.region) {
            final region? => Text(region),
            null => null,
          },
          onTap: () {
            _text.text = '${place.postcode} ${place.name}';
            setState(() => _found = const []);
            widget.onPicked(place);
          },
        ),
    ],
  );
}

class _PromptLine extends StatelessWidget {
  const _PromptLine({
    required this.question,
    required this.answer,
    required this.onTap,
  });

  final String question;
  final String? answer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return InkWell(
      key: Key('dating-prompt-$question'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(skin.controlRadius),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    question,
                    style: TextStyle(
                      color: answer == null ? skin.text : skin.textMuted,
                    ),
                  ),
                  if (answer case final answer?)
                    EmojiText(
                      answer,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
            Icon(
              answer == null ? Icons.add : Icons.edit_outlined,
              size: 20,
              color: skin.accent,
            ),
          ],
        ),
      ),
    );
  }
}

class _PromptSheet extends StatefulWidget {
  const _PromptSheet({required this.question, required this.answer});

  final String question;
  final String answer;

  @override
  State<_PromptSheet> createState() => _PromptSheetState();
}

class _PromptSheetState extends State<_PromptSheet> {
  late final _text = TextEditingController(text: widget.answer);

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
      Text(
        widget.question,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 14),
      TextField(
        key: const Key('dating-prompt-text'),
        controller: _text,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        maxLength: maxAnswer,
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('dating-prompt-done'),
          onPressed: () => Navigator.of(context).pop(_text.text.trim()),
          child: const Text('Übernehmen'),
        ),
      ),
    ],
  );
}

/// Eine Frage nach der anderen, statt 22 auf einmal.
class _QuestionStepper extends StatefulWidget {
  const _QuestionStepper({required this.answers, required this.onChanged});

  final Map<String, Answer> answers;
  final void Function(Map<String, Answer> answers) onChanged;

  @override
  State<_QuestionStepper> createState() => _QuestionStepperState();
}

class _QuestionStepperState extends State<_QuestionStepper> {
  late int _at = () {
    final open = questions.indexWhere((q) => !widget.answers.containsKey(q.id));
    return open < 0 ? 0 : open;
  }();

  void _go(int step) => setState(() => _at = (_at + step) % questions.length);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final q = questions[_at];
    final answer = widget.answers[q.id];
    void set(Answer? value) {
      final next = {...widget.answers};
      value == null ? next.remove(q.id) : next[q.id] = value;
      widget.onChanged(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: widget.answers.length / questions.length,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: skin.surfaceRaised,
        ),
        const SizedBox(height: 16),
        Text(q.topic, style: TextStyle(color: skin.textMuted, fontSize: 13)),
        const SizedBox(height: 2),
        Text(q.text, style: const TextStyle(fontSize: 20, height: 1.3)),
        const SizedBox(height: 14),
        const _Label('Deine Antwort'),
        Tags([
          for (final (i, option) in q.options.indexed)
            Pick(
              key: Key('dating-answer-$i'),
              label: option,
              selected: answer?.own == i,
              onTap: () => set(
                answer?.own == i
                    ? null
                    : Answer(
                        i,
                        answer?.accepted ?? {i},
                        weight: answer?.weight ?? 1,
                      ),
              ),
            ),
        ]),
        if (answer != null) ...[
          const SizedBox(height: 16),
          const _Label('Das passt für mich beim anderen'),
          Tags([
            for (final (i, option) in q.options.indexed)
              Pick(
                label: option,
                selected: answer.accepted.contains(i),
                onTap: () {
                  final next = _toggled(answer.accepted, i);
                  if (next.isEmpty) return;
                  set(Answer(answer.own, next, weight: answer.weight));
                },
              ),
          ]),
          const SizedBox(height: 16),
          const _Label('Wie wichtig?'),
          Tags([
            for (final (i, label) in const [
              'Schön, wenn es passt',
              'Wichtig',
              'Bedingung',
            ].indexed)
              Pick(
                label: label,
                selected: answer.weight == i + 1,
                onTap: () =>
                    set(Answer(answer.own, answer.accepted, weight: i + 1)),
              ),
          ]),
        ],
        const SizedBox(height: 16),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(onPressed: () => _go(-1), child: const Text('Zurück')),
            Text(
              '${_at + 1} von ${questions.length}',
              style: TextStyle(color: skin.textMuted),
            ),
            TextButton(
              key: const Key('dating-next-question'),
              onPressed: () => _go(1),
              child: Text(answer == null ? 'Überspringen' : 'Weiter'),
            ),
          ],
        ),
      ],
    );
  }
}

class _FactLine extends StatelessWidget {
  const _FactLine({
    required this.fact,
    required this.own,
    required this.wants,
    required this.onOwn,
    required this.onWants,
  });

  final Fact fact;
  final String? own;
  final Set<String> wants;
  final void Function(String? value) onOwn;
  final void Function(Set<String> value) onWants;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fact.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _MenuField(
                  key: Key('dating-own-${fact.id}'),
                  label: 'Ich',
                  value: fact.options[own] ?? 'Keine Angabe',
                  items: [
                    const PopupMenuItem(value: '', child: Text('Keine Angabe')),
                    for (final MapEntry(:key, :value) in fact.options.entries)
                      PopupMenuItem(value: key, child: Text(value)),
                  ],
                  onSelected: (v) => onOwn(v.isEmpty ? null : v),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  key: Key('dating-wants-${fact.id}'),
                  borderRadius: BorderRadius.circular(skin.controlRadius),
                  onTap: () async {
                    final value = await showDialog<Set<String>>(
                      context: context,
                      builder: (_) => Theme(
                        data: Theme.of(context),
                        child: _WantsDialog(fact: fact, wants: wants),
                      ),
                    );
                    if (value != null) onWants(value);
                  },
                  child: _FieldBox(
                    label: 'Beim anderen',
                    value: wants.isEmpty
                        ? 'Egal'
                        : wants.map((w) => fact.options[w]).join(', '),
                    active: wants.isNotEmpty,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MenuField extends StatelessWidget {
  const _MenuField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onSelected,
  });

  final String label;
  final String value;
  final List<PopupMenuEntry<String>> items;
  final void Function(String value) onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: label,
    onSelected: onSelected,
    itemBuilder: (_) => items,
    child: _FieldBox(label: label, value: value, active: false),
  );
}

class _FieldBox extends StatelessWidget {
  const _FieldBox({
    required this.label,
    required this.value,
    required this.active,
  });

  final String label;
  final String value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        borderRadius: BorderRadius.circular(skin.controlRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: skin.textMuted)),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: active ? skin.accent : skin.text),
          ),
        ],
      ),
    );
  }
}

class _WantsDialog extends StatefulWidget {
  const _WantsDialog({required this.fact, required this.wants});

  final Fact fact;
  final Set<String> wants;

  @override
  State<_WantsDialog> createState() => _WantsDialogState();
}

class _WantsDialogState extends State<_WantsDialog> {
  late Set<String> _wants = {...widget.wants};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.fact.label),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nur diese Angaben kommen infrage. Wer nichts angibt, erscheint '
            'mit einem Hinweis.',
            style: TextStyle(color: context.skin.textMuted),
          ),
          for (final MapEntry(:key, :value) in widget.fact.options.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _wants.contains(key),
              onChanged: (_) => setState(() => _wants = _toggled(_wants, key)),
              title: Text(value),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(<String>{}),
        child: const Text('Egal'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_wants),
        child: const Text('Übernehmen'),
      ),
    ],
  );
}

class _InterestPicker extends StatefulWidget {
  const _InterestPicker({
    required this.mode,
    required this.interests,
    required this.onChanged,
  });

  final Mode mode;
  final List<Interest> interests;
  final void Function(List<Interest> interests) onChanged;

  @override
  State<_InterestPicker> createState() => _InterestPickerState();
}

class _InterestPickerState extends State<_InterestPicker> {
  String _area = interestAreas.keys.first;
  final _own = TextEditingController();

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  bool _has(String name) =>
      widget.interests.any((i) => i.key == name.toLowerCase());

  void _toggle(String name) => widget.onChanged([
    for (final i in widget.interests)
      if (i.key != name.toLowerCase()) i,
    if (!_has(name) && widget.interests.length < 40) Interest(name),
  ]);

  Future<void> _refine(Interest interest) async {
    final changed = await openSheet<Interest>(
      context,
      widget.mode,
      _InterestSheet(interest: interest),
    );
    if (changed == null) return;
    widget.onChanged([
      for (final i in widget.interests) i.key == changed.key ? changed : i,
    ]);
  }

  void _add() {
    final name = _own.text.trim();
    _own.clear();
    if (name.isNotEmpty && !_has(name)) _toggle(name);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final i in widget.interests)
          InkWell(
            key: Key('dating-refine-${i.key}'),
            onTap: () => _refine(i),
            child: Row(
              children: [
                Icon(
                  interestIcon(i.name),
                  color: interestColor(context, i.name),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmojiText(
                        i.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      EmojiText(
                        [
                          interestLevels[i.level],
                          if (i.wish != Wish.none) i.wish.label,
                          if (i.note.isNotEmpty) i.note,
                        ].join(' · '),
                        style: TextStyle(color: skin.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '${i.name} entfernen',
                  onPressed: () => _toggle(i.name),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        if (widget.interests.isNotEmpty) const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final area in interestAreas.keys)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TextButton(
                    onPressed: () => setState(() => _area = area),
                    style: TextButton.styleFrom(
                      foregroundColor: area == _area
                          ? skin.accent
                          : skin.textMuted,
                    ),
                    child: Text(
                      area,
                      style: TextStyle(
                        fontWeight: area == _area
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Tags([
          for (final name in interestAreas[_area]!)
            Pick(
              key: Key('dating-pick-$name'),
              label: name,
              color: interestColor(context, name),
              selected: _has(name),
              onTap: () => _toggle(name),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _own,
          maxLength: maxOwnText,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            hintText: 'Eigenes Interesse',
            counterText: '',
            suffixIcon: IconButton(
              tooltip: 'Hinzufügen',
              onPressed: _add,
              icon: const Icon(Icons.add),
            ),
          ),
        ),
      ],
    );
  }
}

class _InterestSheet extends StatefulWidget {
  const _InterestSheet({required this.interest});

  final Interest interest;

  @override
  State<_InterestSheet> createState() => _InterestSheetState();
}

class _InterestSheetState extends State<_InterestSheet> {
  late Interest _i = widget.interest;
  late final _note = TextEditingController(text: _i.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      EmojiText(
        _i.name,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 18),
      const _Label('Wie sehr?'),
      Tags([
        for (final (n, label) in interestLevels.indexed)
          Pick(
            label: label,
            selected: _i.level == n,
            onTap: () => setState(() => _i = _i.copyWith(level: n)),
          ),
      ]),
      const SizedBox(height: 18),
      const _Label('Was suchst du dabei?'),
      Tags([
        for (final (wish, label) in const [
          (Wish.none, 'Nichts Bestimmtes'),
          (Wish.company, 'Leute zum Mitmachen'),
          (Wish.learn, 'Ich möchte es lernen'),
          (Wish.teach, 'Ich zeige es gern'),
        ])
          Pick(
            label: label,
            selected: _i.wish == wish,
            onTap: () => setState(() => _i = _i.copyWith(wish: wish)),
          ),
      ]),
      const SizedBox(height: 18),
      TextField(
        controller: _note,
        maxLength: 120,
        decoration: const InputDecoration(
          labelText: 'Was genau?',
          hintText: 'Zum Beispiel: Koop-Spiele, gern mittwochs',
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_i.copyWith(note: _note.text.trim())),
          child: const Text('Übernehmen'),
        ),
      ),
    ],
  );
}

class _TimeGrid extends StatelessWidget {
  const _TimeGrid({required this.times, required this.onChanged});

  final Set<int> times;
  final void Function(Set<int> times) onChanged;

  static const _short = ['Früh', 'Mittag', 'Abend'];

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 58),
            for (final day in dayNames)
              Expanded(
                child: Text(
                  day,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var part = 0; part < 3; part++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    _short[part],
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                ),
                for (var day = 0; day < 7; day++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Semantics(
                        button: true,
                        selected: times.contains(day * 3 + part),
                        label: slotName(day * 3 + part),
                        child: InkWell(
                          key: Key('dating-slot-${day * 3 + part}'),
                          onTap: () =>
                              onChanged(_toggled(times, day * 3 + part)),
                          borderRadius: BorderRadius.circular(8),
                          child: Ink(
                            height: 40,
                            decoration: BoxDecoration(
                              color: times.contains(day * 3 + part)
                                  ? skin.accent
                                  : skin.surfaceRaised,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Zeigt das eigene Profil, wie andere es lesen.
class PreviewPage extends StatelessWidget {
  const PreviewPage({super.key, required this.dating, required this.mode});

  final DatingController dating;
  final Mode mode;

  @override
  Widget build(BuildContext context) {
    // Genau der Weg, den ein fremdes Profil nimmt.
    final seen = Profile.parse(dating.profile(mode).toCard());
    final own = dating.ownCard(mode);
    final isInvisible = dating.profile(mode).isInvisible;
    return Scaffold(
      appBar: AppBar(title: const Text('So sehen dich andere')),
      body: seen == null || (own == null && !isInvisible)
          ? const EmptyHint(
              icon: Icons.visibility_off_outlined,
              text: 'Dein Profil ist gerade nicht zu sehen',
            )
          : SingleChildScrollView(
              child: PersonView(
                dating: dating,
                person: Person(
                  user: dating.host.me,
                  profile: seen,
                  card:
                      own ??
                      PluginCard(
                        id: 'preview',
                        roomId: '',
                        kind: 'profile',
                        data: const {},
                        text: '',
                        sender: dating.host.me,
                        at: dating.now,
                      ),
                  fit: const Fit(score: 0, km: 0),
                ),
              ),
            ),
    );
  }
}
