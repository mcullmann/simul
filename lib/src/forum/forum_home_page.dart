import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/backdrop.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'forum_logic.dart';
import 'forum_page.dart';
import 'forum_providers.dart';
import 'post_card.dart';
import 'public_forum_dialog.dart';

/// Adresse der Seite über allen Foren.
const forumHomeLocation = '/forums';

/// Alle eigenen Foren zusammen, das Gemerkte und die Suche nach öffentlichen.
class ForumHomePage extends StatelessWidget {
  const ForumHomePage({super.key, this.showBackButton = true});

  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: showBackButton
              ? IconButton(
                  key: const Key('chat-back'),
                  tooltip: 'Zurück',
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          titleSpacing: showBackButton ? 0 : 16,
          title: const Text('Foren'),
          bottom: TabBar(
            labelColor: skin.onHeader ?? skin.text,
            unselectedLabelColor: skin.headerMuted,
            indicatorColor: skin.onHeader ?? skin.accent,
            dividerColor: skin.divider,
            tabs: const [
              Tab(key: Key('forums-feed'), text: 'Für dich'),
              Tab(key: Key('forums-saved'), text: 'Gemerkt'),
              Tab(key: Key('forums-find'), text: 'Entdecken'),
            ],
          ),
        ),
        body: const SkinBackdrop(
          child: TabBarView(children: [_Feed(), _SavedList(), _Discover()]),
        ),
      ),
    );
  }
}

/// Rand, der den Inhalt in der Mitte hält.
Widget _centered(Widget Function(double side) build) => LayoutBuilder(
  builder: (_, box) =>
      build(((box.maxWidth - 760) / 2).clamp(12.0, double.infinity)),
);

class _Feed extends ConsumerStatefulWidget {
  const _Feed();

  @override
  ConsumerState<_Feed> createState() => _FeedState();
}

class _FeedState extends ConsumerState<_Feed> {
  final _scroll = ScrollController();
  final _order = StableOrder();
  final _reachedStart = <String>{};
  bool _loading = false;

  /// Jedes Forum hält seinen Verlauf offen, deshalb nur die lebhaftesten.
  static const _maxForums = 30;

  /// So viele Beiträge je Forum auf einmal.
  static const _page = 5;
  static const _maxLoads = 10;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static List<RoomInfo> _forums(List<RoomInfo>? rooms) => [
    for (final r in rooms ?? const <RoomInfo>[])
      if (r.isForum && !r.isInvite) r,
  ];

  List<MessageInfo> _postsOf(String roomId) =>
      postsIn(ref.read(messagesProvider(roomId)).value ?? const []);

  Future<void> _loadMore() async {
    if (_loading || !mounted) return;
    setState(() => _loading = true);
    final forums = _forums(ref.read(roomsProvider).value).take(_maxForums);
    await Future.wait([for (final f in forums) _loadForum(f.id)]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadForum(String roomId) async {
    try {
      await ref.read(messagesProvider(roomId).future);
      if (!mounted) return;
      final wanted = _postsOf(roomId).length + _page;
      for (var i = 0; i < _maxLoads; i++) {
        if (!mounted ||
            _reachedStart.contains(roomId) ||
            _postsOf(roomId).length >= wanted) {
          return;
        }
        if (await ref.read(coreProvider).loadOlder(roomId)) {
          _reachedStart.add(roomId);
        }
        // Die neue Fassung des Verlaufs kommt kurz nach dem Laden an.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } catch (_) {
      // Ein Forum, das hakt, hält die anderen nicht auf.
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final forums = _forums(ref.watch(roomsProvider).value);
    ref.listen(roomsProvider, (old, next) {
      final known = {for (final f in _forums(old?.value)) f.id};
      if (_forums(next.value).any((f) => !known.contains(f.id))) _loadMore();
    });
    if (forums.isEmpty) {
      return EmptyHint(
        icon: Icons.forum_outlined,
        text: 'Du bist noch in keinem Forum',
        action: 'Foren entdecken',
        onAction: () => DefaultTabController.of(context).animateTo(2),
      );
    }
    final (sort, period) = ref.watch(forumViewProvider);
    final home = <String, RoomInfo>{};
    final comments = <String, int>{};
    final all = <MessageInfo>[];
    for (final forum in forums.take(_maxForums)) {
      final messages = ref.watch(messagesProvider(forum.id)).value ?? const [];
      final counted = commentsPerPost(messages);
      for (final post in postsIn(messages)) {
        // Was noch unterwegs ist, hat keine Kennung und steht nur im Forum.
        final id = post.eventId;
        if (id == null) continue;
        home[id] = forum;
        comments[id] = counted[id] ?? 0;
        all.add(post);
      }
    }
    final posts = _order.sorted(
      sort.hasPeriod ? within(all, period, now: DateTime.now()) : all,
      sort,
      period,
    );
    return _centered(
      (side) => ListView.builder(
        key: const Key('feed-list'),
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(side, 12, side, 24),
        itemCount: posts.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: sortChips(context, ref),
              ),
            );
          }
          if (i == posts.length + 1) return _end(skin, posts.isEmpty, forums);
          final post = posts[i - 1];
          final forum = home[post.eventId]!;
          return Padding(
            key: ValueKey(post.eventId),
            padding: EdgeInsets.only(bottom: 10 * skin.gap),
            child: PostCard(
              roomId: forum.id,
              forumName: forum.name,
              message: post,
              pinned: forum.pinned.contains(post.eventId),
              comments: comments[post.eventId]!,
              onOpen: () => context.go(postLocation(forum.id, post.eventId!)),
            ),
          );
        },
      ),
    );
  }

