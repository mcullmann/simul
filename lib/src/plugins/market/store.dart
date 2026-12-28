import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show newKey;
import '../../plugin/kit/guard.dart';
import '../../plugin/kit/store.dart';
import 'days.dart';
import 'deal.dart';
import 'listing.dart';
import 'money.dart';
import 'search.dart';

/// Eine gemerkte Anzeige mit dem Stand von damals.
class Bookmark {
  const Bookmark({
    required this.id,
    required this.title,
    required this.price,
    this.cents,
    this.told,
  });

  final String id;
  final String title;
  final String price;
  final int? cents;

  /// Der niedrigste schon gemeldete Preis.
  final int? told;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'price': price,
    'cents': ?cents,
    'told': ?told,
  };

  static Bookmark? fromJson(Object? json) => switch (json) {
    {'id': final String id, 'title': final String title} => Bookmark(
      id: id,
      title: title,
      price: json['price'] is String ? json['price'] as String : '',
      cents: json['cents'] is int ? json['cents'] as int : null,
      told: json['told'] is int ? json['told'] as int : null,
    ),
    _ => null,
  };
}

/// Ein Suchauftrag. Neu ist, was nach [seen] eingestellt wurde.
class SearchAlert {
  const SearchAlert(this.query, this.seen);

  final Query query;
  final DateTime seen;

  Map<String, dynamic> toJson() => {
    'query': query.toJson(),
    'seen': seen.millisecondsSinceEpoch,
  };

  static SearchAlert? fromJson(Object? json) => switch (json) {
    {'query': final Object query, 'seen': final int seen} => SearchAlert(
      Query.fromJson(query),
      DateTime.fromMillisecondsSinceEpoch(seen),
    ),
    _ => null,
  };
}

/// Jemand, dessen neue Anzeigen man sehen möchte. Die Person erfährt davon
/// nichts.
class Follow {
  const Follow(this.id, this.name, this.seen);

  final String id;
  final String name;
  final DateTime seen;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'seen': seen.millisecondsSinceEpoch,
  };

  static Follow? fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'seen': final int seen,
    } =>
      Follow(id, name, DateTime.fromMillisecondsSinceEpoch(seen)),
    _ => null,
  };
}

/// Alles, was die Seiten des Marktplatzes gemeinsam brauchen.
class MarketStore extends AreaStore {
  MarketStore._(super.host);

  static final _slot = StoreSlot<MarketStore>(MarketStore._);

  static MarketStore of(PluginHost host) => _slot.of(host);

  /// Beendet alles, was für [host] läuft.
  static void close(PluginHost host) => _slot.close(host);

  /// Etwas mehr als eine Anzeige gilt, damit sich eine gerade abgelaufene noch
  /// neu einstellen lässt.
  @override
  Duration get life => const Duration(days: listingDays + 5);

  Query query = const Query();
  PluginPlace? home;
  List<Bookmark> bookmarks = const [];
  List<SearchAlert> alerts = const [];
  Set<String> hidden = const {};
  List<Follow> follows = const [];

  /// Angefangene Anzeigen, die jüngste zuerst.
  List<Map<String, dynamic>> drafts = const [];

  /// Meldet, wenn etwas Gemerktes günstiger wird.
  bool tellsDrops = true;

  /// Der Hinweis zu öffentlichen Märkten war schon da.
  bool knowsOpen = false;

  /// Worum es in einem Gespräch geht, nach dessen Kennung.
  Map<String, Topic> topics = const {};

  /// Auffälliges in einem Gespräch. Es bleibt stehen, bis es jemand wegtippt.
  Map<String, Set<Risk>> warnings = const {};

  List<Ad>? _ads;
  static final _read = Expando<({Ad? ad})>();

  @override
  void notifyListeners() {
    _ads = null;
    super.notifyListeners();
  }

  @override
  void dispose() {
    for (final watch in _intros.values) {
      unawaited(watch.cancel());
    }
    super.dispose();
  }

  @override
  void changed() {
    _tell();
    _forgetGone();
    _removeExpired();
    _linkChats();
    _watchRisks();
  }

  /// Eigene laufende Anzeigen sollen auch neue Mitglieder verschlüsselter Märkte
  /// lesen können.
  @override
  bool keepsAlive(PluginCard card) =>
      _adOf(card)?.isVisible(DateTime.now()) ?? false;

  static Ad? _adOf(PluginCard card) => (_read[card] ??= (ad: Ad.of(card))).ad;

