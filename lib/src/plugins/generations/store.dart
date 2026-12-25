import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'prompts.dart';

class GenerationsStore extends AreaStore {
  GenerationsStore(super.host);

  static final slot = StoreSlot(GenerationsStore.new);
  static GenerationsStore of(PluginHost host) => slot.of(host);

  bool large = false;
  List<Guide> guides = const [];

  /// Angefangenes, je Frage eins, das Jüngste zuletzt. Nur auf diesem Gerät.
  Map<String, String> drafts = const {};

  static const maxDrafts = 20;

  /// Lebensbücher hält der [BookStore].
  @override
  bool covers(PluginBoard board) => board.kind != bookKind;

  /// Erzähltes darf länger stehen als eine Anzeige.
  @override
  Duration get life => const Duration(days: 365);

  @override
  Future<void> restore() async {
    large = await host.read('large') == true;
    if (await host.read('guides') case final List<dynamic> all) {
      guides = [for (final data in all) ?Guide.fromData(data)];
    }
    if (await host.read('drafts') case final Map<dynamic, dynamic> all) {
      drafts = {
        for (final key in all.keys.whereType<String>())
          if (all.text(key, Story.maxText) case final text when text.isNotEmpty)
            key: text,
      };
    }
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    offerKind => Offer.of(card)?.isOpen(now) ?? false,
    storyKind || wishKind => true,
    _ => false,
  };

  List<Entry<Offer>> get _offers => [
    for (final offer in entries(offerKind, Offer.of))
      if (offer.value.isOpen(now)) offer,
  ];

  Entry<Offer>? get mine => _offers.where((o) => o.isOwn).firstOrNull;

  /// Andere, je Person einmal: erst wer passt, darin das Neueste zuerst.
  List<(Entry<Offer>, Set<Role>)> get others {
    final me = mine?.value;
    final seen = <String>{};
    final all = [
      for (final offer in _offers)
        if (!offer.isOwn && seen.add(offer.sender.id))
          (offer, me?.fits(offer.value) ?? const <Role>{}),
    ];
    return [
      ...all.where((o) => o.$2.isNotEmpty),
      ...all.where((o) => o.$2.isEmpty),
    ];
  }

  Future<void> save(Offer offer, {String? boardId}) async {
    final data = offer
        .copyWith(until: now.add(const Duration(days: Offer.days)))
        .toData();
    final own = _offers.where((o) => o.isOwn).toList();
    if (own.isEmpty) {
      await publish(boardId!, offerKind, data, text: offer.asText);
    }
    for (final entry in own) {
      await revise(entry, data, text: offer.asText);
    }
  }

  Future<String> write(Entry<Offer> entry, String text) => _hello(
    entry.sender.id,
    {
      'roles': [for (final role in entry.value.roles) role.name],
    },
    text,
    'Ich habe deinen Eintrag gelesen.',
  );

  Future<String> writeAbout(Entry<Story> story, String text) => _hello(
    story.sender.id,
    {
      'story': story.value.prompt.isEmpty
          ? 'Deine Geschichte'
          : story.value.prompt,
    },
    text,
    'Ich habe deine Geschichte gelesen.',
  );

  /// Beginnt ein Gespräch oder schreibt in das vorhandene. Dort sendet
  /// [PluginHost.startChat] nichts, der Text ginge also verloren.
  Future<String> _hello(
    String userId,
    Map<String, dynamic> data,
    String text,
    String fallback,
  ) async {
    final known = {for (final chat in chats) chat.id: chat};
    final draft = CardDraft(
      kind: helloKind,
      data: {'v': 1, ...data, if (text.isNotEmpty) 'text': text},
      text: text.isEmpty ? fallback : text,
    );
    final id = await host.startChat(userId, first: draft);
    if (known[id] case final chat?) {
      if (chat.isRequest) await host.acceptChat(id);
      await host.post(id, draft);
    }
    return id;
  }

  // Erzählcafé.

  String get prompt => weeklyPrompt(now);

  List<Entry<Story>> get stories => entries(storyKind, Story.of);

  static String? _wish(PluginCard card) {
    final text = card.data.text('text', Story.maxPrompt);
    return text.isEmpty ? null : text;
  }

  /// Fragen aus der Runde, die letzten vier Wochen.
  List<Entry<String>> get wishes => [
    for (final wish in entries<String>(wishKind, _wish))
      if (now.difference(wish.since) < const Duration(days: 28)) wish,
  ];

  Future<void> tell(String boardId, Story story) => publish(
    boardId,
    storyKind,
    story.toData(),
    text: story.text,
    images: story.images,
  );

  Future<void> change(Entry<Story> entry, Story story) =>
      revise(entry, story.toData(), text: story.text, images: story.images);

  /// Merkt sich Angefangenes. Ein leerer [text] vergisst es.
  Future<void> keepDraft(String prompt, String text) async {
    if (text.isEmpty && !drafts.containsKey(prompt)) return;
    final all = {...drafts}..remove(prompt);
    if (text.isNotEmpty) all[prompt] = text;
    while (all.length > maxDrafts) {
      all.remove(all.keys.first);
    }
    drafts = all;
    notifyListeners();
    await host.write('drafts', all.isEmpty ? null : all);
  }

  Future<void> wish(String boardId, String text) =>
      publish(boardId, wishKind, {'text': text}, text: text);

  // Merkzettel und Schrift.

  bool has(Guide guide) => guides.any(guide.isSame);

  Future<void> sendGuide(String chatId, Guide guide) => host.post(
    chatId,
    CardDraft(
      kind: guideKind,
      data: {'v': 1, ...guide.toData()},
      text: [
        guide.title,
        for (final (i, step) in guide.steps.indexed) '${i + 1}. $step',
      ].join('\n'),
    ),
  );

  Future<void> keep(Guide guide) =>
      has(guide) ? Future.value() : _writeGuides([guide, ...guides]);

  Future<void> drop(Guide guide) => _writeGuides([
    for (final other in guides)
      if (!identical(other, guide)) other,
  ]);

  Future<void> _writeGuides(List<Guide> all) {
    guides = all;
    notifyListeners();
    return host.write('guides', [for (final guide in all) guide.toData()]);
  }

  Future<void> setLarge(bool value) {
    large = value;
    notifyListeners();
    return host.write('large', value ? true : null);
  }
}
