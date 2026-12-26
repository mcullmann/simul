import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'drafts.dart';
import 'group_page.dart';
import 'help_page.dart';
import 'post.dart';
import 'store.dart';

const _tooLong = 'Der Text ist etwas zu lang.';

/// Name, Zeit und Menü über einem Beitrag oder einer Antwort.
class EntryHead extends StatelessWidget {
  const EntryHead({
    super.key,
    required this.store,
    required this.entry,
    required this.alias,
    this.onGone,
    this.own = const [],
  });

  final SupportStore store;
  final Entry<Object> entry;

  /// Leer, wo kein gewählter Name dabeisteht.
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
              if (alias.isNotEmpty)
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
          name: alias.isEmpty ? 'Diese Person' : alias,
          moderates: store.moderates(entry.boardId),
          own: own,
          onGone: onGone,
          onReport: (reason) => store.report(entry.card, reason),
          reportNote: _reportNote(board),
        ),
      ],
    );
  }

  String _reportNote(PluginBoard? board) {
    if (board != null && !Carer.isKnown(board)) {
      return 'Die Meldung geht an die Begleitung, wenn die Gruppe eine hat, '
          'sonst an den Betreiber deines Servers. Wer sie bekommt, sieht deine '
          'Matrix-ID.';
    }
    if (store.reportsToCarers(entry.boardId, entry.sender.id)) {
      return 'Die Meldung geht an die Begleitung der Gruppe. Sie sieht deine '
          'Matrix-ID, die gemeldete Person nicht.';
    }
    final carer = board != null && store.isCarer(board, entry.sender.id);
    return '${carer ? 'Weil es um die Begleitung selbst geht, geht die Meldung' : 'Die Meldung geht'} '
        'an den Betreiber deines Servers. Er sieht deine Matrix-ID, kann den '
        'Eintrag aber nicht lesen. Beschreib ihn deshalb.';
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
          EntryHead(store: store, entry: entry, alias: entry.value.alias),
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

class _PostPageState extends State<PostPage> with KeepsDraft {
  late final _text = TextEditingController(
    text: widget.store.draft(widget.id)?.text('text', 2000),
  );
  bool _busy = false;

  SupportStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store
      ..reading = widget.id
      ..addListener(_read);
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  @override
  void keepDraft() {
    final text = _text.text.trim();
    _store.keepDraft(widget.id, text.isEmpty ? null : {'text': text});
  }

  @override
  void dispose() {
    closeDraft();
    _store.removeListener(_read);
    if (_store.reading == widget.id) _store.reading = null;
    _text.dispose();
    super.dispose();
  }

  Entry<Post>? get _entry =>
      _store.posts(widget.boardId).where((p) => p.id == widget.id).firstOrNull;

  void _read() {
    if (_entry case final post? when mounted) _store.read(post);
  }

  Future<void> _answer(Entry<Post> post) async {
    if (!await ensureAlias(context, _store, post.boardId)) return;
    final text = _text.text.trim();
    if (!mounted || !await checkPersonal(context, text) || !mounted) return;
    setState(() => _busy = true);
    final sent = await attempt(context, () => _store.answer(post, text));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (sent) _text.clear();
    });
    if (sent) _store.keepDraft(widget.id, null);
  }

  Future<void> _edit(Entry<Post> post, Entry<Reply> reply) async {
    final text = await askText(
      context,
      title: 'Antwort bearbeiten',
      action: 'Speichern',
      initial: reply.value.text,
      maxLength: 2000,
      lines: 8,
      valid: (text) => fits(text, 2000),
    );
    if (text == null || !mounted) return;
    if (!await checkPersonal(context, text) || !mounted) return;
    await attempt(context, () => _store.changeReply(post, reply, text));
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
      final entry = _entry;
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
            EntryHead(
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
                key: Key('reply-${reply.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EntryHead(
                      store: _store,
                      entry: reply,
                      alias: reply.value.alias,
                      own: [
                        (
                          Icons.edit_outlined,
                          'Bearbeiten',
                          () => _edit(entry, reply),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    EmojiText(
                      reply.value.text,
                      style: TextStyle(color: skin.text, height: 1.45),
                    ),
                    if (!reply.isOwn && soundsLikeCrisis(reply.value.text))
                      CrisisNotice(host: _store.host, own: false),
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
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 12,
                children: [
                  if (!fits(typed, 2000))
                    Flexible(
                      child: Text(
                        _tooLong,
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                  FilledButton(
                    key: const Key('reply-send'),
                    onPressed: typed.isEmpty || _busy || !fits(typed, 2000)
                        ? null
                        : () => _answer(entry),
                    child: const Text('Antworten'),
                  ),
                ],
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

class _WritePostState extends State<WritePost> with KeepsDraft {
  late final Post? _old = widget.entry?.value;
  late final String _key = 'write ${widget.entry?.id ?? widget.boardId}';
  late final Map<String, dynamic>? _draft = widget.store.draft(_key);
  late final _text = TextEditingController(
    text: _draft?.text('text', 1 << 20) ?? _old?.text,
  );
  late Want _want =
      _draft?.pick('want', Want.values) ?? _old?.want ?? Want.shared;
  late Set<Topic> _topics =
      _draft?.picks('topics', Topic.values) ?? _old?.topics ?? const {};
  late bool _chat = _draft?.flag('chat') ?? _old?.chat ?? false;

  Post _post(String alias) => Post(
    alias: alias,
    text: _text.text.trim(),
    want: _want,
    topics: _topics,
    chat: _chat,
  );

  @override
  void keepDraft() => widget.store.keepDraft(
    _key,
    _text.text.trim().isEmpty ? null : _post('').toData(),
  );

  @override
  void dispose() {
    closeDraft();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alias = _old?.alias ?? widget.store.aliases[widget.boardId]!;
    return FormPage(
      title: _old == null ? 'Schreiben' : 'Beitrag bearbeiten',
      action: _old == null ? 'In die Gruppe schreiben' : 'Speichern',
      missing: _text.text.trim().isEmpty
          ? 'Hier fehlt noch der Text.'
          : fits(_text.text, Post.maxText)
          ? null
          : _tooLong,
      onSave: (context) async {
        final post = _post(alias);
        if (!await checkPersonal(context, post.text) || !context.mounted) {
          return false;
        }
        final sent = await attempt(
          context,
          () => widget.entry == null
              ? widget.store.write(widget.boardId, post)
              : widget.store.change(widget.entry!, post),
        );
        if (sent) {
          isDone = true;
          widget.store.keepDraft(_key, null);
        }
        return sent;
      },
      children: [
        if (_draft != null)
          Notice(
            icon: Icons.history_edu_outlined,
            text: 'Hier hattest du aufgehört.',
            actions: [
              TextButton(
                key: const Key('post-drop'),
                onPressed: () {
                  isDone = true;
                  widget.store.keepDraft(_key, null);
                  Navigator.pop(context);
                },
                child: const Text('Verwerfen'),
              ),
            ],
          ),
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