  /// Jede Anzeige einmal. Wurde sie erneut eingestellt, zählt die jüngste.
  List<Ad> get ads => _ads ??= () {
    final newest = <String, Ad>{};
    for (final card in cards) {
      final ad = _adOf(card);
      if (ad == null) continue;
      final known = newest[ad.id];
      if (known == null || known.card.at.isBefore(card.at)) newest[ad.id] = ad;
    }
    return newest.values.toList();
  }();

  /// Was in der Übersicht steht.
  List<Ad> get visible {
    final now = DateTime.now();
    return [
      for (final ad in ads)
        if (ad.isVisible(now) && !hidden.contains(ad.id)) ad,
    ];
  }

  List<Ad> get results => search(visible, query, home: home, typos: true);

  List<Ad> get mine => [
    for (final ad in ads)
      if (ad.card.isOwn) ad,
  ]..sort((a, b) => b.at.compareTo(a.at));

  Ad? ad(String? id) {
    for (final ad in ads) {
      if (ad.id == id) return ad;
    }
    return null;
  }

  // Gespräche und ihre Anzeigen.

  final _intros = <String, StreamSubscription<List<PluginCard>>>{};

  /// Die Anzeigen eines Gesprächs, soweit sie noch da sind.
  List<Ad> adsOf(PluginChat chat) => [
    if (topics[chat.id] case final topic?
        when topic.report == null || isReport(chat.id))
      for (final id in topic.ads) ?ad(id),
  ];

  /// Der Titel der Anzeige, um die es in einem Gespräch geht.
  String? titleOf(String chatId) => switch (topics[chatId]?.ads) {
    [final id, ...] => ad(id)?.listing.title,
    _ => null,
  };

  /// Ob es in einem Gespräch um eine gemeldete Anzeige geht.
  /// Eine fremde Meldung gilt nur, wenn man den Markt beaufsichtigt.
  bool isReport(String chatId) => switch (topics[chatId]?.report) {
    null => false,
    '' => true,
    final id => board(id)?.canModerate ?? false,
  };

  /// Gespräche zu einer Anzeige.
  List<PluginChat> chatsAbout(Ad ad) => [
    for (final chat in chats)
      if (topics[chat.id] case final topic?
          when topic.report == null && topic.ads.contains(ad.id))
        chat,
  ];

  /// Tests stellen die Uhr des Geräts hier vor.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  DateTime get now => clock();

  /// Wann Simul zuletzt versucht hat, eine abgelaufene Karte zu löschen.
  final _tried = <String, DateTime>{};

  /// Löscht eigene Anzeigen vom Server, wenn auch „Meine“ sie nicht mehr zeigt.
  ///
  /// Es zählt nur, wann der Server die Karte bekam: Den Beginn in der Karte
  /// setzt die Uhr eines Geräts. Geht die hiesige vor, bremst die jüngste Karte
  /// aller Märkte. In einem stillen Markt bleibt Altes deshalb länger stehen,
  /// dafür trifft es nie etwas, das noch läuft.
  void _removeExpired() {
    if (!restored) return;
    var latest = DateTime.fromMillisecondsSinceEpoch(0);
    for (final card in cards) {
      if (!card.pending && card.at.isAfter(latest)) latest = card.at;
    }
    final today = latest.isBefore(now) ? latest : now;
    final oldest = today.subtract(life);
    for (final card in cards) {
      if (!card.isOwn ||
          card.kind != listingKind ||
          card.pending ||
          !card.at.isBefore(oldest)) {
        continue;
      }
      final last = _tried[card.id];
      if (last != null && now.difference(last).abs() < _retry) continue;
      _tried[card.id] = now;
      // Nur diese eine Karte: Mit derselben Kennung kann es eine neuere geben.
      unawaited(_ignore(host.remove(card.roomId, card.id)));
    }
  }

  static const _retry = Duration(minutes: 5);

  /// Was gerade noch da war. Fehlt eines, ist das Gespräch verlassen, und was
  /// Simul sich dazu gemerkt hat, geht mit.
  Set<String> _present = const {};

  void _forgetGone() {
    final now = {for (final chat in chats) chat.id};
    final gone = _present.difference(now);
    _present = now;
    if (!restored || gone.isEmpty) return;
    gone.forEach(_checked.remove);
    for (final id in gone) {
      unawaited(_intros.remove(id)?.cancel());
      unawaited(_ignore(host.cancelReminder(meetReminder(id))));
    }
    if (gone.any(topics.containsKey)) {
      topics = {...topics}..removeWhere((id, _) => gone.contains(id));
      unawaited(_writeTopics());
    }
    if (gone.any(warnings.containsKey)) {
      warnings = {...warnings}..removeWhere((id, _) => gone.contains(id));
      unawaited(_writeWarnings());
    }
  }

