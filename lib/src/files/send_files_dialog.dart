import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/file_service.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';

/// Zeigt, was gleich gesendet wird, und fragt nach einem Text dazu. Hineinziehen
/// und Einfügen geht schnell daneben, deshalb geht nichts ungefragt hinaus.
/// Liefert den Text oder `null`, wenn der Nutzer abbricht.
Future<String?> showSendFilesDialog(
  BuildContext context,
  List<PickedFile> files,
) => showDialog<String>(
  context: context,
  builder: (_) => _SendFilesDialog(files: files),
);

class _SendFilesDialog extends ConsumerStatefulWidget {
  const _SendFilesDialog({required this.files});

  final List<PickedFile> files;

  @override
  ConsumerState<_SendFilesDialog> createState() => _SendFilesDialogState();
}

class _SendFilesDialogState extends ConsumerState<_SendFilesDialog> {
  final _caption = EmojiTextController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _send() => Navigator.of(context).pop(_caption.text.trim());

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    return AlertDialog(
      title: Text(
        files.length == 1 ? 'Datei senden?' : '${files.length} Dateien senden?',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (files.length == 1 && files.single.isImage)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _Picture(files.single),
                    ),
                  ),
                )
              else
                for (final file in files) _FileLine(file),
              const SizedBox(height: 8),
              TextField(
                key: const Key('send-files-caption'),
                controller: _caption,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Text dazu (freiwillig)',
                ),
                onSubmitted: (_) => _send(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('send-files'),
          onPressed: _send,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}

class _FileLine extends StatelessWidget {
  const _FileLine(this.file);

  final PickedFile file;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox.square(
              dimension: 40,
              child: file.isImage || file.preview != null
                  ? _Picture(file, fit: BoxFit.cover)
                  : ColoredBox(color: skin.surfaceRaised, child: _icon(skin)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.text),
            ),
          ),
        ],
      ),
    );
  }

  Widget _icon(SkinTokens skin) => Icon(
    file.isVideo ? Icons.movie_outlined : Icons.insert_drive_file_outlined,
    color: skin.textMuted,
  );
}

class _Picture extends StatelessWidget {
  const _Picture(this.file, {this.fit = BoxFit.contain});

  final PickedFile file;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    Widget broken(_, _, _) =>
        Icon(Icons.broken_image_outlined, color: context.skin.textMuted);
    return switch (file.preview) {
      final preview? => Image.memory(
        preview.jpeg,
        fit: fit,
        errorBuilder: broken,
      ),
      // Große Fotos nicht in voller Auflösung in den Speicher holen.
      null => Image.file(
        File(file.path),
        fit: fit,
        cacheWidth: 840,
        errorBuilder: broken,
      ),
    };
  }
}
