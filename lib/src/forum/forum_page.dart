import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/poll_dialog.dart';
import '../chat/room_menu.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../settings/settings.dart';
import '../skin/backdrop.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'forum_dialog.dart';
import 'forum_logic.dart';
import 'forum_providers.dart';
import 'post_card.dart';
import 'post_dialog.dart';

/// Adresse eines Beitrags mit seinen Kommentaren.
String postLocation(String roomId, String postId, {String? commentId}) =>
    '/room/${Uri.encodeComponent(roomId)}'
    '?thread=${Uri.encodeQueryComponent(postId)}'
    '${commentId == null ? '' : '&event=${Uri.encodeQueryComponent(commentId)}'}';

/// Wie Foren gerade sortiert sind. Gilt, solange Simul läuft.
class ForumView extends Notifier<(PostSort, Period)> {
  @override
  (PostSort, Period) build() => (PostSort.hot, Period.all);

  void sort(PostSort sort) => state = (sort, state.$2);
  void period(Period period) => state = (state.$1, period);
}

final forumViewProvider = NotifierProvider<ForumView, (PostSort, Period)>(
  ForumView.new,
);

/// Ein Forum: seine Beiträge, sortiert.
class ForumPage extends ConsumerStatefulWidget {
  const ForumPage({
    super.key,
    required this.roomId,
    this.eventId,
    this.showBackButton = true,
  });

  final String roomId;

  /// Beitrag oder Kommentar, der sich öffnen soll.
  final String? eventId;
  final bool showBackButton;

  @override
  ConsumerState<ForumPage> createState() => _ForumPageState();
}

class _ForumPageState extends ConsumerState<ForumPage> {
  final _scroll = ScrollController();
  final _order = StableOrder();
  bool _loading = false;
  bool _reachedStart = false;

  /// Nur Beiträge zu diesem Thema.
  String? _topic;

  /// So viele Beiträge auf einmal.
  static const _page = 20;