  void _linkChats() {
    if (!restored) return;
    for (final chat in chats) {
      if (chat.isRequest ||
          chat.isGroup ||
          topics.containsKey(chat.id) ||
          _intros.containsKey(chat.id)) {
        continue;
      }
      unawaited(_link(chat));
    }
  }

  /// Liest aus dem Anfang eines Gesprächs, um welche Anzeige es geht, einmal je
  /// Gespräch und Gerät.
  Future<void> _link(PluginChat chat) async {
    var known = const <PluginCard>[];
    var searched = false;
    void look() {
      final topic = Topic.of(known, me: host.me.id, peer: chat.peer);
      // Erst wenn der Anfang da ist, steht fest, welche Karte die erste ist.
      if (topic == null || !searched || isClosed) return;
      unawaited(_intros[chat.id]?.cancel());
      unawaited(_remember(chat.id, topic));
    }

    _intros[chat.id] = host.cards(chat.id).listen((cards) {
      known = cards;
      look();
    }, onError: (Object _) {});
    try {
      for (var i = 0; i < 40 && !isClosed; i++) {
        if (await host.loadOlder(chat.id)) {
          searched = true;
          break;
        }
      }
    } on PluginException {
      // Bei der nächsten Änderung noch einmal.
      unawaited(_intros.remove(chat.id)?.cancel());
      return;
    }
    look();
  }

  Future<void> _remember(String chatId, Topic topic) {
    if (topics.containsKey(chatId)) return Future.value();
    topics = {...topics, chatId: topic};
    notifyListeners();
    return _writeTopics();
  }

  Future<void> _writeTopics() => _ignore(
    host.write('topics', {
      for (final MapEntry(:key, :value) in topics.entries) key: value.toJson(),
    }),
  );

  /// Der zuletzt geprüfte Text je Gespräch.
  final _checked = <String, String>{};

  void _watchRisks() {
    if (!restored) return;
    var found = false;
    for (final chat in chats) {
      final text = chat.lastText;
      if (text == null || chat.lastIsOwn || _checked[chat.id] == text) continue;
      _checked[chat.id] = text;
      final risks = risksIn(text, Risk.values.toSet()).toSet();
      final known = warnings[chat.id] ?? const {};
      if (known.containsAll(risks)) continue;
      warnings = {
        ...warnings,
        chat.id: {...known, ...risks},
      };
      found = true;
    }
    if (!found) return;
    unawaited(_writeWarnings());
    notifyListeners();
  }

  Future<void> dismissWarning(String chatId, Risk risk) {
    warnings = {
      for (final MapEntry(:key, :value) in warnings.entries)
        if (key != chatId)
          key: value
        else if (value.length > 1)
          key: {
            for (final other in value)
              if (other != risk) other,
          },
    };
    notifyListeners();
    return _writeWarnings();
  }

  Future<void> _writeWarnings() => _ignore(
    host.write('warnings', {
      for (final MapEntry(:key, :value) in warnings.entries)
        key: [for (final risk in value) risk.name],
    }),
  );

  bool isSaved(Ad ad) => bookmarks.any((b) => b.id == ad.id);

  /// Neue Treffer eines Suchauftrags. Eigene Anzeigen zählen nicht.
  List<Ad> news(SearchAlert alert) => [
    for (final ad in search(visible, alert.query, home: home))
      if (!ad.card.isOwn && ad.at.isAfter(alert.seen)) ad,
  ];

  int get newCount => {
    for (final alert in alerts)
      for (final ad in news(alert)) ad.id,
    for (final follow in follows)
      for (final ad in newsOf(follow)) ad.id,
  }.length;

  bool isFollowed(String userId) => follows.any((f) => f.id == userId);

  /// Neue Anzeigen von jemandem, dem man folgt.
  List<Ad> newsOf(Follow follow) => [
    for (final ad in adsBy(follow.id))
      if (ad.at.isAfter(follow.seen)) ad,
  ];

  /// Alle sichtbaren Anzeigen einer Person, die neueste zuerst.
  List<Ad> adsBy(String userId) => [
    for (final ad in visible)
      if (ad.card.sender.id == userId) ad,
  ]..sort((a, b) => b.at.compareTo(a.at));

