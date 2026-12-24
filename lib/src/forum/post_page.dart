import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../chat/mentions.dart';
import '../chat/message_view.dart';
import '../chat/rich_text.dart';
import '../chat/text_format.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../files/file_drop.dart';
import '../gif/gif_picker.dart';
import '../gif/gif_service.dart';
import '../gif/send_gif.dart';
import '../settings/settings.dart';
import '../skin/backdrop.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import 'forum_logic.dart';
import 'forum_providers.dart';
import 'post_card.dart';
import 'report_dialog.dart';
import 'votes.dart';

/// Ein Beitrag und darunter seine Kommentare.
class PostPage extends ConsumerStatefulWidget {
  const PostPage({
    super.key,
    required this.roomId,
    required this.postId,
    this.commentId,
  });

  final String roomId;
  final String postId;

  /// Kommentar, der hervorgehoben sein soll.
  final String? commentId;

  @override
  ConsumerState<PostPage> createState() => _PostPageState();
}

class _PostPageState extends ConsumerState<PostPage> {
  late final _chat = threadChat(widget.roomId, widget.postId);
  late final _core = ref.read(coreProvider);
  final _input = EmojiTextController();
  final _focus = FocusNode();
  final _order = StableOrder();
  final _marked = GlobalKey();

  /// Zugeklappte Kommentare.
  final _closed = <String>{};
  PostSort _sort = PostSort.top;
  bool _loading = true;
  bool _formatting = false;
  bool _sending = false;
  MessageInfo? _replyTo;
  MessageInfo? _editing;

  /// Was vor dem Bearbeiten im Feld stand.
  String _before = '';

  @override
  void initState() {
    super.initState();
    _load();
    _loadDraft();
    // Vielleicht ist der Beitrag inzwischen gesperrt.
    scheduleMicrotask(() {
      if (mounted) ref.invalidate(forumProvider(widget.roomId));
    });
  }

  @override
  void dispose() {
    _saveDraft();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    try {
      final draft = await _core.draft(_chat);
      if (draft != null && mounted && _input.text.isEmpty) _input.text = draft;
    } on CoreException {
      // Dann eben ohne Entwurf.
    }
  }

  void _saveDraft() {
    final text = _editing == null ? _input.text : _before;
    unawaited(_core.setDraft(_chat, text).catchError((_) {}));
  }

