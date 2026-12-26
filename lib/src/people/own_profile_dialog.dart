import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'people.dart';
import 'pictures.dart';

/// Eigener Name, eigenes Bild und wen man blockiert hat. Mit [area] für das
/// eigene Konto dieses Bereichs.
Future<void> showOwnProfileDialog(BuildContext context, {String? area}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _OwnProfileDialog(area: area),
    );

class _OwnProfileDialog extends ConsumerStatefulWidget {
  const _OwnProfileDialog({this.area});

  final String? area;

  @override
  ConsumerState<_OwnProfileDialog> createState() => _OwnProfileDialogState();
}

class _OwnProfileDialogState extends ConsumerState<_OwnProfileDialog> {
  final _name = EmojiTextController();
  bool _filled = false;
  bool _busy = false;
  String? _note;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<Object?> Function() action, String? done) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    String? error;
    Object? result;
    try {
      result = await action();
    } on CoreException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    ref.invalidate(profileProvider(widget.area));
    ref.invalidate(blockedProvider(widget.area));
    setState(() {
      _busy = false;
      _failed = error != null;
      _note = error ?? (result == false ? null : done);
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final core = ref.read(coreProvider);
    final loaded = ref.watch(profileProvider(widget.area));
    final profile = loaded.value;
    final blocked = ref.watch(blockedProvider(widget.area)).value ?? const [];
    if (profile != null && !_filled) {
      _filled = true;
      _name.text = profile.name ?? '';
    }

    return AlertDialog(
      title: Text(
        widget.area == null ? 'Mein Profil' : 'Profil in diesem Bereich',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (profile == null)
                loaded.hasError
                    ? Text('${loaded.error}')
                    : const Center(child: CircularProgressIndicator())
              else ...[
                Row(
                  children: [
                    NameAvatar(
                      name: profile.name ?? profile.userId,
                      picture: profile.picture,
                      size: 72,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        children: [
                          TextButton(
                            key: const Key('profile-picture'),
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    () => pickPicture(
                                      ref,
                                      (path) => core.setOwnPicture(
                                        path,
                                        area: widget.area,
                                      ),
                                    ),
                                    'Bild gespeichert',
                                  ),
                            child: const Text('Bild ändern'),
                          ),
                          if (profile.picture != null)
                            TextButton(
                              key: const Key('profile-picture-remove'),
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => core.setOwnPicture(
                                        null,
                                        area: widget.area,
                                      ),
                                      'Bild entfernt',
                                    ),
                              child: const Text('Entfernen'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('profile-name'),
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Anzeigename',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('profile-save'),
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => core.setDisplayName(
                                _name.text,
                                area: widget.area,
                              ),
                              'Name gespeichert',
                            ),
                      child: const Text('Speichern'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  profile.userId,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  'Name und Bild sind nicht verschlüsselt: Jeder, der deine '
                  'Matrix-ID kennt, und die Server können sie sehen.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
              if (_note case final note?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    note,
                    key: const Key('profile-note'),
                    style: TextStyle(color: _failed ? skin.danger : skin.text),
                  ),
                ),
              if (blocked.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  'BLOCKIERT',
                  style: TextStyle(
                    color: skin.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                for (final userId in blocked)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(userId),
                    trailing: TextButton(
                      key: Key('unblock-$userId'),
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => core.setBlocked(
                                userId,
                                false,
                                area: widget.area,
                              ),
                              null,
                            ),
                      child: const Text('Aufheben'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('profile-done'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
