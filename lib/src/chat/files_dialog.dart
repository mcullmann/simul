import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'format.dart';

final _filesProvider = FutureProvider.autoDispose
    .family<List<SharedFileInfo>, String>(
      (ref, roomId) => ref.watch(coreProvider).sharedFiles(roomId),
    );

/// Zeigt Bilder und Dateien eines Chats. Liefert die Kennung der Nachricht,
/// zu der es gehen soll.
Future<String?> showFilesDialog(BuildContext context, String roomId) =>
    showDialog<String>(
      context: context,
      builder: (_) => _FilesDialog(roomId: roomId),
    );

class _FilesDialog extends ConsumerStatefulWidget {
  const _FilesDialog({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_FilesDialog> createState() => _FilesDialogState();
}

class _FilesDialogState extends ConsumerState<_FilesDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final files = ref.watch(_filesProvider(widget.roomId));
    return AlertDialog(
      title: const Text('Dateien und Bilder'),
      content: SizedBox(
        width: 440,
        height: 440,
        child: Column(
          children: [
            TextField(
              key: const Key('files-search'),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'Suchen',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: files.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('$error')),
                data: (all) {
                  final list = [
                    for (final f in all)
                      if (f.attachment.name.toLowerCase().contains(_query)) f,
                  ];
                  if (list.isEmpty) {
                    return EmptyHint(
                      icon: Icons.folder_open_outlined,
                      text: all.isEmpty
                          ? 'Noch keine Dateien'
                          : 'Nichts gefunden',
                    );
                  }
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, index) {
                      final file = list[index];
                      return ListTile(
                        key: Key('file-${file.eventId}'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: Icon(switch (file.kind) {
                          MessageKind.image => Icons.image_outlined,
                          MessageKind.video => Icons.movie_outlined,
                          _ => Icons.insert_drive_file_outlined,
                        }, color: skin.accent),
                        title: EmojiText(
                          file.attachment.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: skin.text),
                        ),
                        subtitle: EmojiText(
                          [
                            file.senderName ?? file.sender,
                            dayLabel(file.timestampMs),
                            if (file.attachment.size != null)
                              fileSize(file.attachment.size),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: skin.textMuted, fontSize: 13),
                        ),
                        onTap: () => Navigator.of(context).pop(file.eventId),
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Hier steht, was dieses Gerät schon geladen hat.',
              style: TextStyle(color: skin.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}