  /// Lädt alle Kommentare. Ein Baum mit Lücken wäre keiner.
  Future<void> _load() async {
    try {
      await ref.read(messagesProvider(_chat).future);
      for (var i = 0; i < 100 && mounted; i++) {
        if (await _core.loadOlder(_chat)) break;
      }
    } catch (_) {
      // Was da ist, ist zu sehen.
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (widget.commentId == null) return;
    await WidgetsBinding.instance.endOfFrame;
    final target = _marked.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target, alignment: 0.3);
    }
  }

  void _back() => context.go('/room/${Uri.encodeComponent(widget.roomId)}');

  void _reply(MessageInfo message) {
    if (_editing != null) _stopEditing();
    setState(() => _replyTo = message);
    _focus.requestFocus();
  }

  void _edit(MessageInfo message) {
    if (_editing == null) _before = _input.text;
    setState(() {
      _editing = message;
      _replyTo = null;
    });
    _input.text = message.body;
    _focus.requestFocus();
  }

  void _stopEditing() {
    _input.text = _before;
    _before = '';
    setState(() => _editing = null);
  }

  /// Bezieht sich ein Kommentar auf keinen anderen, dann auf den Beitrag. So
  /// erfährt auch davon, wer ihn geschrieben hat.
  String get _parent => _replyTo?.eventId ?? widget.postId;

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final mentions = mentionsFor(
      text,
      ref.read(membersProvider(widget.roomId)).value ?? const [],
      const {},
      group: true,
    );
    final editing = _editing;
    final parent = _parent;
    setState(() => _sending = true);
    final sent = await runInForum(
      context,
      ref,
      (core) => editing == null
          ? core.sendReply(_chat, parent, text, mentions: mentions)
          : core.editText(_chat, editing.eventId!, text, mentions: mentions),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    // Nicht gesendet: Der Text bleibt im Feld.
    if (!sent) return;
    if (editing != null) {
      _stopEditing();
    } else {
      _input.clear();
      setState(() => _replyTo = null);
    }
    _saveDraft();
  }

  void _confirmFiles(List<PickedFile> files) => unawaited(
    confirmFiles(context, ref.read(fileServiceProvider), files, _sendFiles),
  );

  Future<void> _sendFiles(List<PickedFile> files, {String? caption}) async {
    final parent = _parent;
    for (final (i, file) in files.indexed) {
      if (!mounted) return;
      await runInForum(
        context,
        ref,
        (core) => core.sendFile(
          _chat,
          file,
          caption: i == 0 ? caption : null,
          replyTo: parent,
        ),
      );
    }
    if (mounted && files.isNotEmpty) setState(() => _replyTo = null);
  }

  Future<void> _gif() async {
    final choice = await showGifPicker(context);
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(gifServiceProvider);
      await runInForum(
        context,
        ref,
        (core) => sendGif(core, service, _chat, choice),
      );
    } on GifException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _delete(MessageInfo message) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Kommentar löschen?',
      text: 'Er verschwindet für alle im Forum. Antworten darauf bleiben.',
      action: 'Löschen',
    );
    if (!confirmed || !mounted) return;
    if (_editing?.eventId == message.eventId) _stopEditing();
    await runInForum(
      context,
      ref,
      (core) => core.deleteMessage(_chat, message.eventId!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final thread = ref.watch(messagesProvider(_chat));
    final room = ref
        .watch(roomsProvider)
        .value
        ?.where((r) => r.id == widget.roomId)
        .firstOrNull;
    final messages = thread.value ?? const <MessageInfo>[];
    bool isPost(MessageInfo m) => m.eventId == widget.postId;
    final post =
        messages.where(isPost).firstOrNull ??
        ref
            .watch(messagesProvider(widget.roomId))
            .value
            ?.where(isPost)
            .firstOrNull;
    final inThread = messages.any(isPost);
    final forum = ref.watch(forumProvider(widget.roomId)).value;
    // Wer das Forum leitet, darf auch danach noch etwas sagen.
    final locked =
        (forum?.locked.contains(widget.postId) ?? false) && !forum!.canManage;
    final tree = commentTree(_order.sorted(messages, _sort), widget.postId);
    final count = tree.fold(0, (sum, c) => sum + c.size);
    final rows = <Widget>[];
    void add(Comment comment, int depth) {
      final id = comment.message.id;
      final closed = _closed.contains(id);
      final marked =
          widget.commentId != null &&
          comment.message.eventId == widget.commentId;
      rows.add(
        _CommentRow(
          key: marked ? _marked : ValueKey(id),
          chat: _chat,
          comment: comment,
          depth: depth,
          closed: closed,
          marked: marked,
          isAuthor: post != null && comment.message.sender == post.sender,
          onToggle: () =>
              setState(() => closed ? _closed.remove(id) : _closed.add(id)),
          onReply: locked ? null : () => _reply(comment.message),
          onReport: () =>
              showReportDialog(context, widget.roomId, comment.message),
          canDelete: comment.message.isOwn || (forum?.canDelete ?? false),
          onEdit: () => _edit(comment.message),
          onDelete: () => _delete(comment.message),
        ),
      );
      if (closed) return;
      for (final reply in comment.replies) {
        add(reply, depth + 1);
      }
    }

    for (final comment in tree) {
      add(comment, 0);
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          key: const Key('chat-back'),
          tooltip: 'Zurück zum Forum',
          onPressed: _back,
          icon: const Icon(Icons.arrow_back),
        ),
        titleSpacing: 0,
        shape: Border(bottom: BorderSide(color: skin.divider)),
        title: EmojiText(
          room?.name ?? '',
          key: const Key('chat-title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - 760) / 2).clamp(12.0, double.infinity);
          final content = Column(
            children: [
              Expanded(
                child: SkinBackdrop(
                  child: SingleChildScrollView(
                    key: const Key('comment-list'),
                    padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (post == null || post.kind == MessageKind.redacted)
                          _missing(skin)
                        else
                          PostCard(
                            roomId: inThread ? _chat : widget.roomId,
                            message: post,
                            pinned:
                                room?.pinned.contains(widget.postId) ?? false,
                            comments: count,
                            full: true,
                            onOpen: _focus.requestFocus,
                            onDeleted: _back,
                          ),
                        const SizedBox(height: 8),
                        if (count > 1) _sorting(),
                        if (_loading)
                          const LinearProgressIndicator(minHeight: 2)
                        else if (tree.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 40),
                            child: EmptyHint(
                              icon: Icons.mode_comment_outlined,
                              text: 'Noch keine Kommentare',
                            ),
                          ),
                        ...rows,
                      ],
                    ),
                  ),
                ),
              ),
              if (locked)
                Padding(
                  key: const Key('comments-locked'),
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Die Kommentare sind gesperrt',
                    style: TextStyle(color: skin.textMuted),
                  ),
                )
              else
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: side - 12),
                  child: _composer(context),
                ),
            ],
          );
          return locked
              ? content
              : FileDrop(onFiles: _confirmFiles, child: content);
        },
      ),
    );
  }

  Widget _missing(SkinTokens skin) => Container(
    key: const Key('post-missing'),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: skin.surface,
      borderRadius: BorderRadius.circular(skin.cardRadius),
    ),
    child: Text(
      _loading ? 'Beitrag wird geladen' : 'Der Beitrag wurde gelöscht',
      style: TextStyle(color: skin.textMuted, fontStyle: FontStyle.italic),
    ),
  );

  Widget _sorting() => Align(
    alignment: Alignment.centerLeft,
    child: PopupMenuButton<PostSort>(
      key: const Key('comment-sort'),
      tooltip: 'Kommentare sortieren',
      initialValue: _sort,
      onSelected: (sort) => setState(() => _sort = sort),
      itemBuilder: (_) => [
        for (final sort in const [
          PostSort.top,
          PostSort.newest,
          PostSort.controversial,
        ])
          PopupMenuItem(
            key: Key('comment-sort-${sort.name}'),
            value: sort,
            child: Text('${sort.label} zuerst'),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort, size: 18, color: context.skin.textMuted),
            const SizedBox(width: 6),
            Text(
              '${_sort.label} zuerst',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _composer(BuildContext context) {
    final files = ref.watch(fileServiceProvider);
    final gifs = ref.watch(settingsProvider.select((s) => s.gifs));
    final target = _editing ?? _replyTo;
    return ref
        .watch(uiModulesProvider)
        .composer(context.skin.layout.composer)
        .build(
          context,
          ComposerData(
            controller: _input,
            focusNode: _focus,
            reply: target == null
                ? null
                : ReplyPreview(
                    title: _editing != null
                        ? 'Kommentar bearbeiten'
                        : 'Antwort an ${target.senderName ?? target.sender}',
                    text: oneLine(target),
                  ),
            onCancelReply: () => _editing != null
                ? _stopEditing()
                : setState(() => _replyTo = null),
            onAttach: () async => _sendFiles(await files.pickFiles()),
            onPasteFiles: () => pasteFiles(context, files, _sendFiles),
            onGallery: files.hasGallery
                ? () async => _sendFiles(await files.pickMedia())
                : null,
            onCamera: files.hasGallery
                ? () async => _sendFiles([?await files.takePhoto()])
                : null,
            onGif: gifs ? _gif : null,
            onEmoji: () async {
              await showEmojiPicker(
                context,
                keepOpen: true,
                onPick: _input.insert,
              );
              if (mounted) _focus.requestFocus();
            },
            onSend: _send,
            onEnter: _send,
            formatting: _formatting,
            onToggleFormatting: () =>
                setState(() => _formatting = !_formatting),
            onFormat: (format) {
              _input.value = applyFormat(_input.value, format);
              _focus.requestFocus();
            },
          ),
        );
  }
}

/// Ein Kommentar, eingerückt nach seiner Tiefe. Ein Tipp auf die Kopfzeile
/// klappt ihn mit allen Antworten zu.
class _CommentRow extends ConsumerWidget {
  const _CommentRow({
    super.key,
    required this.chat,
    required this.comment,
    required this.depth,
    required this.closed,
    required this.marked,
    required this.isAuthor,
    required this.onToggle,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onReport,
    required this.canDelete,
  });

  final String chat;
  final Comment comment;
  final int depth;
  final bool closed;
  final bool marked;

  /// Von dem Konto, das auch den Beitrag geschrieben hat.
  final bool isAuthor;
  final VoidCallback onToggle;

  /// Fehlt, wenn die Kommentare gesperrt sind.
  final VoidCallback? onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onReport;
  final bool canDelete;

  /// Tiefer rückt nichts mehr ein, sonst bleibt am Handy kein Platz.
  static const _maxIndent = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final message = comment.message;
    final eventId = message.eventId;
    final gone = message.kind == MessageKind.redacted;
    final name = message.senderName ?? message.sender;
    final hidden = comment.size - (gone ? 0 : 1);

    final head = InkWell(
      key: Key('comment-head-${message.id}'),
      onTap: onToggle,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 5 * skin.gap),
        child: Row(
          children: [
            if (closed)
              Icon(Icons.add_circle_outline, size: 18, color: skin.textMuted)
            else if (gone)
              Icon(Icons.remove_circle_outline, size: 18, color: skin.textMuted)
            else
              NameAvatar(name: name, picture: message.senderPicture, size: 22),
            const SizedBox(width: 8),
            Flexible(
              child: EmojiText(
                gone ? 'Gelöscht' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: gone ? skin.textMuted : skin.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (isAuthor && !gone)
              Tooltip(
                message: 'Hat den Beitrag geschrieben',
                child: Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: skin.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'OP',
                    style: TextStyle(
                      color: skin.accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            Text(
              [
                '',
                ago(message.timestampMs),
                if (message.edited) 'bearbeitet',
                if (message.sendState == SendState.failed) 'nicht gesendet',
                if (closed && hidden > 0)
                  hidden == 1 ? '1 Antwort' : '$hidden Antworten',
              ].join(' · '),
              style: TextStyle(color: skin.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        head,
        if (!closed && !gone) ...[
          _CommentBody(chat: chat, message: message),
          Row(
            children: [
              VoteButtons(
                id: message.id,
                votes: Votes.of(message),
                small: true,
                onVote: eventId == null
                    ? null
                    : (vote) => runInForum(
                        context,
                        ref,
                        (core) => core.voteMessage(chat, eventId, vote),
                      ),
              ),
              if (eventId != null) ...[
                if (onReply != null)
                  TextButton.icon(
                    key: Key('comment-reply-${message.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: skin.textMuted,
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                    onPressed: onReply,
                    icon: const Icon(Icons.reply, size: 16),
                    label: const Text('Antworten'),
                  ),
                _menu(context, ref),
              ],
            ],
          ),
        ],
      ],
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < depth && i < _maxIndent; i++)
            Container(
              width: 14,
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: skin.divider, width: 2)),
              ),
            ),
          Expanded(
            child: Container(
              key: Key('comment-${message.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              color: marked ? skin.accent.withValues(alpha: 0.12) : null,
              child: content,
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, WidgetRef ref) {
    final message = comment.message;
    final eventId = message.eventId!;
    final saved = ref.watch(savedIdsProvider).value?.contains(eventId) ?? false;
    return PopupMenuButton<VoidCallback>(
      key: Key('comment-menu-${message.id}'),
      tooltip: 'Mehr',
      padding: EdgeInsets.zero,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(Icons.more_horiz, size: 18, color: context.skin.textMuted),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          key: const Key('comment-save'),
          value: () =>
              setSaved(context, ref, chat.split('|').first, eventId, !saved),
          child: MenuLine(
            saved ? Icons.bookmark_remove_outlined : Icons.bookmark_border,
            saved ? 'Nicht mehr merken' : 'Merken',
          ),
        ),
        if (message.kind == MessageKind.text)
          PopupMenuItem(
            key: const Key('comment-copy'),
            value: () => Clipboard.setData(ClipboardData(text: message.body)),
            child: const MenuLine(Icons.copy_outlined, 'Text kopieren'),
          ),
        if (message.attachment != null)
          PopupMenuItem(
            key: const Key('comment-save'),
            value: () => saveFromForum(context, ref, chat, message),
            child: const MenuLine(Icons.download_outlined, 'Speichern'),
          ),
        if (message.isOwn && message.kind == MessageKind.text)
          PopupMenuItem(
            key: const Key('comment-edit'),
            value: onEdit,
            child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
          ),
        if (!message.isOwn)
          PopupMenuItem(
            key: const Key('comment-report'),
            value: onReport,
            child: const MenuLine(Icons.flag_outlined, 'Melden'),
          ),
        if (canDelete)
          PopupMenuItem(
            key: const Key('comment-delete'),
            value: onDelete,
            child: const MenuLine(Icons.delete_outline, 'Löschen'),
          ),
      ],
    );
  }
}

class _CommentBody extends ConsumerWidget {
  const _CommentBody({required this.chat, required this.message});

  final String chat;
  final MessageInfo message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final style = TextStyle(color: skin.text, fontSize: 14, height: 1.4);
    if (message.attachment != null && message.kind != MessageKind.voice) {
      final picture = message.kind != MessageKind.file;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: picture
            ? MessageImage(
                roomId: chat,
                message: message,
                maxWidth: 320,
                maxHeight: 280,
                onOpen: () => showDialog<void>(
                  context: context,
                  builder: (_) => attachmentViewer(
                    roomId: chat,
                    message: message,
                    onSave: () => saveFromForum(context, ref, chat, message),
                  ),
                ),
              )
            : FilePart(
                message: message,
                foreground: skin.text,
                onSave: () => saveFromForum(context, ref, chat, message),
              ),
      );
    }
    final rich = message.formatted == null || message.kind != MessageKind.text
        ? const <RichBlock>[]
        : parseRich(message.formatted!);
    if (rich.isNotEmpty) return RichBody(blocks: rich, style: style);
    return EmojiText(
      message.kind == MessageKind.undecryptable
          ? 'Noch nicht entschlüsselt'
          : oneLineOrBody(message),
      style: message.kind == MessageKind.undecryptable
          ? style.copyWith(color: skin.textMuted, fontStyle: FontStyle.italic)
          : style,
    );
  }
}

/// Der ganze Text, bei anderem als Text eine kurze Beschreibung.
String oneLineOrBody(MessageInfo message) =>
    message.kind == MessageKind.text ? message.body : oneLine(message);
