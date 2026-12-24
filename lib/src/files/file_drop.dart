import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/on_top.dart';
import '../core/file_service.dart';
import '../skin/skin.dart';
import 'send_files_dialog.dart';

/// Sendet [files]. Der Text gehört unter die erste Datei.
typedef SendFiles = Future<void> Function(
  List<PickedFile> files, {
  String? caption,
});

/// Nimmt Dateien an, die jemand auf [child] zieht. Am Handy gibt es das nicht.
class FileDrop extends ConsumerStatefulWidget {
  const FileDrop({
    super.key,
    required this.onFiles,
    required this.child,
    this.hint = 'Zum Senden loslassen',
  });

  /// Bekommt nur Dateien, keine Ordner, und mindestens eine.
  final void Function(List<PickedFile> files) onFiles;
  final Widget child;
  final String hint;

  @override
  ConsumerState<FileDrop> createState() => _FileDropState();
}

class _FileDropState extends ConsumerState<FileDrop> {
  bool _over = false;

  Future<void> _onDone(DropDoneDetails details) async {
    // Fenster liegen im äußeren Navigator, `enable` sieht nur den inneren.
    if (!isOnTop(context)) return;
    final messenger = ScaffoldMessenger.of(context);
    final files = await ref.read(fileServiceProvider).fromPaths([
      for (final item in details.files) item.path,
    ]);
    if (!mounted) return;
    if (files.isNotEmpty) return widget.onFiles(files);
    if (details.files.isEmpty) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Senden lassen sich nur einzelne Dateien')),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform
        case TargetPlatform.android ||
            TargetPlatform.iOS ||
            TargetPlatform.fuchsia) {
      return widget.child;
    }
    final skin = context.skin;
    return DropTarget(
      // Unter einem Dialog oder einer anderen Seite soll nichts landen.
      enable: ModalRoute.isCurrentOf(context) ?? true,
      onDragEntered: (_) => setState(() => _over = isOnTop(context)),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (details) => unawaited(_onDone(details)),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_over)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  key: const Key('drop-hint'),
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: skin.surface.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(skin.cardRadius),
                    border: Border.all(color: skin.accent, width: 2),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.file_upload_outlined,
                          size: 40,
                          color: skin.accent,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.hint,
                          style: TextStyle(
                            color: skin.text,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fragt nach und sendet dann, was hineingezogen oder eingefügt wurde.
Future<void> confirmFiles(
  BuildContext context,
  FileService service,
  List<PickedFile> files,
  SendFiles send,
) async {
  final caption = await showSendFilesDialog(context, files);
  if (caption != null) {
    await send(files, caption: caption.isEmpty ? null : caption);
  }
  for (final file in files) {
    await service.discard(file);
  }
}

/// Bietet Dateien aus der Zwischenablage zum Senden an. `false` heißt: Dort
/// liegt nur Text, den das Eingabefeld selbst einfügt.
Future<bool> pasteFiles(
  BuildContext context,
  FileService service,
  SendFiles send,
) async {
  final files = await service.fromClipboard();
  if (files.isEmpty) return false;
  if (context.mounted) await confirmFiles(context, service, files, send);
  return true;
}
