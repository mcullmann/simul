import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'group_page.dart';
import 'help_page.dart';
import 'post.dart';
import 'store.dart';

/// Die Beiträge einer Gruppe, das Neueste zuerst.
class TalkPage extends StatelessWidget {
  TalkPage({super.key, required PluginHost host})
    : store = SupportStore.of(host);

  final SupportStore store;

  Future<void> _write(BuildContext context, PluginBoard group) async {
    if (store.aliases[group.id] == null &&
        !await askAlias(context, store, group.id)) {
      return;
    }
    if (!context.mounted) return;
    await openPage<bool>(context, WritePost(store: store, boardId: group.id));
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: supportBoardsView(store, isStart: true),
    builder: (context) {
      final group = store.group!;
      final carer = Carer.of(group);
      final posts = store.posts(group.id);
      final reports = store.reports.where((r) => r.board.id == group.id).length;
      return WithAction(
        actionKey: const Key('post-new'),
        label: 'Schreiben',
        icon: Icons.edit_outlined,
        onPressed: store.canWrite(group) ? () => _write(context, group) : null,
        child: PageList(
          children: [
            if (store.boards.length > 1) ...[
              Choices(
                values: store.boards,
                selected: (board) => board.id == group.id,
                label: (board) => board.name,
                onTap: (board) => store.show(board.id),
              ),
              const SizedBox(height: 8),
            ],
            ListTile(
              key: const Key('group-open'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(supportBoards.icon, color: context.skin.accent),
              title: Text(
                group.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                !Carer.isKnown(group)
                    ? 'Angaben zur Gruppe werden geladen'
                    : carer == null
                    ? 'Diese Gruppe hat keinen Träger'
                    : 'Begleitet von ${carer.org}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage<void>(
                context,
                GroupPage(store: store, boardId: group.id),
              ),
            ),
            if (reports > 0)
              Notice(
                icon: Icons.flag_outlined,
                text: reports == 1
                    ? 'Eine Meldung wartet auf dich.'
                    : '$reports Meldungen warten auf dich.',
                actions: [
                  TextButton(
                    onPressed: () => openPage<void>(
                      context,
                      GroupPage(store: store, boardId: group.id),
                    ),
                    child: const Text('Ansehen'),
                  ),
                ],
              ),
            if (!store.canWrite(group))
              const Notice(
                strong: true,
                icon: Icons.public,
                text:
                    'Diese Gruppe kann jeder mitlesen, auch ohne beizutreten. '
                    'Schreiben ist hier deshalb abgeschaltet.',
              )
            else if (Carer.isKnown(group) &&
                carer == null &&
                group.access == BoardAccess.sealed)
              const Notice(
                strong: true,
                icon: Icons.person_off_outlined,
                text:
                    'Jeder kann dieser Gruppe beitreten, aber niemand begleitet '
                    'sie. Schreib hier nichts, was dir schaden könnte.',
              ),
            const SizedBox(height: 8),
            for (final post in posts) PostTile(store: store, entry: post),
            if (posts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: store.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : const EmptyHint(
                        icon: Icons.forum_outlined,
                        text: 'Hier stehen die Beiträge der Gruppe',
                      ),
              )
            else if (store.hasOlder)
              TextButton(
                onPressed: store.isLoading
                    ? null
                    : () => attempt(context, store.loadOlder),
                child: const Text('Ältere laden'),
              ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('groups-all'),
              onPressed: () =>
                  openPage<void>(context, supportBoardsView(store)),
              child: Text(
                store.invitations.isEmpty
                    ? 'Andere Gruppen'
                    : 'Du hast eine Einladung',
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Name, Zeit und Menü über einem Beitrag oder einer Antwort.
class _Head extends StatelessWidget {
  const _Head({
    required this.store,
    required this.entry,
    required this.alias,
    this.onGone,
    this.own = const [],
  });

  final SupportStore store;
  final Entry<Object> entry;
  final String alias;
  final VoidCallback? onGone;
  final List<(IconData, String, VoidCallback)> own;

  @override
  Widget build(BuildContext context) {
    final board = store.board(entry.boardId);
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                store.nameOf(entry.boardId, entry.sender.id, alias),
                style: TextStyle(
                  color: context.skin.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (board != null && store.isCarer(board, entry.sender.id))
                const Tag('Begleitung', strong: true),
              Facts([
                if (entry.isOwn) 'von dir',
                showAgo(entry.since, now: store.now),
              ]),
            ],
          ),
        ),
        CardMenu(
          host: store.host,
          onRemove: store.removeCard,
          // Im Menü steht der gewählte Name, nicht der des Kontos.
          card: entry.card,
          name: alias,
          moderates: store.moderates(entry.boardId),
          own: own,
          onGone: onGone,
          onReport: (reason) => store.report(entry.card, reason),
        ),
      ],
    );
  }
}

/// Der Text eines Beitrags. Belastendes steht erst nach einem Antippen da.
class PostText extends StatefulWidget {
  const PostText({super.key, required this.post, this.short = false});

  final Post post;
  final bool short;

  @override
  State<PostText> createState() => _PostTextState();
}

class _PostTextState extends State<PostText> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final post = widget.post;
    if (post.topics.isNotEmpty && !_shown) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Es geht um: ${post.topics.map((t) => t.label).join(', ')}',
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('post-show'),
            onPressed: () => setState(() => _shown = true),
            child: const Text('Text zeigen'),
          ),
        ],
      );
    }
    return EmojiText(
      post.text,
      maxLines: widget.short ? 8 : null,
      overflow: widget.short ? TextOverflow.ellipsis : null,
      style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
    );
  }
}

