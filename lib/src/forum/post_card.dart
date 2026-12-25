import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../chat/forward_dialog.dart';
import '../chat/message_view.dart';
import '../chat/poll_card.dart';
import '../chat/rich_text.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../video/video_files.dart';
import 'forum_logic.dart';
import 'forum_providers.dart';
import 'post_dialog.dart';
import 'post_text.dart';
import 'report_dialog.dart';
import 'votes.dart';

/// Führt einen Aufruf des Kerns aus und zeigt einen Fehler als Hinweis.
Future<bool> runInForum(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(MessengerCore core) call,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await call(ref.read(coreProvider));
    return true;
  } on CoreException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

/// Speichert den Anhang einer Nachricht.
Future<void> saveFromForum(
  BuildContext context,
  WidgetRef ref,
  String chat,
  MessageInfo message,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final target = await ref
      .read(fileServiceProvider)
      .pickSaveTarget(message.attachment!.name);
  if (target == null || !context.mounted) return;
  final saved = await runInForum(
    context,
    ref,
    (core) => core.saveAttachment(chat, message.eventId!, target),
  );
  if (saved) {
    messenger.showSnackBar(SnackBar(content: Text('Gespeichert: $target')));
  }
}

/// Ein Beitrag: in der Liste mit dem Anfang des Textes, auf seiner eigenen
/// Seite ganz.
class PostCard extends ConsumerWidget {
  const PostCard({
    super.key,
    required this.roomId,
    required this.message,
    required this.comments,
    required this.onOpen,
    this.forumName,
    this.pinned = false,
    this.full = false,
    this.onDeleted,
  });

  /// Der Chat, in dem [message] steht: das Forum oder die Unterhaltung.
  final String roomId;
  final MessageInfo message;
  final int comments;
  final VoidCallback onOpen;

