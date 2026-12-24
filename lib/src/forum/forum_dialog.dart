import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'forum_logic.dart';
import 'forum_providers.dart';

/// Worum es im Forum geht und welche Regeln gelten. Wer es leitet, kann beides
/// hier auch ändern.
Future<void> showForumDialog(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ForumDialog(roomId: roomId),
    );

class _ForumDialog extends ConsumerStatefulWidget {
  const _ForumDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_ForumDialog> createState() => _ForumDialogState();
}

class _ForumDialogState extends ConsumerState<_ForumDialog> {
  final _about = EmojiTextController();
  final _topics = EmojiTextController();
  final _rules = EmojiTextController();
  bool _editing = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _about.dispose();
    _topics.dispose();
    _rules.dispose();
    super.dispose();
  }

  void _edit(ForumInfo forum) {
    _about.text = forum.about;
    _topics.text = forum.topics.join('\n');
    _rules.text = forum.rules.join('\n');
    setState(() => _editing = true);
  }

  static List<String> _lines(String text) => [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(coreProvider)
          .setUpForum(
            widget.roomId,
            about: _about.text.trim(),
            topics: _lines(_topics.text),
            rules: _lines(_rules.text),
          );
      if (!mounted) return;
      ref.invalidate(forumProvider(widget.roomId));
      Navigator.of(context).pop();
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
    final forum = ref.watch(forumProvider(widget.roomId));
    final skin = context.skin;
    return AlertDialog(
      title: Text(_editing ? 'Forum einrichten' : 'Über dieses Forum'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: _editing
              ? _form(skin)
              : forum.when(
                  loading: () => const Center(
                    heightFactor: 2,
                    child: CircularProgressIndicator(),
                  ),
                  error: (error, _) => Text('$error'),
                  data: (forum) => _view(skin, forum),
                ),
        ),
      ),
      actions: [
        if (_editing) ...[
          TextButton(
            onPressed: _busy ? null : () => setState(() => _editing = false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('forum-save'),
            onPressed: _busy ? null : _save,
            child: const Text('Speichern'),
          ),
        ] else ...[
          if (forum.value case final info? when info.canManage)
            TextButton(
              key: const Key('forum-edit'),
              onPressed: () => _edit(info),
              child: const Text('Einrichten'),
            ),
          FilledButton(
            key: const Key('forum-close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Schließen'),
          ),
        ],
      ],
    );
  }

  Widget _view(SkinTokens skin, ForumInfo forum) {
    final points = pointsIn(
      ref.watch(messagesProvider(widget.roomId)).value ?? const [],
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EmojiText(
          forum.about.isEmpty ? 'Noch keine Beschreibung' : forum.about,
          style: forum.about.isEmpty ? TextStyle(color: skin.textMuted) : null,
        ),
        if (forum.address case final address?) ...[
          heading('Adresse'),
          SelectableText(address, key: const Key('forum-address')),
        ],
        if (forum.rules.isNotEmpty) ...[
          heading('Regeln'),
          for (final (i, rule) in forum.rules.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: EmojiText('${i + 1}. $rule'),
            ),
        ],
        if (forum.topics.isNotEmpty) ...[
          heading('Themen'),
          EmojiText(forum.topics.join(', ')),
        ],
        if (points.isNotEmpty) ...[
          heading('Punkte'),
          for (final p in points.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: EmojiText(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${p.points}',
                    key: Key('points-${p.userId}'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          Text(
            'Stimmen dafür minus dagegen, für alles, was hier schon geladen '
            'ist.',
            style: TextStyle(color: skin.textMuted, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _form(SkinTokens skin) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 6),
      for (final (key, controller, label, help) in [
        ('forum-about-input', _about, 'Beschreibung', null),
        ('forum-topics-input', _topics, 'Themen', 'Eines je Zeile, bis zu 20'),
        ('forum-rules-input', _rules, 'Regeln', 'Eine je Zeile, bis zu 15'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: Key(key),
            controller: controller,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: label,
              helperText: help,
              alignLabelWithHint: true,
            ),
          ),
        ),
      Text(
        'Beschreibung, Themen und Regeln kann der Server lesen, auch wenn das '
        'Forum verschlüsselt ist.',
        style: TextStyle(color: skin.textMuted, fontSize: 12),
      ),
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            error,
            key: const Key('forum-error'),
            style: TextStyle(color: skin.danger),
          ),
        ),
    ],
  );
}
