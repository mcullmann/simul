import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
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

/// Alles, was die Seiten des Marktplatzes gemeinsam brauchen. Je Bereich gibt es
/// einen, solange Simul den [PluginHost] hält.
class MarketStore extends ChangeNotifier {
  MarketStore._(this.host) {
    unawaited(_restore());
    _boards = host.boards().listen(_onBoards, onError: _onError);
    _chats = host.chats().listen((chats) {
      this.chats = chats;
      notifyListeners();
    }, onError: (_) {});
    addListener(_tell);
  }

  static final _stores = Expando<MarketStore>();

  static MarketStore of(PluginHost host) =>
      _stores[host] ??= MarketStore._(host);

  /// Beendet alles, was für [host] läuft.
  static void close(PluginHost host) {
    _stores[host]?.dispose();
    _stores[host] = null;
  }

  late final StreamSubscription<List<PluginBoard>> _boards;
  late final StreamSubscription<List<PluginChat>> _chats;
  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    unawaited(_boards.cancel());
    unawaited(_chats.cancel());
    for (final watch in _watching.values) {
      unawaited(watch.cancel());
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  /// So viele Abschnitte lädt eine Tafel von selbst nach.
  static const _maxLoads = 15;

  final PluginHost host;
  List<PluginBoard> boards = const [];

  /// Märkte, in die jemand eingeladen hat.
  List<PluginBoard> invitations = const [];
  List<PluginChat> chats = const [];

  /// Ob die Tafeln schon gemeldet wurden.
  bool ready = false;
  String? error;

  Query query = const Query();
  PluginPlace? home;
  List<Bookmark> bookmarks = const [];
  List<SearchAlert> alerts = const [];
  Set<String> hidden = const {};
  Map<String, dynamic>? draft;

  final _cards = <String, List<PluginCard>>{};
  final _watching = <String, StreamSubscription<List<PluginCard>>>{};
  final _complete = <String>{};
  final _loading = <String>{};
  List<Ad>? _ads;

  bool get isLoading => _loading.isNotEmpty;

  /// Ob es auf einer Tafel noch Älteres gibt.
  bool get hasOlder => boards.any((b) => !_complete.contains(b.id));

  /// Jede Anzeige einmal. Wurde sie erneut eingestellt, zählt die jüngste.
  List<Ad> get ads => _ads ??= () {
    final newest = <String, Ad>{};
    for (final cards in _cards.values) {
      for (final card in cards) {
        final ad = Ad.of(card);
        if (ad == null) continue;
        final known = newest[ad.id];
        if (known == null || known.card.at.isBefore(card.at)) {
          newest[ad.id] = ad;
        }
      }
    }
    return newest.values.toList();
  }();

  /// Was in der Übersicht steht.
  List<Ad> get visible {
    final now = DateTime.now();
    return [
      for (final ad in ads)
        if (ad.listing.isVisible(now) && !hidden.contains(ad.id)) ad,
    ];
  }

  List<Ad> get results => search(visible, query, home: home);

  List<Ad> get mine => [
    for (final ad in ads)
      if (ad.card.isOwn) ad,
  ]..sort((a, b) => b.card.at.compareTo(a.card.at));

  Ad? ad(String? id) {
    for (final ad in ads) {
      if (ad.id == id) return ad;
    }
    return null;
  }

  /// Gespräche zu einer Anzeige.
  List<PluginChat> chatsAbout(Ad ad) => [
    for (final chat in chats)
      if (adIdOf(chat, host.me.id) == ad.id) chat,
  ];

  bool isSaved(Ad ad) => bookmarks.any((b) => b.id == ad.id);

  /// Neue Treffer eines Suchauftrags. Eigene Anzeigen zählen nicht.
  List<Ad> news(SearchAlert alert) => [
    for (final ad in search(visible, alert.query, home: home))
      if (!ad.card.isOwn && ad.card.at.isAfter(alert.seen)) ad,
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
          if (ad.card.at.millisecondsSinceEpoch > told) ad.id: ad,
    }.values;
    if (fresh.isEmpty) return;
    final latest = fresh
        .map((ad) => ad.card.at.millisecondsSinceEpoch)
        .reduce(max);
    _told = latest;
    unawaited(_ignore(host.write('told', latest)));
    final text = fresh.length == 1
        ? 'Neuer Treffer: ${fresh.first.listing.title}, '
              '${fresh.first.listing.priceLabel}'
        : '${fresh.length} neue Treffer für deine Suchaufträge';
    unawaited(_ignore(host.notify(text)));
  }