  /// Steht dabei, wenn Beiträge aus mehreren Foren zusammenstehen.
  final String? forumName;
  final bool pinned;
  final bool full;
  final VoidCallback? onDeleted;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Beitrag löschen?',
      text: 'Er verschwindet für alle im Forum. Die Kommentare bleiben.',
      action: 'Löschen',
    );
    if (!confirmed || !context.mounted) return;
    final done = await runInForum(
      context,
      ref,
      (core) => core.deleteMessage(roomId, message.eventId!),
    );
    if (done) onDeleted?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final eventId = message.eventId;
    final forumId = roomId.split('|').first;
    final forum = ref.watch(forumProvider(forumId)).value;
    final locked = forum?.locked.contains(eventId) ?? false;
    final saved = ref.watch(savedIdsProvider).value?.contains(eventId) ?? false;
    final image =
        message.attachment != null &&
        (message.kind == MessageKind.image ||
            message.kind == MessageKind.video ||
            message.kind == MessageKind.sticker ||
            message.kind == MessageKind.post);
    final copyable = message.post != null || message.kind == MessageKind.text;

    final head = Row(
      children: [
        NameAvatar(
          name: message.senderName ?? message.sender,
          picture: message.senderPicture,
          size: 24,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: EmojiText(
            [
              ?forumName,
              message.senderName ?? message.sender,
              ago(message.timestampMs),
              if (message.edited) 'bearbeitet',
              if (message.sendState == SendState.sending) 'wird gesendet',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.textMuted, fontSize: 12),
          ),
        ),
        if (saved) _Mark(Icons.bookmark, 'Gemerkt', skin.accent),
        if (pinned) _Mark(Icons.push_pin, 'Angepinnt', skin.accent),
        if (locked) _Mark(Icons.lock_outline, 'Gesperrt', skin.textMuted),
        if (message.sendState == SendState.failed)
          Text(
            'nicht gesendet',
            style: TextStyle(
              color: skin.danger,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (eventId != null)
          PopupMenuButton<VoidCallback>(
            key: Key('post-menu-${message.id}'),
            tooltip: 'Mehr',
            padding: EdgeInsets.zero,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: Icon(Icons.more_horiz, size: 20, color: skin.textMuted),
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                key: const Key('post-save'),
                value: () => setSaved(context, ref, forumId, eventId, !saved),
                child: MenuLine(
                  saved
                      ? Icons.bookmark_remove_outlined
                      : Icons.bookmark_border,
                  saved ? 'Nicht mehr merken' : 'Merken',
                ),
              ),
              if (copyable)
                PopupMenuItem(
                  key: const Key('post-copy'),
                  value: () => Clipboard.setData(
                    ClipboardData(text: _plainText(message)),
                  ),
                  child: const MenuLine(Icons.copy_outlined, 'Text kopieren'),
                ),
              if (image)
                PopupMenuItem(
                  key: const Key('post-save-image'),
                  value: () => saveFromForum(context, ref, roomId, message),
                  child: MenuLine(
                    Icons.download_outlined,
                    isVideo(message) ? 'Video speichern' : 'Bild speichern',
                  ),
                ),
              if (message.isOwn && message.post != null)
                PopupMenuItem(
                  key: const Key('post-edit'),
                  value: () =>
                      showPostDialog(context, roomId, editing: message),
                  child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
                ),
              if (forum?.canPin ?? false)
                PopupMenuItem(
                  key: const Key('post-pin'),
                  value: () => runInForum(
                    context,
                    ref,
                    (core) => core.setPinned(forumId, eventId, !pinned),
                  ),
                  child: MenuLine(
                    Icons.push_pin_outlined,
                    pinned ? 'Nicht mehr anpinnen' : 'Oben anpinnen',
                  ),
                ),
              if (forum?.canManage ?? false)
                PopupMenuItem(
                  key: const Key('post-lock'),
                  value: () async {
                    await runInForum(
                      context,
                      ref,
                      (core) => core.lockPost(forumId, eventId, !locked),
                    );
                    if (context.mounted) ref.invalidate(forumProvider(forumId));
                  },
                  child: MenuLine(
                    locked ? Icons.lock_open_outlined : Icons.lock_outline,
                    locked ? 'Kommentare freigeben' : 'Kommentare sperren',
                  ),
                ),
              if (!message.isOwn)
                PopupMenuItem(
                  key: const Key('post-report'),
                  value: () => showReportDialog(context, forumId, message),
                  child: const MenuLine(Icons.flag_outlined, 'Melden'),
                ),
              if (message.isOwn || (forum?.canDelete ?? false))
                PopupMenuItem(
                  key: const Key('post-delete'),
                  value: () => _delete(context, ref),
                  child: const MenuLine(Icons.delete_outline, 'Löschen'),
                ),
            ],
          ),
      ],
    );

    final Widget text = switch (message.post) {
      final post? => PostText(
        post: post,
        formatted: message.formatted,
        foreground: skin.text,
        titleSize: full ? 21 : 17,
        maxLines: full ? null : 4,
      ),
      null when message.poll != null => PollPart(
        roomId: roomId,
        message: message,
        foreground: skin.text,
        nameOf: (id) => _name(ref, id),
        onVote: (answers) => runInForum(
          context,
          ref,
          (core) => core.vote(roomId, eventId!, answers),
        ),
        onEnd: () =>
            runInForum(context, ref, (core) => core.endPoll(roomId, eventId!)),
      ),
      null when message.kind == MessageKind.file => FilePart(
        message: message,
        foreground: skin.text,
        onSave: eventId == null
            ? null
            : () => saveFromForum(context, ref, roomId, message),
      ),
      null when image && message.body.isEmpty => const SizedBox.shrink(),
      null => _loose(skin),
    };

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        head,
        const SizedBox(height: 8),
        if (message.post?.topic case final topic?) _Topic(topic),
        text,
        if (image)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SpoilerCover(
              hidden: message.post?.spoiler ?? false,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  skin.cardRadius.clamp(0, 12),
                ),
                child: MessageImage(
                  roomId: roomId,
                  message: message,
                  maxWidth: 760,
                  maxHeight: full ? 640 : 420,
                  onOpen: () => showDialog<void>(
                    context: context,
                    builder: (_) => attachmentViewer(
                      roomId: roomId,
                      message: message,
                      onSave: () =>
                          saveFromForum(context, ref, roomId, message),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            VoteButtons(
              id: message.id,
              votes: Votes.of(message),
              onVote: eventId == null
                  ? null
                  : (vote) => runInForum(
                      context,
                      ref,
                      (core) => core.voteMessage(roomId, eventId, vote),
                    ),
            ),
            _FootButton(
              key: Key('post-comments-${message.id}'),
              icon: Icons.mode_comment_outlined,
              label: commentCount(comments),
              onTap: onOpen,
            ),
            if (eventId != null && message.poll == null)
              _FootButton(
                key: Key('post-share-${message.id}'),
                icon: Icons.forward_outlined,
                label: 'Teilen',
                onTap: () => showForwardDialog(
                  context,
                  roomId: roomId,
                  message: message,
                ),
              ),
          ],
        ),
      ],
    );

    return Material(
      key: Key('post-${message.id}'),
      color: skin.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(skin.cardRadius),
        side: BorderSide(color: skin.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: full ? null : onOpen,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12 * skin.gap, 10, 12 * skin.gap),
          child: body,
        ),
      ),
    );
  }

  /// Eine Nachricht ohne Titel, zum Beispiel aus Element.
  Widget _loose(SkinTokens skin) {
    final style = TextStyle(color: skin.text, fontSize: 15, height: 1.4);
    final rich = message.formatted == null
        ? const <RichBlock>[]
        : parseRich(message.formatted!);
    if (full && message.kind == MessageKind.text) {
      return rich.isEmpty
          ? EmojiText(message.body, style: style)
          : RichBody(blocks: rich, style: style);
    }
    return EmojiText(
      postTitle(message),
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  String _name(WidgetRef ref, String userId) {
    final members =
        ref.read(membersProvider(roomId.split('|').first)).value ??
        const <MemberInfo>[];
    final member = members.where((m) => m.userId == userId).firstOrNull;
    if (member?.isOwn ?? false) return 'Du';
    return member?.name ?? userId;
  }
}

String _plainText(MessageInfo message) => switch (message.post) {
  final post? => [
    post.title,
    if (post.textBody.isNotEmpty) post.textBody,
    ?post.link,
  ].join('\n\n'),
  null => message.body,
};

/// Ein kleines Zeichen neben dem Namen, das etwas über den Beitrag sagt.
class _Mark extends StatelessWidget {
  const _Mark(this.icon, this.label, this.color);

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Tooltip(
      message: label,
      child: Icon(icon, size: 16, color: color, semanticLabel: label),
    ),
  );
}

class _Topic extends StatelessWidget {
  const _Topic(this.topic);

  final String topic;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: skin.accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: EmojiText(
        topic,
        style: TextStyle(
          color: skin.accent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _FootButton extends StatelessWidget {
  const _FootButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      color: skin.text.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: skin.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
