import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'book_store.dart';
import 'common.dart';
import 'offer.dart';
import 'prompts.dart';
import 'store.dart';

/// Erzählen, getippt oder gesprochen, im Kreis oder im Lebensbuch.
class EditStory extends StatefulWidget {
  const EditStory({
    super.key,
    required this.store,
    required this.books,
    this.prompt = '',
    this.boardId,
    this.entry,
    this.from,
  });

  final GenerationsStore store;
  final BookStore books;
  final String prompt;

  /// Vorgewählter Kreis. `null`: das Lebensbuch.
  final String? boardId;

  /// Zum Bearbeiten.
  final Entry<Story>? entry;

  /// Eine eigene Geschichte, die noch woanders stehen soll.
  final Story? from;

  @override
  State<EditStory> createState() => _EditStoryState();
}

class _EditStoryState extends State<EditStory> {
  late final Story? _old = widget.entry?.value ?? widget.from;
  late final _prompt = TextEditingController(
    text: _old?.prompt ?? widget.prompt,
  );
  late final _text = TextEditingController(
    text: _old?.text ?? widget.store.drafts[widget.prompt],
  );
  late final _year = TextEditingController(text: _old?.year?.toString());
  late Chapter? _chapter = _old?.chapter ?? Chapter.of(widget.prompt);
  late List<CardImage> _images = [...?_old?.images];
  late CardSound? _sound = _old?.sound;
  late String? _circle = widget.boardId;
  Timer? _saving;

  GenerationsStore get store => widget.store;
  bool get _isNew => _old == null;

  /// Ob es ins Lebensbuch gehört.
  bool get _inBook => switch (widget.entry) {
    final entry? => widget.books.board(entry.boardId) != null,
    null => _circle == null,
  };

  @override
  void dispose() {
    _saving?.cancel();
    _prompt.dispose();
    _text.dispose();
    _year.dispose();
    super.dispose();
  }

  void _changed(String _) {
    setState(() {});
    if (!_isNew) return;
    _saving?.cancel();
    _saving = Timer(const Duration(seconds: 1), _keep);
  }

  /// Der Entwurf gehört zur Frage, mit der die Seite aufging.
  void _keep() {
    _saving?.cancel();
    if (!_isNew) return;
    unawaited(
      attemptQuietly(() => store.keepDraft(widget.prompt, _text.text.trim())),
    );
  }

  /// Aufnahme und Fotos stehen in keinem Entwurf.
  bool get _wouldLose =>
      _sound is NewSound || _images.any((image) => image is NewImage);

  Future<void> _leave() async {
    final sure = await confirm(
      context,
      title: 'Ohne Speichern schließen?',
      text: 'Aufnahme und Fotos gehen dabei verloren. Der Text bleibt.',
      action: 'Schließen',
    );
    if (!sure || !mounted) return;
    _keep();
    Navigator.pop(context);
  }

  String get _circleName =>
      store.board(widget.entry?.boardId ?? _circle)?.name ?? 'Kreis';

  bool get _isOpen => switch (widget.entry?.boardId ?? _circle) {
    final id? => store.isForAnyone(id),
    null => false,
  };

  /// Wer es zu sehen bekommt.
  String get _audience {
    if (!_inBook) {
      return [
        'Das sehen und hören alle im Kreis „$_circleName“, auch wer später '
            'dazukommt. Andere können es speichern.',
        if (_isOpen) 'In diesen Kreis kommt jeder hinein.',
      ].join(' ');
    }
    return switch (widget.books.readers) {
      0 => 'Das siehst und hörst nur du, bis du jemanden mitlesen lässt.',
      1 =>
        'Außer dir sieht und hört es eine Person, die dein Lebensbuch liest. '
            'Sie kann es speichern.',
      final count =>
        'Außer dir sehen und hören es $count Personen, die dein Lebensbuch '
            'lesen. Sie können es speichern.',
    };
  }

  Future<void> _record() => attempt(context, () async {
    final sound = await store.host.recordSound(context, audience: _audience);
    if (sound != null && mounted) setState(() => _sound = sound);
  });

  Future<void> _addPhotos() => attempt(context, () async {
    final picked = await store.host.pickImages();
    if (picked.isEmpty || !mounted) return;
    final all = [..._images, ...picked];
    setState(() => _images = all.take(Story.maxImages).toList());
    if (all.length > Story.maxImages) {
      showNote(context, 'Zu einer Geschichte passen ${Story.maxImages} Fotos.');
    }
  });

  int? get _yearValue => int.tryParse(_year.text.trim());

  String? get _missing {
    if (_text.text.trim().isEmpty && _sound == null) {
      return 'Hier fehlt noch deine Geschichte.';
    }
    final year = _yearValue;
    if (_year.text.trim().isNotEmpty &&
        (year == null || year < Story.firstYear || year > store.now.year)) {
      return 'Das Jahr liegt zwischen ${Story.firstYear} und '
          '${store.now.year}.';
    }
    return null;
  }

