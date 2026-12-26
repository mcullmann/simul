import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'answer.dart';
import 'parts.dart';
import 'pictures.dart';
import 'question.dart';
import 'safety.dart';
import 'store.dart';

/// Das Eingabefeld unter einer Frage.
class Composer extends StatefulWidget {
  const Composer({super.key, required this.store, required this.entry});

  final AskStore store;
  final Entry<Question> entry;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _text = TextEditingController();
  List<CardImage> _images = const [];
  bool _asks = false;
  bool _busy = false;

  Entry<Question> get _entry => widget.entry;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      showNote(context, 'Schreib ein paar Worte dazu.');
      return;
    }
    if (!await checkPersonal(context, text) || !mounted) return;
    setState(() => _busy = true);
    final done = await attempt(
      context,
      () => widget.store.answer(
        _entry,
        text,
        // Wer selbst fragt, ergänzt. Abschließen ist ein eigener Schritt.
        asks: _asks || _entry.isOwn,
        images: _images,
      ),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!done) return;
      _text.clear();
      _images = const [];
      _asks = false;
    });
  }

  Future<void> _pick() async {
    final images = await addPictures(
      context,
      widget.store.host,
      _images,
      max: Answer.maxImages,
    );
    if (mounted) setState(() => _images = images);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final writing = _text.text.trim().isNotEmpty || _images.isNotEmpty;
    return Material(
      color: skin.background,
      shape: Border(top: BorderSide(color: skin.divider)),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => ConstrainedBox(
            // Bei großer Schrift und offener Tastatur bleibt die Frage sichtbar.
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .5,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: sideMargin(box.maxWidth, 680),
                vertical: 10,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (writing && !_entry.isOwn)
                    Choices(
                      values: const [false, true],
                      selected: (asks) => asks == _asks,
                      label: (asks) => asks ? 'Rückfrage' : 'Antwort',
                      keyOf: (asks) => Key('answer-asks-$asks'),
                      onTap: (asks) => setState(() => _asks = asks),
                    ),
                  PickedPictures(
                    host: widget.store.host,
                    images: _images,
                    showsPapers: showsPapers(_entry.value.topic),
                    onChanged: (images) => setState(() => _images = images),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        key: const Key('answer-picture'),
                        tooltip: 'Bild dazu',
                        onPressed: _busy ? null : _pick,
                        icon: const Icon(Icons.add_a_photo_outlined),
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('answer-text'),
                          controller: _text,
                          minLines: 1,
                          maxLines: 6,
                          maxLength: Answer.maxText,
                          buildCounter: (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: _entry.isOwn
                                ? 'Etwas ergänzen'
                                : 'Antwort schreiben',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        key: const Key('answer-send'),
                        tooltip: 'Senden',
                        onPressed: _busy || !writing ? null : _send,
                        icon: const Icon(Icons.send_outlined),
                      ),
                    ],
                  ),
                  if (writing) Reach(widget.store.board(_entry.boardId)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
