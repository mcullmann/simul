import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'status.dart';

/// Setzt oder entfernt den eigenen Status.
Future<void> showStatusDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _StatusDialog());

const _presets = [
  ('⛔', 'Beschäftigt'),
  ('📅', 'In einer Besprechung'),
  ('🏠', 'Homeoffice'),
  ('🚗', 'Unterwegs'),
  ('🤒', 'Krank'),
  ('🌴', 'Urlaub'),
];

enum _Until {
  open('Bis ich ihn ändere'),
  hour('Eine Stunde'),
  fourHours('Vier Stunden'),
  today('Heute');

  const _Until(this.label);

  final String label;

  DateTime? end(DateTime now) => switch (this) {
    open => null,
    hour => now.add(const Duration(hours: 1)),
    fourHours => now.add(const Duration(hours: 4)),
    today => DateTime(now.year, now.month, now.day + 1),
  };
}

class _StatusDialog extends ConsumerStatefulWidget {
  const _StatusDialog();

  @override
  ConsumerState<_StatusDialog> createState() => _StatusDialogState();
}

class _StatusDialogState extends ConsumerState<_StatusDialog> {
  final _text = EmojiTextController();
  String _emoji = '';
  _Until _until = _Until.open;
  bool _set = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final own = ref.read(sessionProvider).value?.userId;
    final status = own == null ? null : ref.read(statusProvider(own)).value;
    if (status != null) {
      _emoji = status.emoji;
      _text.text = status.text;
      _set = true;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save(String emoji, String text, DateTime? until) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await changeStatus(ref, emoji: emoji, text: text, until: until);
      if (mounted) Navigator.of(context).pop();
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  void _submit() {
    final text = _text.text.trim();
    if (_emoji.isEmpty && text.isEmpty) return;
    _save(_emoji, text, _until.end(DateTime.now()));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AlertDialog(
      title: const Text('Status'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('status-text'),
                controller: _text,
                autofocus: true,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Was machst du gerade?',
                  prefixIcon: IconButton(
                    key: const Key('status-emoji'),
                    tooltip: 'Emoji wählen',
                    onPressed: () => showEmojiPicker(
                      context,
                      onPick: (emoji) => setState(() => _emoji = emoji),
                    ),
                    icon: _emoji.isEmpty
                        ? const Icon(Icons.add_reaction_outlined)
                        : EmojiText(
                            _emoji,
                            style: const TextStyle(fontSize: 20),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (emoji, text) in _presets)
                    ActionChip(
                      key: Key('status-preset-$text'),
                      label: EmojiText('$emoji $text'),
                      onPressed: () => setState(() {
                        _emoji = emoji;
                        _text.text = text;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<_Until>(
                key: const Key('status-until'),
                initialValue: _until,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Wie lange'),
                items: [
                  for (final u in _Until.values)
                    DropdownMenuItem(value: u, child: Text(u.label)),
                ],
                onChanged: (value) => setState(() => _until = value ?? _until),
              ),
              const SizedBox(height: 12),
              Text(
                'Der Status steht in deinem Profil. Lesen kann ihn jeder, der '
                'deine Matrix-ID kennt, nicht nur deine Kontakte.',
                style: TextStyle(color: skin.textMuted, fontSize: 12),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error, style: TextStyle(color: skin.danger)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (_set)
          TextButton(
            key: const Key('status-remove'),
            onPressed: _busy ? null : () => _save('', '', null),
            child: const Text('Entfernen'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('status-submit'),
          onPressed: _busy ? null : _submit,
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
