import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show newKey;
import '../../plugin/kit/guard.dart';
import '../../plugin/kit/store.dart';
import 'days.dart';
import 'deal.dart';
import 'listing.dart';
import 'search.dart';

/// Eine gemerkte Anzeige mit dem Stand von damals.
class Bookmark {
  const Bookmark({
    required this.id,
    required this.title,
    required this.price,
    this.cents,
  });

  final String id;
  final String title;
  final String price;
  final int? cents;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'price': price,
    'cents': ?cents,
  };

  static Bookmark? fromJson(Object? json) => switch (json) {
    {'id': final String id, 'title': final String title} => Bookmark(
      id: id,
      title: title,
      price: json['price'] is String ? json['price'] as String : '',
      cents: json['cents'] is int ? json['cents'] as int : null,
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
  Map<String, dynamic>? draft;

  /// Zu welcher Anzeige ein Gespräch gehört, nach dessen Kennung.
  Map<String, String> links = const {};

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

  List<Ad> get results => search(visible, query, home: home);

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

  /// Die Anzeige eines Gesprächs, falls sie noch zu sehen ist.
  Ad? adOf(PluginChat chat) => switch (links[chat.id]) {
    final id? => ad(id),
    null => null,
  };

  /// Gespräche zu einer Anzeige.
  List<PluginChat> chatsAbout(Ad ad) => [
    for (final chat in chats)
      if (links[chat.id] == ad.id) chat,
  ];

  void _linkChats() {
    if (!restored) return;
    for (final chat in chats) {
      if (chat.isRequest ||
          chat.isGroup ||
          links.containsKey(chat.id) ||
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
      final id = adIdIn(known, me: host.me.id, peer: chat.peer);
      // Erst wenn der Anfang da ist, steht fest, welche Karte die erste ist.
      if (id == null || !searched || isClosed) return;
      unawaited(_intros[chat.id]?.cancel());
      unawaited(_remember(chat.id, id));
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

  Future<void> _remember(String chatId, String adId) {
    if (links[chatId] == adId) return Future.value();
    links = {...links, chatId: adId};
    notifyListeners();
    return _ignore(host.write('links', links));
  }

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
  }.length;

  /// Bis zu diesem Zeitpunkt sind Treffer gemeldet. `null`, solange die Ablage
  /// nicht gelesen ist.
  int? _told;

  /// Meldet neue Treffer der Suchaufträge, jeden einmal und mehrere zusammen.
  void _tell() {
    final told = _told;
    if (told == null || !ready || isLoading || alerts.isEmpty) return;
    final fresh = {
      for (final alert in alerts)
        for (final ad in news(alert))
          if (ad.at.millisecondsSinceEpoch > told) ad.id: ad,
    }.values;
    if (fresh.isEmpty) return;
    final latest = fresh.map((ad) => ad.at.millisecondsSinceEpoch).reduce(max);
    _told = latest;
    unawaited(_ignore(host.write('told', latest)));
    final text = fresh.length == 1
        ? 'Neuer Treffer: ${fresh.first.listing.title}, '
              '${fresh.first.listing.priceLabel}'
        : '${fresh.length} neue Treffer für deine Suchaufträge';
    host.notify(text);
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
      final known = await host.read('links');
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
      if (unfinished is Map<String, dynamic>) draft = unfinished;
      links = {
        if (known is Map)
          for (final MapEntry(:key, :value) in known.entries)
            if (key is String && value is String) key: value,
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

  Future<void> setDraft(Map<String, dynamic>? data) {
    draft = data;
    notifyListeners();
    return host.write('draft', data);
  }

  /// Vergisst Ort, Suchen, Gemerktes, Ausgeblendetes und den Entwurf auf diesem
  /// Gerät. Anzeigen und Gespräche bleiben.
  Future<void> forget() async {
    home = null;
    query = const Query();
    bookmarks = const [];
    alerts = const [];
    hidden = const {};
    draft = null;
    notifyListeners();
    for (final key in [
      'home',
      'query',
      'saved',
      'searches',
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
      if (card.roomId == boardId && card.sender.id == sender) {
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

  /// Das Gespräch zu einer Anzeige. Der Server sieht nur, mit wem es beginnt,
  /// und eine zufällige Kennung.
  Future<String> contact(Ad ad) async {
    if (chatsAbout(ad).firstOrNull case final known?) return known.id;
    final id = await host.startChat(
      ad.card.sender.id,
      about: {'ref': newKey()},
      first: introDraft(ad),
    );
    await _remember(id, ad.id);
    return id;
  }
}