  /// Eine Meldung, die nicht klappt, soll nichts anderes aufhalten.
  static Future<void> _ignore(Future<void> work) async {
    try {
      await work;
    } on PluginException {
      // Die Treffer stehen weiter unter Gemerkt.
    }
  }

  void _onError(Object error) {
    this.error = '$error';
    ready = true;
    notifyListeners();
  }

  void _onBoards(List<PluginBoard> boards) {
    this.boards = [
      for (final board in boards)
        if (board.joined && !board.invited) board,
    ];
    invitations = [
      for (final board in boards)
        if (board.invited) board,
    ];
    ready = true;
    error = null;
    final ids = {for (final board in this.boards) board.id};
    for (final id in _watching.keys.toList()) {
      if (ids.contains(id)) continue;
      unawaited(_watching.remove(id)?.cancel());
      _cards.remove(id);
      _complete.remove(id);
      _ads = null;
    }
    for (final id in ids) {
      if (_watching.containsKey(id)) continue;
      _watching[id] = host.cards(id).listen((cards) {
        _cards[id] = cards;
        _ads = null;
        notifyListeners();
      }, onError: _onError);
      unawaited(_fill(id));
    }
    notifyListeners();
  }

  /// Lädt nach, bis alles da ist, was noch gelten kann. Ältere Anzeigen sind
  /// abgelaufen.
  Future<void> _fill(String id) async {
    final limit = DateTime.now().subtract(
      const Duration(days: listingDays + 5),
    );
    for (var i = 0; i < _maxLoads; i++) {
      final oldest = _cards[id]?.firstOrNull;
      if (oldest != null && oldest.at.isBefore(limit)) {
        _complete.add(id);
        notifyListeners();
        return;
      }
      if (!await _loadBoard(id)) return;
    }
  }

  /// `false`: Der Anfang ist erreicht oder es ging nicht.
  Future<bool> _loadBoard(String id) async {
    if (_complete.contains(id) || !_loading.add(id)) return false;
    notifyListeners();
    try {
      if (await host.loadOlder(id)) _complete.add(id);
      return !_complete.contains(id);
    } on PluginException {
      return false;
    } finally {
      _loading.remove(id);
      notifyListeners();
    }
  }

  Future<void> loadOlder() =>
      Future.wait([for (final board in boards) _loadBoard(board.id)]);

  // Ablage auf dem Gerät.

  Future<void> _restore() async {
    try {
      home = placeFrom(await host.read('home'));
      query = Query.fromJson(await host.read('query'));
      final saved = await host.read('saved');
      final searches = await host.read('searches');
      final away = await host.read('hidden');
      final unfinished = await host.read('draft');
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
      if (await host.read('told') case final int told) _told = told;
    } on PluginException {
      // Ohne Ablage geht es mit leeren Listen weiter.
    }
    // Beim ersten Mal zählt der Zeitpunkt des Suchauftrags.
    _told ??= 0;
    notifyListeners();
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

  /// Ob man fremde Anzeigen auf diesem Markt entfernen darf.
  bool moderates(Ad ad) =>
      boards.any((b) => b.id == ad.card.roomId && b.canModerate);

  // Eigene Anzeigen.

  Future<void> publish(
    String boardId,
    Listing listing,
    List<CardImage> images,
  ) => host.post(boardId, listing.toDraft(images));

  Future<void> update(Ad ad, Listing listing, [List<CardImage>? images]) =>
      host.edit(
        ad.card.roomId,
        ad.card.id,
        listing.toDraft(images ?? ad.card.images),
      );

  /// Stellt die Anzeige neu ein. Sie steht wieder oben, ihre Kennung bleibt.
  Future<void> renew(Ad ad) async {
    final fresh = ad.listing.copyWith(
      until: dayOf(DateTime.now()).add(const Duration(days: listingDays)),
      state: ListingState.open,
    );
    await host.post(ad.card.roomId, fresh.toDraft(ad.card.images));
    await host.remove(ad.card.roomId, ad.card.id);
  }

  Future<void> remove(Ad ad) => host.remove(ad.card.roomId, ad.card.id);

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

  Future<String> contact(Ad ad) => host.startChat(
    ad.card.sender.id,
    about: aboutAd(ad),
    first: introDraft(ad),
  );

  static final _random = Random.secure();

  /// Eine neue Kennung für eine Anzeige.
  static String newKey() =>
      [for (var i = 0; i < 16; i++) _random.nextInt(36).toRadixString(36)]
          .join();
}