  Future<bool> _save(BuildContext context) async {
    final story = Story(
      prompt: _prompt.text.trim(),
      text: _text.text.trim(),
      chapter: _chapter,
      year: _yearValue,
      images: _images,
      sound: _sound,
    );
    if (!_inBook) {
      if (!await isAdult(context, store) || !context.mounted) return false;
      final words = '${story.prompt}\n${story.text}';
      if (!await checkPersonal(context, words) || !context.mounted) {
        return false;
      }
    }
    _saving?.cancel();
    final done = await attempt(
      context,
      () => switch ((widget.entry, _circle)) {
        (final entry?, _) when _inBook => widget.books.change(entry, story),
        (final entry?, _) => store.change(entry, story),
        (_, final circle?) => store.tell(circle, story),
        _ => widget.books.tell(story),
      },
    );
    if (done && _isNew) {
      await attemptQuietly(() => store.keepDraft(widget.prompt, ''));
    }
    return done;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_wouldLose,
    onPopInvokedWithResult: (popped, saved) {
      if (!popped) {
        unawaited(_leave());
      } else if (saved != true) {
        // Erst danach, sonst baute sich der Baum mitten im Abbau neu auf.
        final (prompt, text) = (widget.prompt, _text.text.trim());
        if (_isNew) {
          scheduleMicrotask(
            () => attemptQuietly(() => store.keepDraft(prompt, text)),
          );
        }
      }
    },
    child: FormPage(
      title: widget.entry == null ? 'Erzählen' : 'Geschichte bearbeiten',
      action: widget.entry != null
          ? 'Speichern'
          : _inBook
          ? 'Ins Lebensbuch'
          : 'Im Kreis erzählen',
      missing: _missing,
      onSave: _save,
      children: [
        FormText(
          key: const Key('story-prompt'),
          controller: _prompt,
          label: 'Worum geht es?',
          maxLength: Story.maxPrompt,
          lines: 3,
        ),
        const SizedBox(height: 12),
        if (_sound case final sound?) ...[
          store.host.sound(sound),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('story-sound-gone'),
              onPressed: () => setState(() => _sound = null),
              child: const Text('Aufnahme entfernen'),
            ),
          ),
        ] else
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('story-record'),
              onPressed: _record,
              icon: const Icon(Icons.mic_none),
              label: const Text('Sprechen statt tippen'),
            ),
          ),
        FormText(
          key: const Key('story-text'),
          controller: _text,
          label: _sound == null
              ? 'Deine Geschichte'
              : 'Ein paar Worte dazu (freiwillig)',
          helper: _inBook ? null : 'Namen anderer lässt du besser weg.',
          maxLength: Story.maxText,
          lines: 16,
          onChanged: _changed,
        ),
        const Heading(
          'Fotos (freiwillig)',
          hint:
              'Wer darauf zu sehen ist, sollte einverstanden sein. Den '
              'Aufnahmeort entfernt Simul.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (i, image) in _images.indexed)
              _Thumbnail(
                host: store.host,
                image: image,
                onRemove: () => setState(() => _images.removeAt(i)),
              ),
            if (_images.length < Story.maxImages)
              OutlinedButton.icon(
                key: const Key('story-photos'),
                onPressed: _addPhotos,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Fotos wählen'),
              ),
          ],
        ),
        if (_inBook) ...[
          const Heading('Wann war das?', hint: 'Freiwillig, ordnet das Buch'),
          Picker<Chapter>(
            label: 'Lebensabschnitt',
            values: Chapter.values,
            value: _chapter,
            show: (chapter) => chapter.label,
            none: 'Weiteres',
            onChanged: (chapter) => setState(() => _chapter = chapter),
          ),
          FormText(
            key: const Key('story-year'),
            controller: _year,
            label: 'Jahr, ungefähr',
            maxLength: 4,
            number: true,
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (widget.entry == null) ...[
          const Heading('Wohin?'),
          Choices<String?>(
            values: [null, for (final board in store.boards) board.id],
            selected: (id) => id == _circle,
            label: (id) =>
                id == null ? 'Mein Lebensbuch' : store.board(id)?.name ?? '',
            icon: (id) => id == null
                ? Icons.auto_stories_outlined
                : Icons.diversity_1_outlined,
            keyOf: (id) => Key('to-${id ?? 'book'}'),
            onTap: (id) => setState(() => _circle = id),
          ),
        ],
        const SizedBox(height: 8),
        Notice(
          key: const Key('story-audience'),
          icon: _inBook ? Icons.lock_outline : Icons.groups_outlined,
          text: _audience,
        ),
      ],
    ),
  );
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.host,
    required this.image,
    required this.onRemove,
  });

  final PluginHost host;
  final CardImage image;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 104,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(context.skin.controlRadius),
          child: switch (image) {
            NewImage(:final bytes) => Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: 400,
              errorBuilder: (_, _, _) =>
                  const NoPicture(icon: Icons.broken_image_outlined),
            ),
            final PluginImage sent => host.picture(sent),
          },
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton.filledTonal(
            tooltip: 'Foto entfernen',
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    ),
  );
}