class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.store, required this.entry});

  final SupportStore store;
  final Entry<Post> entry;

  @override
  Widget build(BuildContext context) {
    final replies = store.replies(entry).length;
    return Panel(
      key: Key('post-${entry.card.id}'),
      onTap: () => openPage<void>(
        context,
        PostPage(store: store, boardId: entry.boardId, id: entry.id),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Head(store: store, entry: entry, alias: entry.value.alias),
          const SizedBox(height: 6),
          PostText(post: entry.value, short: true),
          const SizedBox(height: 10),
          Facts([
            entry.value.want.label,
            if (replies > 0) replies == 1 ? '1 Antwort' : '$replies Antworten',
          ]),
        ],
      ),
    );
  }
}

class PostPage extends StatefulWidget {
  const PostPage({
    super.key,
    required this.store,
    required this.boardId,
    required this.id,
  });

  final SupportStore store;
  final String boardId;
  final String id;

  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  final _text = TextEditingController();
  bool _busy = false;

  SupportStore get _store => widget.store;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _answer(Entry<Post> post) async {
    if (_store.aliases[post.boardId] == null &&
        !await askAlias(context, _store, post.boardId)) {
      return;
    }
    final text = _text.text.trim();
    if (!mounted || !await checkPersonal(context, text) || !mounted) return;
    setState(() => _busy = true);
    final sent = await attempt(context, () => _store.answer(post, text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (sent) _text.clear();
  }

  Future<void> _writeTo(Entry<Post> post) async {
    final text = await askText(
      context,
      title: '${post.value.alias} persönlich schreiben',
      action: 'Senden',
      note:
          'In einem persönlichen Gespräch seht ihr gegenseitig eure Matrix-ID '
          'und den Namen eures Kontos.',
      maxLength: 1000,
      lines: 6,
    );
    if (text == null || !mounted) return;
    await attempt(
      context,
      () async => _store.host.openChat(await _store.writeTo(post, text)),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final skin = context.skin;
      final entry = _store
          .posts(widget.boardId)
          .where((p) => p.id == widget.id)
          .firstOrNull;
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(
            child: EmptyHint(
              icon: Icons.delete_outline,
              text: 'Diesen Beitrag gibt es nicht mehr',
            ),
          ),
        );
      }
      final post = entry.value;
      final board = _store.board(entry.boardId);
      final (typed, writes) = (
        _text.text.trim(),
        board != null && _store.canWrite(board),
      );
      return Scaffold(
        appBar: AppBar(title: const Text('Beitrag')),
        body: PageList(
          children: [
            _Head(
              store: _store,
              entry: entry,
              alias: post.alias,
              own: [
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    WritePost(
                      store: _store,
                      boardId: entry.boardId,
                      entry: entry,
                    ),
                  ),
                ),
              ],
              onGone: () => Navigator.maybePop(context),
            ),
            const SizedBox(height: 8),
            PostText(post: post),
            const SizedBox(height: 12),
            Facts([post.want.label, post.want.hint]),
            if (!entry.isOwn && soundsLikeCrisis(post.text)) ...[
              const SizedBox(height: 8),
              CrisisNotice(host: _store.host, own: false),
            ],
            if (_store.someoneNear(entry)) ...[
              const SizedBox(height: 8),
              const Notice(
                icon: Icons.favorite_border,
                text: 'Jemand aus der Gruppe denkt an dich.',
              ),
            ],
            if (!entry.isOwn) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('post-near'),
                    onPressed: _store.wasNear(entry)
                        ? null
                        : () => attempt(context, () => _store.beNear(entry)),
                    child: Text(
                      _store.wasNear(entry) ? 'Gesendet' : 'Ich denke an dich',
                    ),
                  ),
                  if (post.chat)
                    OutlinedButton(
                      key: const Key('post-chat'),
                      onPressed: () => _writeTo(entry),
                      child: const Text('Persönlich schreiben'),
                    ),
                ],
              ),
            ],
            const Heading('Antworten'),
            for (final reply in _store.replies(entry))
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Head(
                      store: _store,
                      entry: reply,
                      alias: reply.value.alias,
                    ),
                    const SizedBox(height: 4),
                    EmojiText(
                      reply.value.text,
                      style: TextStyle(color: skin.text, height: 1.45),
                    ),
                  ],
                ),
              ),
            if (writes) ...[
              if (post.want == Want.listen && !entry.isOwn)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${post.alias} möchte gelesen werden und bittet, keine '
                    'Ratschläge zu geben.',
                    style: TextStyle(color: skin.textMuted, height: 1.4),
                  ),
                ),
              FormText(
                key: const Key('reply-text'),
                controller: _text,
                label: 'Antworten',
                maxLength: 2000,
                lines: 8,
                onChanged: (_) => setState(() {}),
              ),
              if (soundsLikeCrisis(typed)) CrisisNotice(host: _store.host),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('reply-send'),
                  onPressed: typed.isEmpty || _busy
                      ? null
                      : () => _answer(entry),
                  child: const Text('Antworten'),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class WritePost extends StatefulWidget {
  const WritePost({
    super.key,
    required this.store,
    required this.boardId,
    this.entry,
  });

  final SupportStore store;
  final String boardId;
  final Entry<Post>? entry;

  @override
  State<WritePost> createState() => _WritePostState();
}

