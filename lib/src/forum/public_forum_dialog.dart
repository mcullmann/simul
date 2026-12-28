import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';

/// Legt ein Forum an, das jeder finden und lesen kann. Liefert seine Raum-ID.
Future<String?> showPublicForumDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (_) => const _PublicForumDialog(),
    );

class _PublicForumDialog extends ConsumerStatefulWidget {
  const _PublicForumDialog();

  @override
  ConsumerState<_PublicForumDialog> createState() => _PublicForumDialogState();
}

class _PublicForumDialogState extends ConsumerState<_PublicForumDialog> {
  final _name = EmojiTextController();
  final _about = EmojiTextController();
  bool _understood = false;

  /// Angelegt, aber nicht im Verzeichnis.
  PublicForumInfo? _unlisted;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final forum = await ref
          .read(coreProvider)
          .createPublicForum(_name.text.trim(), _about.text.trim());
      if (!mounted) return;
      if (forum.isListed) return Navigator.of(context).pop(forum.id);
      setState(() => _unlisted = forum);
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => switch (_unlisted) {
    final forum? => AlertDialog(
      title: const Text('Forum angelegt'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Dein Server nimmt es nicht in sein Verzeichnis auf. Andere '
              'finden es deshalb nur, wenn sie diese Adresse eingeben:',
            ),
            const SizedBox(height: 12),
            SelectableText(
              forum.address,
              key: const Key('public-forum-address'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const Key('public-forum-open'),
          onPressed: () => Navigator.of(context).pop(forum.id),
          child: const Text('Zum Forum'),
        ),
      ],
    ),
    null => _form(context),
  };

  Widget _form(BuildContext context) => AlertDialog(
    title: const Text('Öffentliches Forum'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('public-forum-name'),
              controller: _name,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Name', errorText: _error),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('public-forum-about'),
              controller: _about,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Worum geht es?',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              key: const Key('public-forum-understood'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              onChanged: (value) => setState(() => _understood = value!),
              title: const Text(
                'Jeder darf beitreten und alles lesen. Es ist nicht '
                'verschlüsselt, und dein Name steht dabei.',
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
        key: const Key('public-forum-submit'),
        onPressed: _busy || !_understood || _name.text.trim().isEmpty
            ? null
            : _submit,
        child: const Text('Anlegen'),
      ),
    ],
  );
}