  Widget _end(SkinTokens skin, bool empty, List<RoomInfo> forums) {
    final left = forums.length - _maxForums;
    return Column(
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
        if (left > 0)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Hier stehen die $_maxForums zuletzt genutzten Foren, '
              '$left weitere nicht.',
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

class _SavedList extends ConsumerWidget {
  const _SavedList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    return ref
        .watch(savedPostsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => EmptyHint(
            icon: Icons.cloud_off_outlined,
            text: '$error',
            action: 'Erneut versuchen',
            onAction: () => ref.invalidate(savedPostsProvider),
          ),
          data: (saved) => saved.isEmpty
              ? const EmptyHint(
                  icon: Icons.bookmark_border,
                  text: 'Noch nichts gemerkt',
                )
              : _centered(
                  (side) => ListView.builder(
                    key: const Key('saved-list'),
                    padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                    itemCount: saved.length,
                    itemBuilder: (context, i) {
                      final item = saved[i];
                      final post = item.postId;
                      return Card(
                        margin: EdgeInsets.only(bottom: 8 * skin.gap),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: Key('saved-${item.eventId}'),
                          leading: Icon(
                            post == null
                                ? Icons.article_outlined
                                : Icons.mode_comment_outlined,
                          ),
                          title: EmojiText(
                            item.title ?? 'Gelöscht oder hier nicht lesbar',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: EmojiText(
                            [
                              post == null ? 'Beitrag' : 'Kommentar',
                              item.roomName ?? 'Forum verlassen',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: item.title == null
                              ? null
                              : () => context.go(
                                  post == null
                                      ? postLocation(item.roomId, item.eventId)
                                      : postLocation(
                                          item.roomId,
                                          post,
                                          commentId: item.eventId,
                                        ),
                                ),
                          trailing: IconButton(
                            key: Key('unsave-${item.eventId}'),
                            tooltip: 'Nicht mehr merken',
                            onPressed: () => setSaved(
                              context,
                              ref,
                              item.roomId,
                              item.eventId,
                              false,
                            ),
                            icon: const Icon(Icons.bookmark_remove_outlined),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        );
  }
}

class _Discover extends ConsumerStatefulWidget {
  const _Discover();

  @override
  ConsumerState<_Discover> createState() => _DiscoverState();
}

class _DiscoverState extends ConsumerState<_Discover> {
  final _query = TextEditingController();
  final _server = TextEditingController();
  final _joining = <String>{};
  Future<List<FoundForumInfo>>? _found;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void dispose() {
    _query.dispose();
    _server.dispose();
    super.dispose();
  }

  void _find() {
    final server = _server.text.trim();
    _found = ref
        .read(coreProvider)
        .findForums(_query.text.trim(), server: server.isEmpty ? null : server);
  }

  Future<void> _open(FoundForumInfo forum) async {
    if (!forum.isJoined) {
      if (!_joining.add(forum.id)) return;
      setState(() {});
      final joined = await runInForum(
        context,
        ref,
        (core) => core.joinPublicForum(forum.id, server: forum.server),
      );
      if (!mounted) return;
      setState(() => _joining.remove(forum.id));
      if (!joined) return;
    }
    context.go('/room/${Uri.encodeComponent(forum.id)}');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return _centered(
      (side) => ListView(
        key: const Key('discover-list'),
        padding: EdgeInsets.fromLTRB(side, 16, side, 24),
        children: [
          TextField(
            key: const Key('discover-query'),
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => setState(_find),
            decoration: InputDecoration(
              labelText: 'Öffentliche Foren suchen',
              hintText: 'Name oder Adresse wie #garten:example.org',
              suffixIcon: IconButton(
                key: const Key('discover-search'),
                tooltip: 'Suchen',
                onPressed: () => setState(_find),
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('discover-server'),
            controller: _server,
            autocorrect: false,
            onSubmitted: (_) => setState(_find),
            decoration: const InputDecoration(
              labelText: 'Server (leer: der eigene)',
              hintText: 'matrix.org',
              helperText:
                  'Jeder Server hat sein eigenes Verzeichnis und erfährt, '
                  'wonach du darin suchst.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('public-forum-add'),
              onPressed: () async {
                final id = await showPublicForumDialog(context);
                if (id != null && context.mounted) {
                  context.go('/room/${Uri.encodeComponent(id)}');
                }
              },
              icon: const Icon(Icons.public, size: 18),
              label: const Text('Öffentliches Forum anlegen'),
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder(
            future: _found,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.error case final error?) {
                return Text(
                  '$error',
                  key: const Key('discover-error'),
                  style: TextStyle(color: skin.danger),
                );
              }
              final found = snapshot.data!;
              if (found.isEmpty) {
                return const EmptyHint(
                  icon: Icons.search_off,
                  text: 'Keine öffentlichen Foren gefunden',
                );
              }
              return Column(
                children: [for (final forum in found) _tile(skin, forum)],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _tile(SkinTokens skin, FoundForumInfo forum) => Card(
    margin: EdgeInsets.only(bottom: 8 * skin.gap),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      key: Key('found-${forum.id}'),
      leading: const Icon(Icons.forum_outlined),
      title: EmojiText(
        forum.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: EmojiText(
        [
          forum.members == BigInt.one
              ? '1 Mitglied'
              : '${forum.members} Mitglieder',
          if (forum.about.isNotEmpty) forum.about,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: FilledButton.tonal(
        key: Key('found-open-${forum.id}'),
        onPressed: _joining.contains(forum.id) ? null : () => _open(forum),
        child: Text(forum.isJoined ? 'Öffnen' : 'Beitreten'),
      ),
    ),
  );
}
