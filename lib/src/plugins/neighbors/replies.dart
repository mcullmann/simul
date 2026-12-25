import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';
import 'store.dart';

/// Wer dabei ist, mit Namen statt mit einer Zahl.
String namesOf(List<Entry<String>> echoes) {
  final names = [
    for (final echo in echoes) echo.isOwn ? 'du' : shortName(echo.sender),
  ];
  return names.length <= 4
      ? names.join(', ')
      : '${names.take(3).join(', ')} und weitere';
}

/// Klingt danach, dass eine Wohnung gerade leer steht.
final _away = RegExp(
  r'(im urlaub|verreist|nicht (zu hause|da)|wohnung.{0,20}leer)',
);

/// Fragt nach, bevor etwas Heikles an alle geht. `true`: weitermachen.
Future<bool> checkForAll(
  BuildContext context,
  PluginBoard board,
  String text,
) async {
  // Im geschlossenen Haus sind Hausnummern und Namen normal.
  if (board.access != BoardAccess.closed) {
    if (!await checkPersonal(context, text)) return false;
    if (!context.mounted) return false;
  }
  if (!_away.hasMatch(text.toLowerCase()) || board.members <= 5) return true;
  final sure = await confirm(
    context,
    title: 'Abwesenheit öffentlich machen?',
    text:
        'Das lesen ${board.members} Leute. Wer zum Blumengießen sucht, nennt '
        'die genauen Tage besser erst im Gespräch.',
    action: 'Trotzdem aufhängen',
  );
  return sure && context.mounted;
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
                    ],
                  ),
                ),
                CardMenu(
                  host: store.host,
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
