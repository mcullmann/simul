import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
import 'calendar.dart';
import 'categories.dart';
import 'chat_parts.dart';
import 'days.dart';
import 'deal.dart';
import 'edit_page.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'report_sheet.dart';
import 'search.dart';
import 'seller_page.dart';
import 'store.dart';

/// Eine Anzeige mit allem, was sie sagt, und dem Weg zum Gespräch.
class AdPage extends StatefulWidget {
  const AdPage({
    super.key,
    required this.host,
    required this.adId,
    this.initial,
  });

  final PluginHost host;
  final String adId;

  /// Bleibt stehen, falls die Anzeige währenddessen verschwindet.
  final Ad? initial;

  @override
  State<AdPage> createState() => _AdPageState();
}

class _AdPageState extends State<AdPage> {
  late final _store = MarketStore.of(widget.host);
  bool _busy = false;
  DaySpan? _span;

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await attempt(context, action, done: done);
    if (mounted) setState(() => _busy = false);
  }

  /// Beginnt das Gespräch und schickt [send] hinterher.
  Future<void> _talk(Ad ad, Future<void> Function(String chatId) send) async {
    final navigator = Navigator.of(context);
    String? chat;
    await _run(() async {
      final id = await _store.contact([ad]);
      await send(id);
      chat = id;
    });
    if (chat case final id?) {
      navigator.pop();
      widget.host.openChat(id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final current = _store.ad(widget.adId);
      final ad = current ?? widget.initial;
      if (ad == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.sell_outlined,
            text: 'Diese Anzeige gibt es nicht mehr',
          ),
        );
      }
      final gone = current == null;
      return Scaffold(
        appBar: AppBar(
          title: Text(categoryOf(ad.listing.category).label),
          actions: [
            if (!ad.card.isOwn && !gone) ...[
              SaveButton(
                saved: _store.isSaved(ad),
                onPressed: () => _store.setSaved(ad, !_store.isSaved(ad)),
              ),
              _menu(ad),
            ],
            const SizedBox(width: 4),
          ],
        ),
        bottomNavigationBar: gone || ad.card.isOwn ? null : _contactBar(ad),
        body: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 860;
            final side = sideMargin(box.maxWidth, wide ? 1080 : 680);
            final pictures = ad.card.images.isEmpty
                ? null
                : _Gallery(host: widget.host, images: ad.card.images);
            if (!wide || pictures == null) {
              return ListView(
                padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                children: [?pictures, ..._details(context, ad, gone)],
              );
            }
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: pictures,
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    flex: 5,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: _details(context, ad, gone),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  List<Widget> _details(BuildContext context, Ad ad, bool gone) {
    final skin = context.skin;
    final listing = ad.listing;
    final category = categoryOf(listing.category);
    final muted = TextStyle(color: skin.textMuted);
    final distance = distanceKm(listing, _store.home);
    final facts = [
      if (listing.condition case final condition?) ('Zustand', condition.label),
      if (category.parts[listing.part] case final part?) ('Art', part),
      for (final attribute in category.attributes)
        if (listing.attributes[attribute.id] case final value?)
          (attribute.label, attribute.show(value)),
      if (listing.type == ListingType.lend && listing.deposit != null)
        ('Kaution', euros(listing.deposit!)),
      if (listing.swapFor.isNotEmpty) ('Tausche gegen', listing.swapFor),
      (
        'Übergabe',
        [
          if (listing.pickup) 'Abholung',
          if (listing.shipping)
            listing.shippingCents == null
                ? 'Versand'
                : 'Versand ${euros(listing.shippingCents!)}',
        ].join(' oder ').replaceFirst(RegExp(r'^$'), 'Nach Absprache'),
      ),
    ];
    return [
      const SizedBox(height: 12),
      if (gone)
        const Notice(
          icon: Icons.info_outline,
          text: 'Diese Anzeige gibt es nicht mehr.',
        )
      else if (ad.isExpired(DateTime.now()))
        const Notice(
          icon: Icons.schedule,
          text: 'Diese Anzeige ist abgelaufen.',
        )
      else if (listing.state != ListingState.open)
        Notice(icon: Icons.info_outline, text: listing.state.label),
      Semantics(
        header: true,
        child: EmojiText(
          listing.title,
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 6),
      PriceText(listing, size: 22),
      const SizedBox(height: 8),
      Text(
        [
          listing.type.label,
          if (listing.place case final place?) PlaceField.show(place),
          if (distance != null) showDistance(distance),
          ago(ad.at, DateTime.now()),
        ].join(' · '),
        style: muted,
      ),
      if (listing.text.isNotEmpty) ...[
        const SizedBox(height: 18),
        SelectionArea(
          child: EmojiText(
            listing.text,
            style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
          ),
        ),
      ],
      const SizedBox(height: 18),
      Details(facts),
      if (listing.type == ListingType.lend) ...[
        const Heading('Wann ist es frei?'),
        SpanCalendar(
          booked: listing.booked,
          value: _span,
          onChanged: ad.card.isOwn || gone
              ? null
              : (span) => setState(() => _span = span),
        ),
        if (_span case final span?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton.icon(
              key: const Key('market-borrow'),
              onPressed: _busy ? null : () => _borrow(ad, span),
              icon: const Icon(Icons.event_available_outlined),
              label: Text('${span.label} anfragen'),
            ),
          ),
      ],
      const SizedBox(height: 18),
      if (ad.card.isOwn) _OwnerTools(store: _store, ad: ad) else _seller(ad),
    ];
  }

  Widget _seller(Ad ad) {
    final skin = context.skin;
    final sender = ad.card.sender;
    final others = _store.visible
        .where((o) => o.card.sender.id == sender.id && o.id != ad.id)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 14),
        InkWell(
          key: const Key('market-seller'),
          onTap: () =>
              openPage(context, SellerPage(host: widget.host, seller: sender)),
          child: Row(
            children: [
              widget.host.avatar(sender),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(
                      sender.name,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [
                        ad.listing.isTrader ? 'Gewerblich' : 'Privat',
                        if (others.isNotEmpty) '${others.length + 1} Anzeigen',
                      ].join(' · '),
                      style: TextStyle(color: skin.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
        if (ad.listing.imprint.isNotEmpty) ...[
          const SizedBox(height: 10),
          SelectionArea(
            child: Text(
              ad.listing.imprint,
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          ),
        ],
        if (ad.listing.isTrader && ad.listing.imprint.isEmpty)
          const Notice(
            key: Key('market-no-imprint'),
            text:
                'Wer gewerblich anbietet, muss Name, Anschrift und Kontakt '
                'nennen. Hier fehlt das.',
          ),
        if (others.isNotEmpty) ...[
          const Heading('Weitere Anzeigen'),
          for (final other in others.take(4))
            AdLine(
              host: widget.host,
              ad: other,
              onTap: () => openPage(
                context,
                AdPage(host: widget.host, adId: other.id, initial: other),
              ),
            ),
        ],
      ],
    );
  }

  Widget _contactBar(Ad ad) {
    final chats = _store.chatsAbout(ad);
    final canOffer =
        ad.listing.type != ListingType.give &&
        ad.listing.type != ListingType.lend;
    return BottomActions(
      secondary: canOffer
          ? OutlinedButton(
              key: const Key('market-offer'),
              onPressed: _busy ? null : () => _offer(ad),
              child: const Text('Preis vorschlagen'),
            )
          : null,
      primary: FilledButton(
        key: const Key('market-contact'),
        onPressed: _busy
            ? null
            : chats.isEmpty
            ? () => _write(ad)
            : () {
                Navigator.pop(context);
                widget.host.openChat(chats.first.id);
              },
        child: Text(chats.isEmpty ? 'Schreiben' : 'Zum Gespräch'),
      ),
    );
  }

  Future<void> _write(Ad ad) async {
    final text = await openSheet<String>(context, FirstMessage(ads: [ad]));
    if (text == null || !mounted) return;
    await _talk(ad, (chat) => widget.host.sendText(chat, text));
  }

  Future<void> _offer(Ad ad) async {
    final offer = await showOfferDialog(context, ad.listing);
    if (offer == null || !mounted) return;
    await _talk(ad, (chat) => widget.host.post(chat, offer.toDraft()));
  }

  Future<void> _borrow(Ad ad, DaySpan span) {
    final listing = ad.listing;
    final cents = listing.priceKind == PriceKind.onRequest
        ? null
        : switch (listing.unit) {
            PriceUnit.day => (listing.cents ?? 0) * span.days,
            PriceUnit.once => listing.cents ?? 0,
            _ => null,
          };
    return _talk(
      ad,
      (chat) => widget.host.post(
        chat,
        Offer(
          span: span,
          cents: cents != null && cents <= maxCents ? cents : null,
        ).toDraft(),
      ),
    );
  }

  Widget _menu(Ad ad) => PopupMenuButton<VoidCallback>(
    key: const Key('market-ad-menu'),
    tooltip: 'Mehr',
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () async {
          final navigator = Navigator.of(context);
          await _store.hide(ad);
          navigator.pop();
        },
        child: const MenuLine(Icons.visibility_off_outlined, 'Ausblenden'),
      ),
      PopupMenuItem(
        value: () => _report(ad),
        child: const MenuLine(Icons.flag_outlined, 'Melden'),
      ),
      PopupMenuItem(
        value: () => _block(ad),
        child: MenuLine(Icons.block, '${ad.card.sender.name} blockieren'),
      ),
      if (_store.moderates(ad.card.roomId))
        PopupMenuItem(
          value: () => _takeDown(ad),
          child: const MenuLine(Icons.delete_outline, 'Vom Markt entfernen'),
        ),
      if (_store.moderates(ad.card.roomId))
        PopupMenuItem(
          value: () => _exclude(ad),
          child: MenuLine(
            Icons.person_remove_outlined,
            '${ad.card.sender.name} ausschließen',
          ),
        ),
    ],
  );

  Future<void> _report(Ad ad) async {
    var supervisors = const <PluginUser>[];
    try {
      supervisors = await _store
          .supervisors(ad)
          .timeout(const Duration(seconds: 5), onTimeout: () => const []);
    } on PluginException {
      // Dann bleibt der Betreiber des Servers.
    }
    if (!mounted) return;
    final sent = await openSheet<bool>(
      context,
      ReportSheet(store: _store, ad: ad, supervisors: supervisors),
    );
    if (sent == true && mounted) showNote(context, 'Gemeldet');
  }

  Future<void> _takeDown(Ad ad) async {
    final navigator = Navigator.of(context);
    final sure = await confirm(
      context,
      title: 'Anzeige vom Markt entfernen?',
      text:
          '„${ad.listing.title}“ verschwindet für alle. ${ad.card.sender.name} '
          'kann eine neue aufgeben.',
      action: 'Entfernen',
    );
    if (!sure) return;
    await _run(() async {
      await _store.remove(ad);
      navigator.pop();
    });
  }

  Future<void> _exclude(Ad ad) async {
    final navigator = Navigator.of(context);
    final count = _store.ads
        .where(
          (other) =>
              other.card.roomId == ad.card.roomId &&
              other.card.sender.id == ad.card.sender.id,
        )
        .length;
    final sure = await confirm(
      context,
      title: '${ad.card.sender.name} vom Markt ausschließen?',
      text:
          '${count == 1 ? 'Eine Anzeige verschwindet' : '$count Anzeigen verschwinden'}, '
          'neue sind dort nicht mehr möglich.',
      action: 'Ausschließen',
    );
    if (!sure) return;
    await _run(() async {
      await widget.host.excludeFromBoard(ad.card.roomId, ad.card.sender.id);
      await _store.removeAll(ad.card.roomId, ad.card.sender.id);
      navigator.pop();
    });
  }

  Future<void> _block(Ad ad) async {
    final navigator = Navigator.of(context);
    final sure = await confirm(
      context,
      title: '${ad.card.sender.name} blockieren?',
      text: 'Du siehst keine Anzeigen und Nachrichten mehr von dieser Person.',
      action: 'Blockieren',
    );
    if (!sure) return;
    await _run(() async {
      await widget.host.block(ad.card.sender.id);
      navigator.pop();
    });
  }
}

class _Gallery extends StatefulWidget {
  const _Gallery({required this.host, required this.images});

  final PluginHost host;
  final List<PluginImage> images;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  int _shown = 0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final images = widget.images;
    final shown = _shown.clamp(0, images.length - 1);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(skin.cardRadius),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(
              color: skin.surfaceRaised,
              child: GestureDetector(
                onTap: () => openPage(
                  context,
                  _FullImages(
                    host: widget.host,
                    images: images,
                    start: shown,
                    onShown: (i) => setState(() => _shown = i),
                  ),
                ),
                onHorizontalDragEnd: (drag) {
                  final speed = drag.primaryVelocity ?? 0;
                  final next = shown + (speed < 0 ? 1 : -1);
                  if (speed != 0 && next >= 0 && next < images.length) {
                    setState(() => _shown = next);
                  }
                },
                child: Semantics(
                  image: true,
                  label: 'Bild ${shown + 1} von ${images.length}',
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: SizedBox.expand(
                          key: ValueKey(shown),
                          child: widget.host.picture(
                            images[shown],
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      if (images.length > 1)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Tag('${shown + 1} von ${images.length}'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (images.length > 1)
          SizedBox(
            height: 68,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(top: 8),
              itemCount: images.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () => setState(() => _shown = i),
                  child: Container(
                    width: 60,
                    clipBehavior: Clip.antiAlias,
                    foregroundDecoration: BoxDecoration(
                      border: Border.all(
                        color: i == shown ? skin.accent : Colors.transparent,
                        width: 2.5,
                      ),
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(skin.controlRadius),
                    ),
                    child: widget.host.picture(images[i]),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Alle Bilder in groß: wischen, Pfeile und Pfeiltasten, vergrößern.
class _FullImages extends StatefulWidget {
  const _FullImages({
    required this.host,
    required this.images,
    required this.start,
    required this.onShown,
  });

  final PluginHost host;
  final List<PluginImage> images;
  final int start;
  final ValueChanged<int> onShown;

  @override
  State<_FullImages> createState() => _FullImagesState();
}

class _FullImagesState extends State<_FullImages> {
  late final _pages = PageController(initialPage: widget.start);
  late int _shown = widget.start;
  final _zoom = TransformationController();

  /// Vergrößert schiebt der Finger das Bild, statt zu blättern.
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _go(int step) {
    final next = _shown + step;
    if (next < 0 || next >= widget.images.length) return;
    _pages.jumpToPage(next);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.images.length;
    Widget arrow(IconData icon, String label, int step) => IconButton(
      tooltip: label,
      onPressed: _shown + step < 0 || _shown + step >= count
          ? null
          : () => _go(step),
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white24,
      ),
      icon: Icon(icon),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: count > 1
                ? Text(
                    '${_shown + 1} von $count',
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  )
                : null,
            actions: [
              if (count > 1) ...[
                arrow(Icons.chevron_left, 'Vorheriges Bild', -1),
                arrow(Icons.chevron_right, 'Nächstes Bild', 1),
              ],
            ],
          ),
          body: PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: count,
            onPageChanged: (i) {
              _zoom.value = Matrix4.identity();
              setState(() => _shown = i);
              widget.onShown(i);
            },
            itemBuilder: (context, i) => InteractiveViewer(
              transformationController: i == _shown ? _zoom : null,
              maxScale: 5,
              child: SizedBox.expand(
                child: widget.host.picture(
                  widget.images[i],
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Die erste Nachricht: ein Vorschlag zum Antippen oder eigene Worte.
class FirstMessage extends StatefulWidget {
  const FirstMessage({super.key, required this.ads});

  /// Alle von derselben Person.
  final List<Ad> ads;

  @override
  State<FirstMessage> createState() => _FirstMessageState();
}

class _FirstMessageState extends State<FirstMessage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<String> get _ideas => switch (widget.ads.first.listing.type) {
    _ when widget.ads.length > 1 => const [
      'Hallo, ich nehme gern alles zusammen. Ist das noch da?',
      'Hallo, kannst du das zusammen verschicken?',
    ],
    ListingType.want => const [
      'Hallo, ich habe so etwas. Möchtest du ein Foto sehen?',
      'Hallo, suchst du noch?',
    ],
    ListingType.help => const [
      'Hallo, ich könnte deine Hilfe brauchen. Wann passt es dir?',
      'Hallo, was müsste ich dafür vorbereiten?',
    ],
    _ => const [
      'Hallo, ist das noch da?',
      'Hallo, ich nehme es gern. Wann kann ich es abholen?',
      'Hallo, kannst du mir noch ein Foto schicken?',
    ],
  };

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Nachricht an ${widget.ads.first.card.sender.name}',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      for (final idea in _ideas)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _text.text = idea),
            child: Text(idea),
          ),
        ),
      const SizedBox(height: 8),
      TextField(
        key: const Key('market-first-text'),
        controller: _text,
        minLines: 2,
        maxLines: 6,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'Deine Nachricht'),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('market-first-send'),
        onPressed: _text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _text.text.trim()),
        child: const Text('Senden'),
      ),
    ],
  );
}

/// Was der Besitzer mit seiner Anzeige tun kann.
class _OwnerTools extends StatelessWidget {
  const _OwnerTools({required this.store, required this.ad});

  final MarketStore store;
  final Ad ad;

  @override
  Widget build(BuildContext context) {
    final host = store.host;
    final matches = counterparts(ad.listing, store.visible, me: host.me.id);
    final chats = store.chatsAbout(ad);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Heading(
          chats.isEmpty
              ? 'Deine Anzeige'
              : 'Deine Anzeige, ${chats.length} '
                    '${chats.length == 1 ? 'Gespräch' : 'Gespräche'}',
        ),
        for (final chat in chats)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.chat_bubble_outline),
            title: EmojiText(chat.name),
            subtitle: chat.lastText == null
                ? null
                : EmojiText(
                    chat.lastText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: chat.unread > 0 ? CountBadge(count: chat.unread) : null,
            onTap: () {
              Navigator.pop(context);
              host.openChat(chat.id);
            },
          ),
        AdStateChips(store: store, ad: ad),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('market-edit'),
              onPressed: () => openPage(context, EditPage(host: host, ad: ad)),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Bearbeiten'),
            ),
            OutlinedButton.icon(
              key: const Key('market-renew'),
              onPressed: () => attempt(
                context,
                () => store.renewAd(ad),
                done: 'Steht wieder ganz oben, für $listingDays Tage',
              ),
              icon: const Icon(Icons.autorenew, size: 18),
              label: const Text('Neu einstellen'),
            ),
            OutlinedButton.icon(
              key: const Key('market-remove'),
              onPressed: () => removeAd(context, store, ad, close: true),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Löschen'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Zu sehen bis ${showDay(ad.until)}',
          style: TextStyle(color: context.skin.textMuted, fontSize: 13),
        ),
        if (matches.isNotEmpty) ...[
          Heading(
            ad.listing.type.isWanted
                ? 'Das könnte passen'
                : 'Danach wird gesucht',
          ),
          for (final match in matches)
            AdLine(
              host: host,
              ad: match,
              onTap: () => openPage(
                context,
                AdPage(host: host, adId: match.id, initial: match),
              ),
            ),
        ],
      ],
    );
  }
}

/// Fragt nach und löscht eine eigene Anzeige.
Future<void> removeAd(
  BuildContext context,
  MarketStore store,
  Ad ad, {
  bool close = false,
}) async {
  final navigator = Navigator.of(context);
  final sure = await confirm(
    context,
    title: 'Anzeige löschen?',
    text:
        '„${ad.listing.title}“ verschwindet für alle. Deine Gespräche dazu '
        'bleiben.',
    action: 'Löschen',
  );
  if (!sure || !context.mounted) return;
  final gone = await attempt(context, () => store.remove(ad));
  if (gone && close) navigator.pop();
}

/// Frei, reserviert, pausiert oder vergeben.
class AdStateChips extends StatelessWidget {
  const AdStateChips({super.key, required this.store, required this.ad});

  final MarketStore store;
  final Ad ad;

  @override
  Widget build(BuildContext context) => Choices(
    values: ListingState.values,
    selected: (state) => ad.listing.state == state,
    label: (state) => state.label,
    keyOf: (state) => Key('market-state-${state.name}'),
    onTap: (state) => attempt(
      context,
      () => store.update(ad, ad.listing.copyWith(state: state)),
    ),
  );
}
