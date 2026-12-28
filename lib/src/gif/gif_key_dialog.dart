import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'gif_service.dart';

/// Fragt nach dem KLIPY-Schlüssel. Wahr, wenn sich etwas geändert hat.
Future<bool> showGifKeyDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _GifKeyDialog(),
    ) ??
    false;

class _GifKeyDialog extends ConsumerStatefulWidget {
  const _GifKeyDialog();

  @override
  ConsumerState<_GifKeyDialog> createState() => _GifKeyDialogState();
}

class _GifKeyDialogState extends ConsumerState<_GifKeyDialog> {
  final _key = TextEditingController();
  bool _stored = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final store = await ref.read(gifKeyStoreProvider.future);
    final value = await store.read();
    // Der vorhandene Schlüssel wird nicht angezeigt.
    if (mounted) setState(() => _stored = value?.isNotEmpty ?? false);
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _key.text.trim();
    if (value.isEmpty) return;
    final store = await ref.read(gifKeyStoreProvider.future);
    await store.write(value);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _remove() async {
    final store = await ref.read(gifKeyStoreProvider.future);
    await store.delete();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('KLIPY-Schlüssel'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Den Schlüssel gibt es nach der Anmeldung auf '
            'partner.klipy.com. Er bleibt auf diesem Gerät. Die Suche schickt '
            'deine Suchworte an KLIPY, nicht aber dein Konto oder den Chat.',
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('gif-key'),
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            autofocus: true,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              hintText: _stored ? 'Neuer Schlüssel' : 'Schlüssel',
              helperText: _stored ? 'Es ist schon einer eingetragen.' : null,
            ),
          ),
        ],
      ),
    ),
    actions: [
      if (_stored)
        TextButton(
          key: const Key('gif-key-remove'),
          onPressed: _remove,
          child: const Text('Entfernen'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('gif-key-save'),
        onPressed: _save,
        child: const Text('Speichern'),
      ),
    ],
  );
}
