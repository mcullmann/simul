import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'prompts.dart';
import 'rhythm.dart';
import 'scam.dart';

/// Eine Meldung aus einem Kreis, den man betreut.
class Report {
  const Report(
    this.signal,
    this.board, {
    this.card,
    required this.reason,
    required this.from,
    required this.isMember,
  });

  final PluginSignal signal;
  final PluginBoard board;

  /// Was gemeldet wurde, so wie es hier steht. `null`: Es ist nicht mehr da.
  final PluginCard? card;
  final String reason;
  final PluginUser from;

  /// Ob, wer meldet, im Kreis ist. Auch wer schon gegangen ist, zählt noch,
  /// wird aber gekennzeichnet.
  final bool isMember;
}

class GenerationsStore extends AreaStore {
  GenerationsStore(super.host) {
    _signals = host.signals().listen((all) {
      _all = all;
      notifyListeners();
    }, onError: (Object _) {});
  }

  static final slot = StoreSlot(GenerationsStore.new);
  static GenerationsStore of(PluginHost host) => slot.of(host);

  /// `null`: noch nicht entschieden.
  bool? large;

  /// Die eigene Auskunft, volljährig zu sein.
  bool adult = false;

  List<Guide> guides = const [];

  /// Angefangenes, je Frage eins, das Jüngste zuletzt. Nur auf diesem Gerät.
  Map<String, String> drafts = const {};

  static const maxDrafts = 20;

  late final StreamSubscription<List<PluginSignal>> _signals;
  List<PluginSignal> _all = const [];
  final _people = <String, List<PluginMember>>{};
  final _watched = <String, StreamSubscription<List<PluginMember>>>{};

  /// Lebensbücher hält der BookStore.
  @override
  bool covers(PluginBoard board) => board.kind != bookKind;

  /// Erzähltes darf länger stehen als eine Anzeige.
  @override
  Duration get life => const Duration(days: 365);