class _WritePostState extends State<WritePost> {
  late final Post? _old = widget.entry?.value;
  late final _text = TextEditingController(text: _old?.text);
  late Want _want = _old?.want ?? Want.shared;
  late Set<Topic> _topics = _old?.topics ?? const {};
  late bool _chat = _old?.chat ?? false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alias = _old?.alias ?? widget.store.aliases[widget.boardId]!;
    return FormPage(
      title: _old == null ? 'Schreiben' : 'Beitrag bearbeiten',
      action: _old == null ? 'In die Gruppe schreiben' : 'Speichern',
      missing: _text.text.trim().isEmpty ? 'Hier fehlt noch der Text.' : null,
      onSave: (context) async {
        final post = Post(
          alias: alias,
          text: _text.text.trim(),
          want: _want,
          topics: _topics,
          chat: _chat,
        );
        if (!await checkPersonal(context, post.text) || !context.mounted) {
          return false;
        }
        return attempt(
          context,
          () => widget.entry == null
              ? widget.store.write(widget.boardId, post)
              : widget.store.change(widget.entry!, post),
        );
      },
      children: [
        Text(
          'Du schreibst als $alias.',
          style: TextStyle(color: context.skin.textMuted),
        ),
        FormText(
          key: const Key('post-text'),
          controller: _text,
          label: 'Was beschäftigt dich?',
          maxLength: Post.maxText,
          lines: 14,
          onChanged: (_) => setState(() {}),
        ),
        if (soundsLikeCrisis(_text.text)) CrisisNotice(host: widget.store.host),
        const Heading('Was wünschst du dir?'),
        Choices(
          values: Want.values,
          selected: (want) => want == _want,
          label: (want) => want.label,
          keyOf: (want) => Key('want-${want.name}'),
          onTap: (want) => setState(() => _want = want),
        ),
        const Heading(
          'Kann das andere belasten?',
          hint: 'Dann steht der Text erst nach einem Antippen da.',
        ),
        Choices(
          values: Topic.values,
          selected: _topics.contains,
          label: (topic) => topic.label,
          keyOf: (topic) => Key('topic-${topic.name}'),
          onTap: (topic) => setState(
            () => _topics = _topics.contains(topic)
                ? ({..._topics}..remove(topic))
                : {..._topics, topic},
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          key: const Key('post-allow-chat'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Persönliche Nachrichten erlauben'),
          subtitle: const Text('Im Gespräch seht ihr eure Matrix-ID.'),
          value: _chat,
          onChanged: (value) => setState(() => _chat = value),
        ),
      ],
    );
  }
}
