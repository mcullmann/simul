import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/forum/forum_logic.dart';

import 'support/fakes.dart';

const garten = '!garten:matrix.test';
const beitrag = r'$kuchen';
const kommentare = '$garten|$beitrag';

ReactionInfo vote(String key, List<String> who) => ReactionInfo(
  key: key,
  count: BigInt.from(who.length),
  mine: who.contains(anna.userId),
  senders: who,
);

/// Ein Beitrag mit so vielen Stimmen dafür und dagegen.
MessageInfo post(
  String id,
  String title, {
  int up = 0,
  int down = 0,
  int minute = 0,
  int replies = 0,
  bool own = false,
  String text = '',
  String? link,
}) => message(
  id,
  title,
  own: own,
  kind: MessageKind.post,
  minute: minute,
  threadReplies: replies,
  post: PostInfo(title: title, textBody: text, link: link),
  reactions: [
    if (up > 0) vote('⬆️', [for (var i = 0; i < up; i++) '@u$i:x']),
    if (down > 0) vote('⬇️', [for (var i = 0; i < down; i++) '@d$i:x']),
  ],
);

MessageInfo comment(
  String id,
  String text, {
  String? to,
  int minute = 0,
  int up = 0,
  bool own = false,
  MessageKind kind = MessageKind.text,
}) => message(
  id,
  text,
  own: own,
  kind: kind,
  minute: minute,
  threadRoot: beitrag,
  replyTo: ReplyInfo(
    eventId: to == null ? beitrag : '\$$to',
    sender: '@bert:matrix.test',
    body: '',
  ),
  reactions: [
    if (up > 0) vote('⬆️', [for (var i = 0; i < up; i++) '@u$i:x']),
  ],
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<TestApp> open(
  WidgetTester tester,
  List<MessageInfo> messages, {
  List<MessageInfo> thread = const [],
}) async {
  final core = FakeCore()
    ..rooms = [room(garten, 'Garten', direct: false, forum: true)]
    ..messages[garten] = [...messages]
    ..messages[kommentare] = [...thread];
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$garten');
  return app;
}

/// Die Titel von oben nach unten.
List<String> order(WidgetTester tester, List<String> titles) {
  final found = [
    for (final t in titles)
      if (find.text(t).evaluate().isNotEmpty)
        (tester.getTopLeft(find.text(t).first).dy, t),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, t) in found) t];
}