  /// Bis zu diesem Zeitpunkt sind Treffer gemeldet. `null`, solange die Ablage
  /// nicht gelesen ist.
  int? _told;

  /// Meldet neue Treffer, jeden einmal und mehrere zusammen.
  void _tell() {
    final told = _told;
    if (told == null || !restored || !ready || isLoading) return;
    if (tellsDrops) _tellDrops();
    if (alerts.isEmpty && follows.isEmpty) return;
    final fresh = {
      for (final alert in alerts)
        for (final ad in news(alert))
          if (ad.at.millisecondsSinceEpoch > told) ad.id: ad,
      for (final follow in follows)
        for (final ad in newsOf(follow))
          if (ad.at.millisecondsSinceEpoch > told) ad.id: ad,
    }.values;
    if (fresh.isEmpty) return;
    final latest = fresh.map((ad) => ad.at.millisecondsSinceEpoch).reduce(max);
    _told = latest;
    unawaited(_ignore(host.write('told', latest)));
    host.notify(
      fresh.length == 1
          ? 'Neu: ${fresh.first.listing.title}, '
                '${fresh.first.listing.priceLabel}'
          : '${fresh.length} neue Anzeigen für dich',
    );
  }

  /// Meldet Gemerktes, das günstiger wurde. Jeder Preis zählt nur, wenn er unter
  /// dem zuletzt gemeldeten liegt; Hin- und Herändern bringt also nichts.
  void _tellDrops() {
    final texts = <String>[];
    final next = [
      for (final bookmark in bookmarks)
        if (_drop(bookmark) case final cents?)
          () {
            texts.add(
              'Günstiger: ${ad(bookmark.id)!.listing.title}, '
              'jetzt ${euros(cents)}',
            );
            return Bookmark(
              id: bookmark.id,
              title: bookmark.title,
              price: bookmark.price,
              cents: bookmark.cents,
              told: cents,
            );
          }()
        else
          bookmark,
    ];
    if (texts.isEmpty) return;
    bookmarks = next;
    unawaited(_ignore(host.write('saved', [for (final b in next) b.toJson()])));
    host.notify(
      texts.length == 1
          ? texts.single
          : '${texts.length} gemerkte Anzeigen sind günstiger',
    );
  }

  int? _drop(Bookmark bookmark) {
    final before = bookmark.told ?? bookmark.cents;
    final found = before == null ? null : ad(bookmark.id);
    if (found == null || !found.isVisible(DateTime.now())) return null;
    final now = found.listing.cents;
    return now != null && now < before! ? now : null;
  }

  Future<void> setKnowsOpen() {
    knowsOpen = true;
    return host.write('knowsOpen', true);
  }

  Future<void> setTellsDrops(bool value) {
    tellsDrops = value;
    notifyListeners();
    return host.write('quietDrops', value ? null : true);
  }

  Future<void> setFollowed(PluginUser user, bool followed) {
    follows = [
      if (followed) Follow(user.id, user.name, DateTime.now()),
      for (final other in follows)
        if (other.id != user.id) other,
    ];
    return _writeFollows();
  }

  Future<void> markFollowSeen(String userId) {
    follows = [
      for (final other in follows)
        other.id == userId
            ? Follow(other.id, other.name, DateTime.now())
            : other,
    ];
    return _writeFollows();
  }

  Future<void> _writeFollows() {
    notifyListeners();
    return host.write('follows', [for (final f in follows) f.toJson()]);
  }

  /// Eine Meldung, die nicht klappt, soll nichts anderes aufhalten.
  static Future<void> _ignore(Future<void> work) async {
    try {
      await work;
    } on PluginException {
      // Die Treffer stehen weiter unter Gemerkt.
    }
  }

  // Ablage auf dem Gerät.

