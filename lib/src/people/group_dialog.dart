import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';

/// Fragt nach Name und Leuten und legt die Gruppe an. Liefert ihre Raum-ID.
Future<String?> showGroupDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _GroupDialog());

class _GroupDialog extends ConsumerStatefulWidget {
  const _GroupDialog();

  @override
  ConsumerState<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends ConsumerState<_GroupDialog> {
  final _name = EmojiTextController();
  final _people = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _people.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Der Name fehlt');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final people = {
      for (final id in _people.text.split(RegExp(r'[\s,;]+')))
        if (id.isNotEmpty) id,
    };
    try {
      final id = await ref
          .read(coreProvider)
          .createGroup(_name.text.trim(), people.toList());
      if (mounted) Navigator.pop(context, id);
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Neue Gruppe'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('group-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('group-people'),
              controller: _people,
              autocorrect: false,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Matrix-IDs (freiwillig)',
                hintText: '@bert:server.de @clara:server.de',
                helperText: 'Weitere kannst du später einladen.',
              ),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error,
                  key: const Key('group-error'),
                  style: TextStyle(color: context.skin.danger),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('group-submit'),
        onPressed: _busy ? null : _submit,
        child: const Text('Anlegen'),
      ),
    ],
  );
}