  @override
  Future<void> restore() async {
    large = switch (await host.read('large')) {
      final bool value => value,
      _ => null,
    };
    adult = await host.read('adult') == true;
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
    if (await host.read('alerts') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        final alert = Alert.fromJson(all.child(id));
        if (alert != null) _alerts.putIfAbsent(id, () => alert);
      }
    }
    if (await host.read('rhythms') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        final rhythm = Rhythm.fromData(all.child(id));
        if (rhythm != null) _reminded.putIfAbsent(id, () => rhythm);
      }
      for (final MapEntry(:key, :value) in _reminded.entries) {
        _watchRhythm(key);
        unawaited(_plan(key, value));
      }
    }
  }

  @override
  void changed() {
    _watchPeople();
    _checkChats();
  }

  @override
  void dispose() {
    unawaited(_signals.cancel());
    for (final watch in [..._watched.values, ..._rhythms.values]) {
      unawaited(watch.cancel());
    }
    super.dispose();
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    offerKind => Offer.of(card)?.isOpen(now) ?? false,
    storyKind || wishKind => true,
    _ => false,
  };

  Future<void> setAdult() async {
    adult = true;
    notifyListeners();
    await host.write('adult', true);
  }

  // Einträge.

  List<Entry<Offer>> get _offers => [
    for (final offer in entries(offerKind, Offer.of))
      if (offer.value.isOpen(now)) offer,
  ];

  /// Der eigene Eintrag, je Kreis einer.
  List<Entry<Offer>> get ownOffers {
    final seen = <String>{};
    return [
      for (final offer in _offers)
        if (offer.isOwn && seen.add(offer.boardId)) offer,
    ];
  }

  /// Der eigene Eintrag in seiner vollständigsten Fassung: In Kreisen für alle
  /// fehlen Alter und Ort.
  Entry<Offer>? get mine {
    final own = ownOffers;
    return own.where((o) => !isForAnyone(o.boardId)).firstOrNull ??
        own.firstOrNull;
  }

  /// Ob in einen Kreis jeder ohne Weiteres hineinkommt.
  bool isForAnyone(String boardId) => switch (board(boardId)?.access) {
    BoardAccess.closed || BoardAccess.onRequest => false,
    _ => true,
  };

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

  /// Stellt den Eintrag in genau die Kreise [boardIds]. Er läuft ab jetzt neu,
  /// deshalb wird er neu eingestellt und nicht nur geändert.
  Future<void> save(Offer offer, Set<String> boardIds) async {
    final fresh = offer.copyWith(
      until: now.add(const Duration(days: Offer.days)),
    );
    final own = {for (final entry in ownOffers) entry.boardId: entry};
    for (final id in boardIds) {
      if (board(id) == null) continue;
      final data = fresh.toData(forAnyone: isForAnyone(id));
      final text = fresh.asText;
      if (own[id] case final entry?) {
        await repost(entry, data, text: text);
      } else {
        await publish(id, offerKind, data, text: text);
      }
    }
    for (final entry in own.values) {
      if (!boardIds.contains(entry.boardId)) await removeEntry(entry);
    }
  }

  Future<void> extend() async {
    if (mine case final mine?) {
      await save(mine.value, {for (final own in ownOffers) own.boardId});
    }
  }

  Future<void> withdraw() async {
    for (final entry in ownOffers) {
      await removeEntry(entry);
    }
  }

  // Gespräche.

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

  Future<String> writeTo(PluginUser user, String text) =>
      _hello(user.id, const {}, text, 'Ich habe eine Frage zum Kreis.');

  /// Beginnt ein Gespräch oder schreibt in das vorhandene. Dort sendet
  /// [PluginHost.startChat] nichts, der Text ginge also verloren.
  Future<String> _hello(
    String userId,
    Map<String, dynamic> data,
    String text,
    String fallback,
  ) async {
    // Nicht aus [chats]: Kurz nach dem Start ist das noch leer.
    final known = await host.chats().first.timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw const PluginException(
        'Deine Gespräche laden noch. Versuch es gleich noch einmal.',
      ),
    );
    final draft = CardDraft(
      kind: helloKind,
      data: {'v': 1, ...data, if (text.isNotEmpty) 'text': text},
      text: text.isEmpty ? fallback : text,
    );
    final id = await host.startChat(userId, first: draft);
    if (known.where((c) => c.id == id).firstOrNull case final chat?) {
      if (chat.isRequest) await host.acceptChat(id);
      await host.post(id, draft);
    }
    return id;
  }

  // Erzählcafé.

  String get prompt => weeklyPrompt(now);

  /// Der Speicher lädt weiter zurück, wenn man danach fragt. Gezeigt wird
  /// trotzdem nur das letzte Jahr.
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

  Future<void> tell(String boardId, Story story) async {
    if (story.sound != null && board(boardId)?.access == BoardAccess.open) {
      // Auch keine schon hochgeladene: Mit der Karte stünde ihr Schlüssel offen.
      throw const PluginException(
        'Diesen Kreis kann jeder mitlesen. Aufnahmen gehen nur in '
        'verschlüsselte Kreise.',
      );
    }
    final ready = await uploaded(host, boardId, story);
    await publish(
      boardId,
      storyKind,
      ready.toData(),
      text: ready.asBody,
      images: ready.images,
    );
  }

  Future<void> change(Entry<Story> entry, Story story) async {
    final ready = await uploaded(host, entry.boardId, story);
    await revise(
      entry,
      ready.toData(),
      text: ready.asBody,
      images: ready.images,
    );
  }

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

  // Aufsicht und Meldungen.

  void _watchPeople() {
    final ids = {for (final board in boards) board.id};
    for (final id in _watched.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_watched.remove(id)?.cancel());
      _people.remove(id);
    }
    for (final id in ids) {
      _watched[id] ??= host.members(id).listen((all) {
        _people[id] = all;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  /// Wer einen Kreis betreut und dabei ist.
  List<PluginMember> carers(String boardId) => [
    for (final member in _people[boardId] ?? const <PluginMember>[])
      if (member.moderates && !member.invited) member,
  ];

  /// An wen eine Meldung über [card] geht. Leer: an den Betreiber des Servers,
  /// weil niemand über sich selbst entscheiden soll.
  List<PluginMember> reportTo(PluginCard card) {
    final all = carers(card.roomId);
    return all.any((m) => m.user.id == card.sender.id)
        ? const []
        : [
            for (final member in all)
              if (!member.isOwn) member,
          ];
  }

  Future<void> report(PluginCard card, String reason) async {
    final carers = reportTo(card);
    if (carers.isEmpty) return host.report(card.roomId, card.id, reason);
    PluginException? failed;
    var arrived = false;
    for (final carer in carers) {
      try {
        await host.sendSignal(carer.user.id, reportSignal, {
          'board': card.roomId,
          'card': card.id,
          'reason': reason,
        });
        arrived = true;
      } on PluginException catch (error) {
        failed = error;
      }
    }
    if (!arrived && failed != null) throw failed;
  }

  List<Report> get reports => [
    for (final signal in _all)
      if (signal.kind == reportSignal)
        if (board(signal.data.text('board', 255)) case final circle?
            when circle.canModerate)
          _report(signal, circle),
  ];

  Report _report(PluginSignal signal, PluginBoard circle) {
    final from = (_people[circle.id] ?? const <PluginMember>[])
        .where((m) => m.user.id == signal.from)
        .firstOrNull;
    return Report(
      signal,
      circle,
      card: cards
          .where(
            (c) =>
                c.roomId == circle.id && c.id == signal.data.text('card', 255),
          )
          .firstOrNull,
      reason: signal.data.text('reason', 500),
      from: from?.user ?? PluginUser(id: signal.from, name: signal.from),
      isMember: from != null && !from.invited,
    );
  }

  Future<void> finishReport(Report report) =>
      host.forgetSignal(report.signal.id);

  // Warnungen in Gesprächen. Sie bleiben, bis man sie gelesen hat, auch wenn
  // danach noch etwas geschrieben wird.

  final _alerts = <String, Alert>{};

  /// Was in einem Gespräch auffiel, das Schwerste zuerst.
  List<Warning> warnings(String chatId) => _alerts[chatId]?.open ?? const [];

  void _checkChats() {
    // Vorher ist nicht bekannt, was schon gelesen wurde.
    if (!restored) return;
    var changed = false;
    for (final chat in chats) {
      final (text, at) = (chat.lastText, chat.lastAt);
      if (chat.lastIsOwn || text == null || at == null) continue;
      final known = _alerts[chat.id];
      if (known != null && !at.isAfter(known.at)) continue;
      final found = {for (final w in warningsIn(text)) w.id};
      if (found.isEmpty) continue;
      _alerts[chat.id] = Alert(at, {...?known?.ids, ...found});
      changed = true;
    }
    if (changed) unawaited(_writeAlerts());
  }

  /// Hat man gelesen, kommt dieselbe Warnung erst mit der nächsten Nachricht
  /// wieder.
  Future<void> dismiss(String chatId, Warning warning) async {
    final alert = _alerts[chatId];
    if (alert == null) return;
    _alerts[chatId] = Alert(alert.at, {...alert.ids}..remove(warning.id));
    notifyListeners();
    await _writeAlerts();
  }

  Future<void> _writeAlerts() async {
    try {
      await host.write('alerts', {
        for (final MapEntry(:key, :value) in _alerts.entries)
          key: value.toJson(),
      });
    } on PluginException {
      // Dann steht sie nach dem Neustart höchstens noch einmal da.
    }
  }

  // Erinnerung an die feste Zeit, nur auf diesem Gerät.

  final _reminded = <String, Rhythm>{};
  final _rhythms = <String, StreamSubscription<List<PluginCard>>>{};

  /// So viele Termine sind im Voraus geplant, falls Simul länger zu bleibt.
  static const _ahead = 4;
  static const lead = Duration(minutes: 10);

  bool isReminded(String chatId) => _reminded.containsKey(chatId);

  Future<void> remindOf(String chatId, Rhythm rhythm) async {
    _reminded[chatId] = rhythm;
    notifyListeners();
    await _writeRhythms();
    await _plan(chatId, rhythm);
    _watchRhythm(chatId);
  }

  Future<void> stopReminding(String chatId) async {
    if (_reminded.remove(chatId) == null) return;
    unawaited(_rhythms.remove(chatId)?.cancel());
    notifyListeners();
    for (var i = 0; i < _ahead; i++) {
      await host.cancelReminder('rhythm-$i-$chatId');
    }
    await _writeRhythms();
  }

  Future<void> _plan(String chatId, Rhythm rhythm) async {
    var at = rhythm.next(now);
    if (at.subtract(lead).isBefore(now)) at = rhythm.after(at);
    try {
      for (var i = 0; i < _ahead; i++) {
        // Der Text steht auf dem Sperrbildschirm, deshalb ohne Namen.
        await host.remind(
          'rhythm-$i-$chatId',
          at.subtract(lead),
          'In zehn Minuten ist eure feste Zeit.',
        );
        at = rhythm.after(at);
      }
    } on PluginException {
      // Beim nächsten Start noch einmal.
    }
  }

  void _watchRhythm(String chatId) =>
      _rhythms[chatId] ??= host.cards(chatId).listen((cards) {
        final known = _reminded[chatId];
        if (known == null) return;
        final current = Rhythm.current(cards);
        if (current != null && current.terms != known.terms) {
          unawaited(attemptQuietly(() => remindOf(chatId, current)));
        } else if (current == null && Rhythm.hasEnded(cards, known)) {
          // Nur wenn das Ende wirklich dasteht. Nach einem Start ohne Netz
          // fehlen die Karten, und das heißt nichts.
          unawaited(attemptQuietly(() => stopReminding(chatId)));
        }
      }, onError: (Object _) {});

  Future<void> _writeRhythms() => host.write('rhythms', {
    for (final MapEntry(:key, :value) in _reminded.entries) key: value.toData(),
  });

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
    return host.write('large', value);
  }
}

/// [story] mit einer Aufnahme, die in der Karte stehen kann.
Future<Story> uploaded(PluginHost host, String boardId, Story story) async =>
    switch (story.sound) {
      final NewSound sound => story.withSound(
        await host.uploadSound(boardId, sound),
      ),
      _ => story,
    };

Future<void> attemptQuietly(Future<void> Function() work) async {
  try {
    await work();
  } on PluginException {
    // Es geht nur um Bequemes, der nächste Anlass holt es nach.
  }
}