void main() {
  group('Reihenfolge', () {
    final a = post('a', 'A', up: 1, minute: 1);
    final b = post('b', 'B', up: 9, down: 1, minute: 2);
    final c = post('c', 'C', up: 5, down: 5, minute: 3);
    List<String> by(PostSort sort) => [
      for (final m in StableOrder().sorted([a, b, c], sort)) m.id,
    ];

    test('jede Sortierung hat ihre eigene', () {
      expect(by(PostSort.newest), ['c', 'b', 'a']);
      expect(by(PostSort.top), ['b', 'a', 'c']);
      expect(by(PostSort.controversial).first, 'c');
      expect(by(PostSort.hot).first, 'b');
    });

    test('eine Stimme allein ordnet nichts um', () {
      final order = StableOrder();
      List<String> ids(List<MessageInfo> all) => [
        for (final m in order.sorted(all, PostSort.top)) m.id,
      ];
      expect(ids([a, b, c]), ['b', 'a', 'c']);
      final voted = post('c', 'C', up: 90, minute: 3);
      expect(ids([a, b, voted]), ['b', 'a', 'c']);
      expect(ids([a, b, voted, post('d', 'D')]).first, 'c');
    });

    test('wer beides vergibt, zählt nicht', () {
      final votes = Votes.of(
        message(
          '1',
          'x',
          reactions: [
            vote('⬆', ['@a:x', '@b:x']),
            vote('⬇️', ['@b:x']),
          ],
        ),
      );
      expect((votes.up, votes.down), (1, 0));
    });
  });

  test('der Baum hält Lücken, Gelöschtes und Kreise aus', () {
    String show(List<Comment> tree) => [
      for (final c in tree)
        c.message.id + (c.replies.isEmpty ? '' : '(${show(c.replies)})'),
    ].join(' ');
    MessageInfo gone(String id, {String? to, int minute = 0}) =>
        comment(id, '', to: to, minute: minute, kind: MessageKind.redacted);
    final tree = commentTree([
      comment('a', 'A', minute: 1),
      gone('b', minute: 1),
      comment('c', 'C', to: 'b', minute: 2),
      comment('d', 'D', to: 'c', minute: 3),
      gone('e', to: 'a', minute: 2),
      comment('f', 'F', to: 'fehlt', minute: 2),
      comment('x', 'X', to: 'y', minute: 5),
      comment('y', 'Y', to: 'x', minute: 5),
    ], beitrag);
    expect(show(tree), 'a b(c(d)) f x(y)');
    expect(tree.fold(0, (sum, c) => sum + c.size), 6);
  });

  test('Zeitangaben', () {
    final now = DateTime(2026, 12, 24, 12);
    String at(Duration past) =>
        ago(BigInt.from(now.subtract(past).millisecondsSinceEpoch), now: now);
    expect(at(const Duration(seconds: 5)), 'gerade eben');
    expect(at(const Duration(minutes: 5)), 'vor 5 Min.');
    expect(at(const Duration(hours: 30)), 'vor 1 Tag');
    expect(at(const Duration(days: 40)), 'vor 1 Monat');
    expect(at(const Duration(days: 900)), 'vor 2 Jahren');
    expect(shortCount(1234), '1,2 Tsd.');
  });

  testWidgets('Beiträge lassen sich sortieren und bewerten', (tester) async {
    final TestApp(:core) = await open(tester, [
      post('alt', 'Alt und beliebt', up: 9, minute: 1),
      post('neu', 'Frisch', minute: 30, replies: 2),
      message('lose', 'Aus Element', minute: 5),
      comment('k', 'steht nur unter dem Beitrag', minute: 6),
    ]);
    const titles = ['Alt und beliebt', 'Frisch', 'Aus Element'];
    expect(find.text('steht nur unter dem Beitrag'), findsNothing);
    expect(find.text('2 Kommentare'), findsOneWidget);
    await tap(tester, 'sort-newest');
    expect(order(tester, titles), ['Frisch', 'Aus Element', 'Alt und beliebt']);
    await tap(tester, 'sort-top');
    expect(order(tester, titles).first, 'Alt und beliebt');
    await tap(tester, 'period');
    await tap(tester, 'period-day');
    // Die Testbeiträge sind älter.
    expect(order(tester, titles), isEmpty);
    expect(find.text('Noch keine Beiträge'), findsOneWidget);
    await tap(tester, 'sort-newest');

    Text score() => tester.widget(find.byKey(const Key('score-neu')));
    await tap(tester, 'vote-up-neu');
    expect(score().data, '1');
    await tap(tester, 'vote-down-neu');
    expect(score().data, '-1');
    await tap(tester, 'vote-down-neu');
    expect(score().data, '0');
    expect(core.messages[garten]![1].reactions, isEmpty);
  });

  testWidgets('ein Beitrag entsteht und lässt sich ändern', (tester) async {
    final TestApp(:core, :files) = await open(tester, []);
    files.toPick = const [PickedFile(path: '/tmp/liste.txt')];
    expect(find.text('Noch keine Beiträge'), findsOneWidget);
    await tap(tester, 'new-post');
    await tap(tester, 'post-submit');
    expect(find.text('Der Titel fehlt'), findsOneWidget);
    await tap(tester, 'post-image');
    expect(find.text('Das ist kein Bild'), findsOneWidget);
    files.toPick = const [
      PickedFile(path: '/tmp/beet.png', width: 4, height: 3),
    ];
    await tap(tester, 'post-image');
    expect(find.text('beet.png'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('post-title')), 'Mein Beet');
    await tester.enterText(find.byKey(const Key('post-text')), 'Endlich.');
    await tester.enterText(
      find.byKey(const Key('post-link-input')),
      'https://example.org/beet',
    );
    await tap(tester, 'post-submit');
    final sent = core.messages[garten]!.single.post!;
    expect(
      (sent.title, sent.textBody, sent.link),
      ('Mein Beet', 'Endlich.', 'https://example.org/beet'),
    );
    expect(core.postImages, ['/tmp/beet.png']);
    expect(find.text('example.org'), findsOneWidget);

    await tap(tester, 'post-menu-beitrag-0');
    await tap(tester, 'post-edit');
    await tester.enterText(find.byKey(const Key('post-title')), 'Unser Beet');
    core.extrasError = 'Keine Verbindung';
    await tap(tester, 'post-submit');
    expect(find.text('Keine Verbindung'), findsOneWidget);
    core.extrasError = null;
    await tap(tester, 'post-submit');
    expect(find.text('Unser Beet'), findsOneWidget);
    expect(find.textContaining('bearbeitet'), findsOneWidget);

    await tap(tester, 'post-menu-beitrag-0');
    await tap(tester, 'post-delete');
    await tap(tester, 'dialog-confirm');
    expect(find.text('Unser Beet'), findsNothing);
  });

  testWidgets('Kommentare sind verschachtelt und lassen sich beantworten', (
    tester,
  ) async {
    final root = post('kuchen', 'Welcher Kuchen?', text: 'Zwei stehen da.');
    final TestApp(:core) = await open(
      tester,
      [root],
      thread: [
        root,
        comment('apfel', 'Apfel', minute: 1),
        comment('zimt', 'Mit Zimt', to: 'apfel', minute: 2, own: true),
        comment('kirsch', 'Kirsch', minute: 3, up: 3),
      ],
    );
    await tap(tester, 'post-comments-kuchen');
    expect(find.text('3 Kommentare'), findsOneWidget);
    const all = ['Apfel', 'Mit Zimt', 'Kirsch'];
    expect(order(tester, all), ['Kirsch', 'Apfel', 'Mit Zimt']);
    expect(
      tester.getTopLeft(find.text('Mit Zimt')).dx,
      greaterThan(tester.getTopLeft(find.text('Apfel')).dx),
    );
    await tap(tester, 'comment-head-apfel');
    expect(order(tester, all), ['Kirsch']);
    expect(find.textContaining('1 Antwort'), findsOneWidget);
    await tap(tester, 'comment-head-apfel');

    await tap(tester, 'comment-reply-kirsch');
    expect(find.text('Antwort an Bert'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('message-input')), 'Lecker');
    await tester.pump();
    await tap(tester, 'send-button');
    expect(core.messages[kommentare]!.last.replyTo!.eventId, r'$kirsch');
    // Ohne Ziel gilt der Kommentar dem Beitrag.
    await tester.enterText(find.byKey(const Key('message-input')), 'Käse');
    await tester.pump();
    await tap(tester, 'send-button');
    expect(core.messages[kommentare]!.last.replyTo!.eventId, beitrag);

    await tap(tester, 'comment-menu-zimt');
    await tap(tester, 'comment-delete');
    await tap(tester, 'dialog-confirm');
    expect(find.text('Mit Zimt'), findsNothing);
    await tap(tester, 'chat-back');
    expect(find.byKey(const Key('post-list')), findsOneWidget);
  });

  testWidgets('ein Forum entsteht in der Community', (tester) async {
    final core = FakeCore();
    const verein = '!verein:matrix.test';
    core.communities = [community(verein, 'Verein', manage: true)];
    core.channels[verein] = [
      channelGroup(verein, null, [
        channel(garten, 'Garten', forum: true),
      ], manage: true),
    ];
    await pumpApp(
      tester,
      core: core,
      secrets: MemorySecretStore(value: savedAnna),
    );
    await tap(tester, 'community-$verein');
    expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
    await tap(tester, 'community-menu');
    await tap(tester, 'forum-add');
    await tester.enterText(find.byKey(const Key('forum-name')), 'Rezepte');
    await tap(tester, 'forum-encrypted');
    expect(find.textContaining('kann alles mitlesen'), findsOneWidget);
    await tap(tester, 'forum-submit');
    expect(core.newForums, [(verein, verein, 'Rezepte', false)]);
    expect(find.text('Forum · nicht verschlüsselt'), findsOneWidget);
  });
}