  /// So oft lädt ein Schritt höchstens nach, denn Kommentare zählen mit.
  static const _maxLoads = 40;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
    if (widget.eventId case final id?) {
      _open(id);
    } else {
      _loadMore();
    }
  }

  @override
  void didUpdateWidget(ForumPage old) {
    super.didUpdateWidget(old);
    final id = widget.eventId;
    if (id != null && id != old.eventId) _open(id);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<String> get _pinned =>
      ref
          .read(roomsProvider)
          .value
          ?.where((r) => r.id == widget.roomId)
          .firstOrNull
          ?.pinned ??
      const [];

  List<MessageInfo> get _messages =>
      ref.read(messagesProvider(widget.roomId)).value ?? const [];

  /// Lädt Älteres nach, bis [enough] zufrieden ist oder nichts mehr kommt.
  Future<void> _load(bool Function() enough) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await ref.read(messagesProvider(widget.roomId).future);
      for (var i = 0; i < _maxLoads; i++) {
        if (!mounted || _reachedStart || enough()) break;
        _reachedStart = await ref.read(coreProvider).loadOlder(widget.roomId);
        // Die neue Fassung des Verlaufs kommt kurz nach dem Laden an.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } catch (_) {
      // Beim nächsten Rollen erneut.
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() {
    final before = postsIn(_messages).length;
    return _load(() {
      // Die Besten findet nur, wer alle kennt.
      final sort = ref.read(forumViewProvider).$1;
      return !sort.hasPeriod &&
          postsIn(_messages).length >= before + _page &&
          _pinned.every((id) => _messages.any((m) => m.eventId == id));
    });
  }

  Future<void> _open(String eventId) async {
    MessageInfo? found() =>
        _messages.where((m) => m.eventId == eventId).firstOrNull;
    await _load(() => found() != null);
    if (!mounted) return;
    final message = found();
    if (message == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Beitrag nicht gefunden')));
      return;
    }
    final root = message.threadRoot;
    context.go(
      root == null
          ? postLocation(widget.roomId, eventId)
          : postLocation(widget.roomId, root, commentId: eventId),
    );
  }

  void _onMessages() {
    ref
        .read(coreProvider)
        .markRead(widget.roomId, tell: ref.read(settingsProvider).readReceipts)
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    ref.listen(messagesProvider(widget.roomId), (old, next) {
      if (next.value != null && next.value?.length != old?.value?.length) {
        _onMessages();
      }
    });
    ref.listen(forumViewProvider, (_, _) => _loadMore());
    final room = ref
        .watch(roomsProvider)
        .value
        ?.where((r) => r.id == widget.roomId)
        .firstOrNull;
    final messages = ref.watch(messagesProvider(widget.roomId));
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.showBackButton
            ? IconButton(
                key: const Key('chat-back'),
                tooltip: 'Zurück',
                onPressed: () => context.go('/'),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        titleSpacing: widget.showBackButton ? 0 : 16,
        shape: Border(bottom: BorderSide(color: skin.divider)),
        title: Row(
          children: [
            const Icon(Icons.forum_outlined),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmojiText(
                    room?.name ?? '',
                    key: const Key('chat-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (room != null)
                    Text(
                      room.isEncrypted
                          ? 'Forum · Ende-zu-Ende-verschlüsselt'
                          : 'Forum · nicht verschlüsselt',
                      key: const Key('forum-subtitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.headerMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('forum-about'),
            tooltip: 'Über dieses Forum',
            onPressed: () => showForumDialog(context, widget.roomId),
            icon: const Icon(Icons.info_outline),
          ),
          if (room != null)
            Builder(
              builder: (context) => IconButton(
                key: const Key('chat-menu'),
                tooltip: 'Mehr',
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  showRoomMenu(
                    context,
                    ref,
                    room,
                    box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                    channel: true,
                  );
                },
                icon: const Icon(Icons.more_vert),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SkinBackdrop(
        child: messages.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (messages) => _posts(messages, room?.pinned ?? const []),
        ),
      ),
    );
  }

  Widget _posts(List<MessageInfo> messages, List<String> pinned) {
    final skin = context.skin;
    final (sort, period) = ref.watch(forumViewProvider);
    final topics =
        ref.watch(forumProvider(widget.roomId)).value?.topics ?? const [];
    final topic = topics.contains(_topic) ? _topic : null;
    final all = [
      for (final m in postsIn(messages))
        if (topic == null || m.post?.topic == topic) m,
    ];
    final sorted = _order.sorted(
      sort.hasPeriod ? within(all, period, now: DateTime.now()) : all,
      sort,
      period,
    );
    bool isPinned(MessageInfo m) => pinned.contains(m.eventId);
    final posts = [
      ...sorted.where(isPinned),
      ...sorted.where((m) => !isPinned(m)),
    ];
    final replies = <String, int>{};
    for (final m in messages) {
      if (m.threadRoot case final root? when m.kind != MessageKind.redacted) {
        replies[root] = (replies[root] ?? 0) + 1;
      }
    }
    final unreadable = messages
        .where((m) => m.kind == MessageKind.undecryptable)
        .length;

    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - 760) / 2).clamp(12.0, double.infinity);
        return ListView.builder(
          key: const Key('post-list'),
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(side, 12, side, 24),
          itemCount: posts.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _toolbar(sort, period, topics, topic);
            if (i == posts.length + 1) {
              return _end(skin, posts.isEmpty, unreadable);
            }
            final post = posts[i - 1];
            final loaded = replies[post.eventId] ?? 0;
            return Padding(
              key: ValueKey(post.id),
              padding: EdgeInsets.only(bottom: 10 * skin.gap),
              child: PostCard(
                roomId: widget.roomId,
                message: post,
                pinned: isPinned(post),
                // Der Server kennt auch, was hier noch nicht geladen ist.
                comments: loaded > post.threadReplies
                    ? loaded
                    : post.threadReplies,
                onOpen: () {
                  if (post.eventId case final id?) {
                    context.go(postLocation(widget.roomId, id));
                  }
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _toolbar(
    PostSort sort,
    Period period,
    List<String> topics,
    String? topic,
  ) {
    final view = ref.read(forumViewProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            key: const Key('new-post'),
            onPressed: () => showPostDialog(context, widget.roomId),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Neuer Beitrag'),
          ),
          IconButton(
            key: const Key('new-poll'),
            tooltip: 'Umfrage',
            onPressed: () => showPollDialog(context, widget.roomId),
            icon: const Icon(Icons.poll_outlined),
          ),
          for (final s in PostSort.values)
            ChoiceChip(
              key: Key('sort-${s.name}'),
              label: Text(s.label),
              selected: s == sort,
              showCheckmark: false,
              onSelected: (_) => view.sort(s),
            ),
          if (sort.hasPeriod)
            PopupMenuButton<Period>(
              key: const Key('period'),
              tooltip: 'Zeitraum',
              initialValue: period,
              onSelected: view.period,
              itemBuilder: (_) => [
                for (final p in Period.values)
                  PopupMenuItem(
                    key: Key('period-${p.name}'),
                    value: p,
                    child: Text(p.label),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      period.label,
                      style: TextStyle(color: context.skin.text),
                    ),
                    Icon(Icons.arrow_drop_down, color: context.skin.textMuted),
                  ],
                ),
              ),
            ),
          for (final t in topics)
            FilterChip(
              key: Key('filter-$t'),
              label: EmojiText(t),
              selected: t == topic,
              onSelected: (chosen) =>
                  setState(() => _topic = chosen ? t : null),
            ),
        ],
      ),
    );
  }

  Widget _end(SkinTokens skin, bool empty, int unreadable) => Column(
    children: [
      if (_loading)
        const Padding(
          padding: EdgeInsets.all(20),
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        )
      else if (empty)
        const Padding(
          padding: EdgeInsets.only(top: 60),
          child: EmptyHint(
            icon: Icons.forum_outlined,
            text: 'Noch keine Beiträge',
          ),
        ),
      if (unreadable > 0)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            unreadable == 1
                ? 'Eine verschlüsselte Nachricht kann dieses Gerät nicht lesen.'
                : '$unreadable verschlüsselte Nachrichten kann dieses Gerät '
                      'nicht lesen.',
            key: const Key('forum-unreadable'),
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ),
    ],
  );
}
