import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'check.dart';
import 'edit_fact.dart';
import 'note.dart';
import 'store.dart';

/// Wer sich einem Zettel angeschlossen hat, als Satz.
String joinedBy(NoteType type, List<Entry<Object>> echoes) => switch ((
  type,
  echoes,
)) {
  (NoteType.need, [final only]) =>
    only.isOwn ? 'Du willst helfen' : '${shortName(only.sender)} will helfen',
  (NoteType.need, _) => 'Wollen helfen: ${namesOf(echoes)}',
  _ => '${type.echo}: ${namesOf(echoes)}',
};

/// Wer dabei ist, mit Namen statt mit einer Zahl.
String namesOf(List<Entry<Object>> echoes) {
  final names = [
    for (final echo in echoes) echo.isOwn ? 'du' : shortName(echo.sender),
  ];
  return names.length <= 4
      ? names.join(', ')
      : '${names.take(3).join(', ')} und weitere';
}

/// Bilder untereinander. Antippen zeigt sie groß.
class Pictures extends StatelessWidget {
  const Pictures({super.key, required this.host, required this.images});

  final PluginHost host;
  final List<PluginImage> images;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      for (final image in images)
        ClipRRect(
          borderRadius: BorderRadius.circular(context.skin.cardRadius),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Semantics(
              button: true,
              label: 'Bild vergrößern',
              child: InkWell(
                onTap: () => openPage<void>(
                  context,
                  Scaffold(
                    appBar: AppBar(),
                    body: InteractiveViewer(
                      maxScale: 6,
                      child: SizedBox.expand(
                        child: host.picture(image, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
                child: host.picture(image),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Die Antworten unter einem Zettel und das Feld für eine neue.
class Replies extends StatefulWidget {
  const Replies({
    super.key,
    required this.store,
    required this.note,
    required this.open,
  });

  final NeighborStore store;
  final Entry<Note> note;

  /// Ob noch geantwortet werden kann.
  final bool open;

  @override
  State<Replies> createState() => _RepliesState();
}

class _RepliesState extends State<Replies> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final board = widget.store.board(widget.note.boardId);
    if (text.isEmpty || board == null || _busy) return;
    setState(() => _busy = true);
    if (await checkForAll(context, board, text) && mounted) {
      final done = await attempt(
        context,
        () => widget.store.reply(widget.note, text),
      );
      if (done && mounted) _text.clear();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final store = widget.store;
    final replies = store.replies(widget.note);
    if (replies.isEmpty && !widget.open) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Antworten', hint: 'Die ganze Nachbarschaft liest mit.'),
        for (final reply in replies)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                store.host.avatar(reply.sender, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Facts([
                        reply.isOwn ? 'Du' : shortName(reply.sender),
                        showAgo(reply.since),
                      ]),
                      const SizedBox(height: 2),
                      SelectableText(
                        reply.value.text,
                        style: TextStyle(color: skin.text, height: 1.4),
                      ),
                      if (widget.note.isOwn &&
                          widget.note.value.type == NoteType.ask)
                        TextButton(
                          key: Key('reply-keep-${reply.id}'),
                          onPressed: () => openPage<bool>(
                            context,
                            EditFact(
                              store: store,
                              draft: Fact(
                                type: FactType.tip,
                                title: '',
                                text: reply.value.text,
                              ),
                              boardId: reply.boardId,
                            ),
                          ),
                          child: const Text('Unter „Gut zu wissen“ merken'),
                        ),
                    ],
                  ),
                ),
                CardMenu(
                  host: store.host,
                  onRemove: store.removeCard,
                  card: reply.card,
                  moderates: store.moderates(reply.boardId),
                ),
              ],
            ),
          ),
        if (widget.open)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              key: const Key('reply-text'),
              controller: _text,
              maxLength: Reply.maxText,
              minLines: 1,
              maxLines: 5,
              buildCounter: (
                _, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
              decoration: InputDecoration(
                labelText: 'Für alle antworten',
                suffixIcon: IconButton(
                  key: const Key('reply-send'),
                  tooltip: 'Senden',
                  onPressed: _busy ? null : _send,
                  icon: const Icon(Icons.send_outlined),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
