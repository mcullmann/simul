import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../files/file_drop.dart';
import '../skin/skin.dart';
import 'forum_providers.dart';

/// Fragt nach Titel, Text, Link und Bild oder Video und stellt den Beitrag ins Forum. Mit
/// [editing] ändert er einen eigenen, dessen Anhang bleibt.
Future<void> showPostDialog(
  BuildContext context,
  String roomId, {
  MessageInfo? editing,
}) => showDialog<void>(
  context: context,
  // Ein Klick daneben soll keinen langen Text kosten.
  barrierDismissible: false,
  builder: (_) => _PostDialog(roomId: roomId, editing: editing),
);

const _maxTitle = 300;

class _PostDialog extends ConsumerStatefulWidget {
  const _PostDialog({required this.roomId, this.editing});

  final String roomId;
  final MessageInfo? editing;

  @override
  ConsumerState<_PostDialog> createState() => _PostDialogState();
}

class _PostDialogState extends ConsumerState<_PostDialog> {
  final _title = EmojiTextController();
  final _text = EmojiTextController();
  final _link = TextEditingController();
  PickedFile? _media;
  String? _topic;
  bool _spoiler = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.editing?.post case final post?) {
      _title.text = post.title;
      _text.text = post.textBody;
      _link.text = post.link ?? '';
      _topic = post.topic;
      _spoiler = post.spoiler;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final service = ref.read(fileServiceProvider);
    final files = service.hasGallery
        ? await service.pickMedia()
        : await service.pickFiles();
    if (files.isEmpty || !mounted) return;
    _take(files.first);
  }

  void _take(PickedFile file) {
    // Ohne Maße ist es kein Bild, das Simul lesen kann. Ein Video kann trotzdem
    // bei den anderen laufen.
    final fits = file.width != null || file.isVideo;
    setState(() {
      _media = fits ? file : _media;
      _error = fits ? null : 'Das ist kein Bild und kein Video';
    });
  }

  Future<void> _submit() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Der Titel fehlt');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final link = _link.text.trim();
    final post = PostInfo(
      title: _title.text.trim(),
      textBody: _text.text.trim(),
      link: link.isEmpty ? null : link,
      topic: _topic,
      spoiler: _spoiler,
    );
    final core = ref.read(coreProvider);
    try {
      if (widget.editing case final message?) {
        await core.editPost(widget.roomId, message.eventId!, post);
      } else {
        await core.sendPost(widget.roomId, post, media: _media);
      }
      if (mounted) Navigator.of(context).pop();
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final editing = widget.editing != null;
    final topics = {
      ...?ref
          .watch(forumProvider(widget.roomId.split('|').first))
          .value
          ?.topics,
      // Ein Thema, das es nicht mehr gibt, soll beim Bearbeiten bleiben.
      ?_topic,
    };
    final dialog = AlertDialog(
      title: Text(editing ? 'Beitrag bearbeiten' : 'Neuer Beitrag'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('post-title'),
                controller: _title,
                autofocus: true,
                maxLength: _maxTitle,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Titel'),
              ),
              const SizedBox(height: 4),
              TextField(
                key: const Key('post-text'),
                controller: _text,
                minLines: 5,
                maxLines: 12,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Text (freiwillig)',
                  helperText: '**fett**, *kursiv*, - Aufzählung, > Zitat',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('post-link-input'),
                controller: _link,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Link (freiwillig)',
                  hintText: 'https://',
                ),
              ),
              if (topics.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final topic in topics)
                      ChoiceChip(
                        key: Key('topic-$topic'),
                        label: EmojiText(topic),
                        selected: topic == _topic,
                        onSelected: (chosen) =>
                            setState(() => _topic = chosen ? topic : null),
                      ),
                  ],
                ),
              ],
              CheckboxListTile(
                key: const Key('post-spoiler'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _spoiler,
                onChanged: (value) => setState(() => _spoiler = value!),
                title: const Text('Spoiler: Inhalt erst auf Klick zeigen'),
              ),
              if (!editing) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      key: const Key('post-image'),
                      onPressed: _busy ? null : _pick,
                      icon: const Icon(Icons.image_outlined),
                      label: Text(
                        _media == null ? 'Bild oder Video' : 'Andere Datei',
                      ),
                    ),
                    if (_media case final media?) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          media.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: skin.textMuted),
                        ),
                      ),
                      IconButton(
                        key: const Key('post-image-remove'),
                        tooltip: 'Weglassen',
                        onPressed: () => setState(() => _media = null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ],
                ),
              ],
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    key: const Key('post-error'),
                    style: TextStyle(color: skin.danger),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('post-submit'),
          onPressed: _busy ? null : _submit,
          child: Text(editing ? 'Speichern' : 'Veröffentlichen'),
        ),
      ],
    );
    if (editing || _busy) return dialog;
    return FileDrop(
      hint: 'Zum Anhängen loslassen',
      onFiles: (files) => _take(files.first),
      child: dialog,
    );
  }
}