  @override
  Future<void> restore() async {
    try {
      home = placeFrom(await host.read('home'));
      query = Query.fromJson(await host.read('query'));
      final saved = await host.read('saved');
      final searches = await host.read('searches');
      final away = await host.read('hidden');
      final unfinished = await host.read('draft');
      final started = await host.read('drafts');
      final people = await host.read('follows');
      tellsDrops = await host.read('quietDrops') != true;
      knowsOpen = await host.read('knowsOpen') == true;
      final known = await host.read('topics');
      final noticed = await host.read('warnings');
      bookmarks = [
        if (saved is List)
          for (final json in saved) ?Bookmark.fromJson(json),
      ];
      alerts = [
        if (searches is List)
          for (final json in searches) ?SearchAlert.fromJson(json),
      ];
      hidden = {if (away is List) ...away.whereType<String>()};
      drafts = [
        // Früher gab es nur einen.
        if (unfinished is Map<String, dynamic>) unfinished,
        if (started is List) ...started.whereType<Map<String, dynamic>>(),
      ];
      follows = [
        if (people is List)
          for (final json in people) ?Follow.fromJson(json),
      ];
      topics = {
        if (known is Map)
          for (final MapEntry(:key, :value) in known.entries)
            if (key is String) key: ?Topic.fromJson(value),
      };
      warnings = {
        if (noticed is Map)
          for (final MapEntry(:key, :value) in noticed.entries)
            if (key is String && value is List)
              key: {
                for (final risk in Risk.values)
                  if (value.contains(risk.name)) risk,
              },
      };
      if (await host.read('told') case final int told) _told = told;
    } finally {
      // Beim ersten Mal zählt der Zeitpunkt des Suchauftrags.
      _told ??= 0;
    }
  }

  Future<void> setQuery(Query value) {
    query = value;
    notifyListeners();
    // Suchwörter sind beim nächsten Start selten noch gemeint.
    return host.write('query', value.copyWith(words: '').toJson());
  }

  Future<void> setHome(PluginPlace? place) {
    home = place;
    notifyListeners();
    return host.write('home', place == null ? null : placeToData(place));
  }

  Future<void> setSaved(Ad ad, bool saved) {
    bookmarks = [
      if (saved)
        Bookmark(
          id: ad.id,
          title: ad.listing.title,
          price: ad.listing.priceLabel,
          cents: ad.listing.cents,
        ),
      for (final bookmark in bookmarks)
        if (bookmark.id != ad.id) bookmark,
    ];
    return _writeBookmarks();
  }

  Future<void> removeBookmark(String id) {
    bookmarks = [
      for (final bookmark in bookmarks)
        if (bookmark.id != id) bookmark,
    ];
    return _writeBookmarks();
  }

  Future<void> _writeBookmarks() {
    notifyListeners();
    return host.write('saved', [for (final b in bookmarks) b.toJson()]);
  }

  Future<void> addAlert(Query query) {
    alerts = [SearchAlert(query, DateTime.now()), ...alerts];
    return _writeAlerts();
  }

  Future<void> removeAlert(SearchAlert alert) {
    alerts = [
      for (final other in alerts)
        if (other != alert) other,
    ];
    return _writeAlerts();
  }

  /// Alles, was der Auftrag bisher gefunden hat, gilt als gesehen.
  Future<void> markSeen(SearchAlert alert) {
    alerts = [
      for (final other in alerts)
        other == alert ? SearchAlert(alert.query, DateTime.now()) : other,
    ];
    return _writeAlerts();
  }

  Future<void> _writeAlerts() {
    notifyListeners();
    return host.write('searches', [for (final a in alerts) a.toJson()]);
  }

  Future<void> hide(Ad ad) {
    // Das Älteste fällt weg, sonst wüchse die Liste ewig.
    final all = [...hidden, ad.id];
    hidden = all.skip(max(0, all.length - 500)).toSet();
    notifyListeners();
    return host.write('hidden', hidden.toList());
  }

  Future<void> unhideAll() {
    hidden = const {};
    notifyListeners();
    return host.write('hidden', null);
  }

  /// Legt einen Entwurf ab. Er ersetzt den mit derselben Kennung.
  Future<void> saveDraft(Map<String, dynamic> data) => _setDrafts([
    data,
    for (final other in drafts)
      if (other['key'] != data['key']) other,
  ]);

  Future<void> removeDraft(String key) => drafts.any((d) => d['key'] == key)
      ? _setDrafts([
          for (final other in drafts)
            if (other['key'] != key) other,
        ])
      : Future.value();

  Future<void> _setDrafts(List<Map<String, dynamic>> all) async {
    drafts = all.take(20).toList();
    notifyListeners();
    await host.write('drafts', drafts);
    await host.write('draft', null);
  }

  /// Vergisst Ort, Suchen, Gemerktes, Ausgeblendetes und Entwürfe auf diesem
  /// Gerät. Anzeigen und Gespräche bleiben.
  Future<void> forget() async {
    home = null;
    query = const Query();
    bookmarks = const [];
    alerts = const [];
    hidden = const {};
    drafts = const [];
    follows = const [];
    notifyListeners();
    for (final key in [
      'home',
      'query',
      'saved',
      'searches',
      'follows',
      'drafts',
      'hidden',
      'draft',
    ]) {
      await host.write(key, null);
    }
  }

