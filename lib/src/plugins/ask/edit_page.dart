import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'guess.dart';
import 'parts.dart';
import 'pictures.dart';
import 'question.dart';
import 'question_page.dart';
import 'safety.dart';
import 'store.dart';

/// Eine neue Frage, oder mit [entry] eine eigene zum Ändern.
class EditQuestion extends StatefulWidget {
  const EditQuestion({super.key, required this.store, this.entry});

  final AskStore store;
  final Entry<Question>? entry;

  @override
  State<EditQuestion> createState() => _EditQuestionState();
}

class _EditQuestionState extends State<EditQuestion> {
  late final Question? _old = widget.entry?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _text = TextEditingController(text: _old?.text);
  late List<CardImage> _images = widget.entry?.card.images ?? const [];

  /// Selbst gewählt. Vorher gilt, was die Wörter nahelegen.
  late Topic? _chosen = _old?.topic;
  bool _allTopics = false;
  bool _more = false;
  late Urgency _urgency = _old?.urgency ?? Urgency.today;
  late Set<Way> _ways = _old?.ways ?? const {Way.chat};
  late PluginPlace? _place = _old?.place;
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;
  bool _hasDraft = false;
  bool _saved = false;

  bool get _isNew => widget.entry == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) unawaited(_restore());
  }

  Future<void> _restore() async {
    final draft = await widget.store.draft();
    if (draft == null || !mounted) return;
    if (_title.text.isNotEmpty || _text.text.isNotEmpty) return;
    setState(() {
      _title.text = draft.title;
      _text.text = draft.text;
      _hasDraft = true;
    });
  }

  @override
  void dispose() {
    if (_isNew) {
      unawaited(
        _saved
            ? widget.store.keepDraft('', '')
            : widget.store.keepDraft(_title.text.trim(), _text.text.trim()),
      );
    }
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  List<Topic> get _guessed => guessTopics('${_title.text}\n${_text.text}');

  Topic? get _topic => _chosen ?? _guessed.firstOrNull;

  String? get _missing => _title.text.trim().isEmpty
      ? 'Schreib deine Frage in einem Satz.'
      : _topic == null
      ? 'Wähle, worum es geht, damit die Richtigen sie sehen.'
      : _ways.isEmpty
      ? 'Wähle, wie dir jemand helfen kann.'
      : _ways.contains(Way.meet) && _place == null
      ? 'Zum Vorbeikommen braucht es einen Ort.'
      : null;

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    if (!await checkPersonal(context, '$title\n$text') || !context.mounted) {
      return false;
    }
    final entry = widget.entry;
    final question = Question(
      title: title,
      text: text,
      topic: _topic!,
      urgency: _urgency,
      ways: _ways,
      place: _ways.contains(Way.meet) ? _place : null,
      until: _old?.until ?? widget.store.now.add(_urgency.span),
      changed: entry != null,
    );
    return _saved = await attempt(
      context,
      () => entry == null
          ? widget.store.ask(_board!, question, images: _images)
          : widget.store.update(entry, question, images: _images),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (topic, guessed) = (_topic, _guessed);
    final topics = _allTopics || guessed.isEmpty && _chosen == null
        ? Topic.values
        : {?_chosen, ...guessed}.toList();
    final similar = _isNew && _title.text.trim().length > 4
        ? widget.store.similar(_title.text)
        : const <Entry<Question>>[];
    return FormPage(
      title: _isNew ? 'Frage stellen' : 'Frage bearbeiten',
      action: _isNew ? 'Fragen' : 'Speichern',
      missing: _missing,
      onSave: _save,
      children: [
        if (_hasDraft)
          Notice(
            icon: Icons.edit_note,
            text: 'Hier steht noch dein letzter Entwurf.',
            actions: [
              TextButton(
                key: const Key('ask-draft-drop'),
                onPressed: () => setState(() {
                  _title.clear();
                  _text.clear();
                  _hasDraft = false;
                  unawaited(widget.store.keepDraft('', ''));
                }),
                child: const Text('Verwerfen'),
              ),
            ],
          ),
        FormText(
          key: const Key('ask-title'),
          controller: _title,
          label: 'Deine Frage',
          hint: 'Wie bekomme ich meine Fotos vom Handy auf den Computer?',
          maxLength: Question.maxTitle,
          lines: 3,
          onChanged: (_) => setState(() {}),
        ),
        if (similar.isNotEmpty) ...[
          const Heading('Hilft dir das schon?'),
          for (final entry in similar)
            _Similar(store: widget.store, entry: entry),
        ],
        FormText(
          key: const Key('ask-text'),
          controller: _text,
          label: 'Was hast du schon versucht?',
          maxLength: Question.maxText,
          lines: 8,
          onChanged: (_) => setState(() {}),
        ),
        QuestionCaution(text: '${_title.text}\n${_text.text}', topic: topic),
        const SizedBox(height: 12),
        PickedPictures(
          host: widget.store.host,
          images: _images,
          showsPapers: showsPapers(topic),
          onChanged: (images) => setState(() => _images = images),
        ),
        if (_images.length < Question.maxImages)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('ask-picture'),
              onPressed: () async {
                final images = await addPictures(
                  context,
                  widget.store.host,
                  _images,
                  max: Question.maxImages,
                );
                if (mounted) setState(() => _images = images);
              },
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Bild dazu'),
            ),
          ),
        const Heading('Worum geht es?'),
        Choices(
          values: topics,
          selected: (value) => value == topic,
          label: (topic) => topic.label,
          icon: (topic) => topic.icon,
          keyOf: (topic) => Key('topic-${topic.name}'),
          onTap: (topic) => setState(() => _chosen = topic),
        ),
        if (topics.length < Topic.values.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('ask-topics'),
              onPressed: () => setState(() => _allTopics = true),
              child: const Text('Anderes Thema'),
            ),
          ),
        BoardPicker(
          boards: _isNew ? widget.store.boards : const [],
          value: _board,
          label: 'In welchem Kreis?',
          onChanged: (id) => setState(() => _board = id),
        ),
        const SizedBox(height: 16),
        Reach(widget.store.board(_board)),
        const SizedBox(height: 8),
        if (_more) ..._details(context) else _summary(context),
      ],
    );
  }

  Widget _summary(BuildContext context) => ListTile(
    key: const Key('ask-more'),
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.tune),
    title: const Text('Mehr angeben'),
    subtitle: Text(
      [
        if (_isNew) _urgency.hint,
        _ways.map((way) => way.label).join(', '),
      ].join(' · '),
    ),
    onTap: () => setState(() => _more = true),
  );

  List<Widget> _details(BuildContext context) => [
    if (_isNew) ...[
      Heading('Wie eilig ist es?', hint: _urgency.hint),
      Choices(
        values: Urgency.values,
        selected: (urgency) => urgency == _urgency,
        label: (urgency) => urgency.label,
        keyOf: (urgency) => Key('urgency-${urgency.name}'),
        onTap: (urgency) => setState(() => _urgency = urgency),
      ),
    ],
    const Heading('Wie kann dir jemand helfen?'),
    Choices(
      values: Way.values,
      selected: _ways.contains,
      label: (way) => way.label,
      icon: (way) => way.icon,
      keyOf: (way) => Key('way-${way.name}'),
      onTap: (way) => setState(
        () => _ways = _ways.contains(way)
            ? ({..._ways}..remove(way))
            : {..._ways, way},
      ),
    ),
    if (_ways.contains(Way.screen))
      const Notice(
        key: Key('screen-advice'),
        icon: Icons.shield_outlined,
        text: screenAdvice,
      ),
    if (_ways.contains(Way.meet)) ...[
      const SizedBox(height: 14),
      PlaceField(
        host: widget.store.host,
        value: _place,
        onChanged: (place) => setState(() => _place = place),
      ),
    ],
  ];
}

class _Similar extends StatelessWidget {
  const _Similar({required this.store, required this.entry});

  final AskStore store;
  final Entry<Question> entry;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Panel(
      key: Key('similar-${entry.id}'),
      onTap: () =>
          openPage<void>(context, QuestionPage(store: store, id: entry.id)),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  entry.value.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Facts([
                  if (entry.value.solved) 'Gelöst',
                  showAnswers(store.proposals(entry)),
                ]),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: skin.textMuted),
        ],
      ),
    );
  }
}
