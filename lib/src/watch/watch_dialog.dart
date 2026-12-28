import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/format.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../together/program.dart' show textIn;
import '../together/together.dart';
import 'watch.dart';

/// Fragt, was zusammen laufen soll, und stellt die Karte in den Chat.
Future<void> startWatching(BuildContext context, String roomId) =>
    openPage<void>(context, _WatchSetUp(roomId: roomId));

final _mediaProvider = FutureProvider.autoDispose
    .family<List<SharedFileInfo>, String>((ref, roomId) async {
      final files = await ref.watch(coreProvider).sharedFiles(roomId);
      return [
        for (final file in files)
          if (_isVideo(file) || _isMusic(file)) file,
      ];
    });

bool _isVideo(SharedFileInfo file) => file.kind == MessageKind.video;

bool _isMusic(SharedFileInfo file) =>
    file.kind != MessageKind.voice &&
    ((file.attachment.mime?.startsWith('audio/') ?? false) ||
        const {
          'mp3',
          'm4a',
          'ogg',
          'opus',
          'flac',
          'wav',
        }.contains(file.attachment.name.split('.').last.toLowerCase()));

class _WatchSetUp extends ConsumerStatefulWidget {
  const _WatchSetUp({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_WatchSetUp> createState() => _WatchSetUpState();
}

class _WatchSetUpState extends ConsumerState<_WatchSetUp> {
  final _title = EmojiTextController();

  /// In der Reihenfolge, in der sie laufen sollen.
  final _chosen = <SharedFileInfo>[];
  bool _own = false;
  bool _video = true;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String? get _ownTitle => textIn(_title.text, 80);

  bool get _ready => _own ? _ownTitle != null : _chosen.isNotEmpty;

  Future<void> _start() async {
    final items = _own
        ? [WatchItem(name: _ownTitle!, video: _video)]
        : [
            for (final file in _chosen)
              WatchItem(
                name: file.attachment.name,
                video: _isVideo(file),
                eventId: file.eventId,
                mime: file.attachment.mime,
              ),
          ];
    final title =
        _ownTitle ??
        (items.any((i) => i.video)
            ? 'Gemeinsam schauen'
            : 'Gemeinsam Musik hören');
    setState(() => _busy = true);
    final done = await tryCore(
      context,
      () => ref
          .read(coreProvider)
          .startTogether(
            widget.roomId,
            TogetherInfo(
              kind: watchKind,
              title: title,
              data: jsonEncode({
                'items': [for (final item in items) item.toJson()],
              }),
            ),
            '$title\n(Zum Mitmachen braucht es Simul.)',
          ),
    );
    if (!mounted) return;
    if (done) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.skin.background,
    appBar: AppBar(title: const Text('Gemeinsam schauen oder hören')),
    body: Column(
      children: [
        Expanded(
          child: PageList(
            children: [
              Segments<bool>(
                values: const [false, true],
                selected: _own,
                label: (own) => own ? 'Jeder hat die Datei' : 'Aus dem Chat',
                keyOf: (own) => Key('watch-own-$own'),
                onSelected: (own) => setState(() => _own = own),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('watch-title'),
                controller: _title,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: _own ? 'Titel' : 'Titel (freiwillig)',
                  hintText: 'Filmabend',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              if (_own) ..._ownFields() else _files(),
            ],
          ),
        ),
        BottomActions(
          note: _own || _chosen.isEmpty ? null : '${_chosen.length} gewählt',
          primary: FilledButton(
            key: const Key('watch-create'),
            onPressed: _ready && !_busy ? _start : null,
            child: const Text('In den Chat stellen'),
          ),
        ),
      ],
    ),
  );

  List<Widget> _ownFields() => [
    Choices<bool>(
      values: const [true, false],
      selected: (v) => v == _video,
      label: (v) => v ? 'Film' : 'Musik',
      onTap: (v) => setState(() => _video = v),
    ),
    const SizedBox(height: 12),
    const Notice(
      text:
          'Für lange Filme: Jeder öffnet die eigene Datei. Übertragen wird nur, '
          'an welcher Stelle ihr seid.',
    ),
  ];

  Widget _files() => ref
      .watch(_mediaProvider(widget.roomId))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Text('$error'),
        data: (files) {
          if (files.isEmpty) {
            return const Notice(
              text:
                  'In diesem Chat liegt noch kein Video und keine Musik. '
                  'Schick die Datei zuerst in den Chat.',
            );
          }
          return Column(children: [for (final file in files) _file(file)]);
        },
      );

  Widget _file(SharedFileInfo file) {
    final skin = context.skin;
    final place = _chosen.indexWhere((f) => f.eventId == file.eventId);
    return Panel(
      key: Key('watch-file-${file.eventId}'),
      onTap: () => setState(
        () => place < 0
            ? _chosen.length < maxWatchItems
                  ? _chosen.add(file)
                  : null
            : _chosen.removeAt(place),
      ),
      child: Row(
        children: [
          Icon(
            _isVideo(file) ? Icons.movie_outlined : Icons.music_note_outlined,
            size: 22,
            color: skin.textMuted,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  file.attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.text),
                ),
                Facts([
                  file.senderName ?? file.sender,
                  if (file.attachment.durationMs case final ms?)
                    length(Duration(milliseconds: ms.toInt())),
                ]),
              ],
            ),
          ),
          if (place >= 0) Tag('${place + 1}', strong: true),
        ],
      ),
    );
  }
}