  // Eigene Anzeigen.

  Future<void> publishAd(
    String boardId,
    Listing listing,
    List<CardImage> images,
  ) async {
    final draft = listing.toDraft(images);
    await publish(
      boardId,
      listingKind,
      draft.data,
      text: draft.text,
      images: images,
      key: listing.key,
    );
  }

  Entry<Object> _entry(Ad ad) => Entry(ad.card, ad.listing.key, ad, ad.at);

  Future<void> update(Ad ad, Listing listing, [List<CardImage>? images]) {
    final draft = listing.toDraft(images ?? ad.card.images);
    final before = ad.listing.place?.postcode ?? '';
    if (before.isNotEmpty && (listing.place?.postcode.isEmpty ?? true)) {
      // Bearbeitet bliebe das alte Gebiet auf dem Server lesbar.
      return repost(
        _entry(ad),
        draft.data,
        text: draft.text,
        images: draft.images,
      );
    }
    return revise(
      _entry(ad),
      draft.data,
      text: draft.text,
      images: draft.images,
    );
  }

  /// Stellt die Anzeige neu ein. Sie steht wieder oben, ihre Kennung bleibt.
  Future<void> renewAd(Ad ad) {
    final fresh = ad.listing.copyWith(
      until: dayOf(DateTime.now()).add(const Duration(days: listingDays)),
      state: ListingState.open,
    );
    final draft = fresh.toDraft(ad.card.images);
    return repost(_entry(ad), draft.data, text: draft.text);
  }

  Future<void> remove(Ad ad) => removeCard(ad.card);

  /// Entfernt alle geladenen Anzeigen von [sender] auf einem Markt.
  Future<void> removeAll(String boardId, String sender) async {
    for (final card in cards.toList()) {
      if (card.roomId == boardId &&
          card.kind == listingKind &&
          card.sender.id == sender) {
        await host.remove(boardId, card.id);
      }
    }
  }

  /// Trägt Leihtage ein, sofern sie noch frei sind.
  Future<void> book(Ad ad, DaySpan span) {
    if (!ad.listing.isFree(span)) {
      throw const PluginException('Diese Tage sind schon vergeben');
    }
    final today = dayOf(DateTime.now());
    return update(
      ad,
      ad.listing.copyWith(
        booked: [
          for (final old in ad.listing.booked)
            if (!old.to.isBefore(today)) old,
          span,
        ]..sort((a, b) => a.from.compareTo(b.from)),
      ),
    );
  }

  /// Pausiert alle sichtbaren eigenen Anzeigen oder nimmt sie wieder auf.
  Future<void> pauseAll(bool pause) async {
    final now = DateTime.now();
    for (final ad in mine) {
      if (ad.isExpired(now)) continue;
      final from = pause ? ListingState.open : ListingState.paused;
      if (ad.listing.state != from) continue;
      await update(
        ad,
        ad.listing.copyWith(
          state: pause ? ListingState.paused : ListingState.open,
        ),
      );
    }
  }

  /// Das Gespräch zu [ads], die alle derselben Person gehören. Der Server sieht
  /// nur, mit wem es beginnt, und eine zufällige Kennung.
  Future<String> contact(List<Ad> ads) async {
    for (final chat in chatsAbout(ads.first)) {
      final known = topics[chat.id]!.ads;
      if (ads.every((ad) => known.contains(ad.id))) return chat.id;
    }
    final id = await host.startChat(
      ads.first.card.sender.id,
      about: {'ref': newKey()},
      first: introDraft(ads),
    );
    await _remember(id, Topic([for (final ad in ads) ad.id]));
    return id;
  }

  /// Wer die Aufsicht über den Markt einer Anzeige hat, außer dem eigenen Konto
  /// und dem Absender.
  Future<List<PluginUser>> supervisors(Ad ad) async => [
    for (final member in await host.members(ad.card.roomId).first)
      if (member.moderates &&
          !member.isOwn &&
          member.user.id != ad.card.sender.id)
        member.user,
  ];

  /// Schickt eine Meldung verschlüsselt an die Aufsicht.
  Future<void> reportTo(PluginUser user, Ad ad, String reason) async {
    final id = await host.startChat(
      user.id,
      about: {'ref': newKey()},
      first: reportDraft(ad, reason),
    );
    await _remember(id, Topic([ad.id], report: ''));
  }
}
