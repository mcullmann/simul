import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'help_page.dart';
import 'marks_page.dart';
import 'own_store.dart';
import 'post.dart';

const _faces = {
  Mood.worst: Icons.sentiment_very_dissatisfied_outlined,
  Mood.bad: Icons.sentiment_dissatisfied_outlined,
  Mood.mixed: Icons.sentiment_neutral_outlined,
  Mood.good: Icons.sentiment_satisfied_outlined,
  Mood.best: Icons.sentiment_very_satisfied_outlined,
};

/// Die fünf Antworten auf „Wie geht es dir?“ nebeneinander.
class MoodRow extends StatelessWidget {
  const MoodRow({super.key, required this.onTap, this.selected});

  final Mood? selected;
  final ValueChanged<Mood> onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final mood in Mood.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: mood == selected,
              child: InkWell(
                key: Key('mood-${mood.name}'),
                borderRadius: BorderRadius.circular(skin.controlRadius),
                onTap: () => onTap(mood),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      Icon(
                        _faces[mood],
                        size: 32,
                        color: selected == null || mood == selected
                            ? skin.accent
                            : skin.textMuted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        mood.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: skin.text,
                          fontSize: 13,
                          fontWeight: mood == selected ? FontWeight.w700 : null,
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

/// Einen Eintrag schreiben oder ändern. Nichts davon ist Pflicht.
class DiaryEntryPage extends StatefulWidget {
  const DiaryEntryPage({
    super.key,
    required this.host,
    required this.store,
    this.entry,
    this.mood,
  });

  final PluginHost host;
  final OwnStore store;
  final DiaryEntry? entry;
  final Mood? mood;

  @override
  State<DiaryEntryPage> createState() => _DiaryEntryPageState();
}

class _DiaryEntryPageState extends State<DiaryEntryPage> {
  late final DiaryEntry? _old = widget.entry;
  late final _text = TextEditingController(text: _old?.text);
  late Mood? _mood = _old?.mood ?? widget.mood;
  late final Map<String, double> _values = {...?_old?.values};
  late DateTime _day = _old?.at ?? widget.store.now;
  late int _minutes = _day.hour * 60 + _day.minute;

  /// Zahlenfelder mit etwas, das keine Zahl ist.
  final _wrong = <String>{};
  final _numbers = <String, TextEditingController>{};

  @override
  void dispose() {
    _text.dispose();
    for (final field in _numbers.values) {
      field.dispose();
    }
    super.dispose();
  }

  String? get _missing => _wrong.isNotEmpty
      ? 'Eine Angabe ist keine Zahl.'
      : _mood == null && _values.isEmpty && _text.text.trim().isEmpty
      ? 'Trag irgendetwas davon ein.'
      : null;

  Future<bool> _save(BuildContext context) => attempt(
    context,
    () => widget.store.save(
      DiaryEntry(
        id: _old?.id ?? newKey(),
        at: timeOn(_day, _minutes),
        mood: _mood,
        text: _text.text.trim(),
        values: {..._values},
      ),
    ),
  );

  Future<void> _remove() async {
    final sure = await confirm(
      context,
      title: 'Eintrag entfernen?',
      text: 'Eine Kopie gibt es nicht. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (!sure || !mounted) return;
    if (await attempt(context, () => widget.store.remove(_old!)) && mounted) {
      Navigator.pop(context);
    }
  }

  Widget _field(Mark mark) {
    final skin = context.skin;
    final value = _values[mark.id];
    void set(double? next) => setState(
      () => next == null ? _values.remove(mark.id) : _values[mark.id] = next,
    );
    return switch (mark.kind) {
      MarkKind.number => FormText(
        key: Key('mark-${mark.id}'),
        controller: _numbers[mark.id] ??= TextEditingController(
          text: value == null ? '' : showNumber(value),
        ),
        label: mark.name,
        suffix: mark.unit.isEmpty ? null : mark.unit,
        maxLength: 7,
        number: true,
        onChanged: (text) {
          final number = parseNumber(text);
          final wrong = text.trim().isNotEmpty && number == null;
          wrong ? _wrong.add(mark.id) : _wrong.remove(mark.id);
          set(number);
        },
      ),
      MarkKind.check => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(mark.name, style: TextStyle(color: skin.text)),
            ),
            Choices<bool>(
              values: const [true, false],
              selected: (yes) => value != null && yes == value > 0,
              label: (yes) => yes ? 'Ja' : 'Nein',
              keyOf: (yes) => Key('mark-${mark.id}-$yes'),
              // Noch einmal antippen nimmt die Antwort zurück.
              onTap: (yes) =>
                  set(value != null && yes == value > 0 ? null : (yes ? 1 : 0)),
            ),
          ],
        ),
      ),
      MarkKind.scale => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${mark.name}: '
                    '${value == null ? 'nicht angegeben' : mark.show(value)}',
                    style: TextStyle(color: skin.text),
                  ),
                ),
                if (value != null)
                  TextButton(
                    onPressed: () => set(null),
                    child: const Text('Leeren'),
                  ),
              ],
            ),
            Slider(
              key: Key('mark-${mark.id}'),
              max: 10,
              divisions: 10,
              value: (value ?? 0).clamp(0, 10),
              label: value == null ? null : showNumber(value),
              semanticFormatterCallback: (v) => '${mark.name} ${v.round()}',
              onChanged: set,
              // Auch die Null lässt sich so antippen.
              onChangeEnd: set,
            ),
          ],
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final marks = widget.store.marks;
    return FormPage(
      title: _old == null ? 'Eintragen' : 'Eintrag',
      action: 'Speichern',
      missing: _missing,
      onSave: _save,
      children: [
        MoodRow(
          selected: _mood,
          onTap: (mood) => setState(() => _mood = mood == _mood ? null : mood),
        ),
        FormText(
          key: const Key('diary-text'),
          controller: _text,
          label: 'Was war, was beschäftigt dich?',
          maxLength: DiaryEntry.maxText,
          lines: 12,
          onChanged: (_) => setState(() {}),
        ),
        if (soundsLikeCrisis(_text.text))
          CrisisNotice(host: widget.host, alone: true),
        for (final mark in marks) _field(mark),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('marks-edit'),
            onPressed: () async {
              await openPage<void>(context, MarksPage(store: widget.store));
              if (mounted) setState(() {});
            },
            child: Text(
              marks.isEmpty
                  ? 'Schlaf, Schmerz oder anderes mitschreiben'
                  : 'Merkmale ändern',
            ),
          ),
        ),
        DayTimeField(
          day: _day,
          minutes: _minutes,
          now: widget.store.now,
          first: DateTime(2000),
          keyName: 'diary',
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        if (_old != null) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('diary-remove'),
              onPressed: _remove,
              child: const Text('Eintrag entfernen'),
            ),
          ),
        ],
      ],
    );
  }
}
