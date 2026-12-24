import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'calendar.dart';
import 'categories.dart';
import 'chat_parts.dart';
import 'days.dart';
import 'deal.dart';
import 'edit_page.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'search.dart';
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
      final id = await _store.contact(ad);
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
        const _Notice(
          icon: Icons.info_outline,
          text: 'Diese Anzeige gibt es nicht mehr.',
        )
      else if (listing.isExpired(DateTime.now()))
        const _Notice(
          icon: Icons.schedule,
          text: 'Diese Anzeige ist abgelaufen.',
        )
      else if (listing.state != ListingState.open)
        _Notice(icon: Icons.info_outline, text: listing.state.label),
      Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PriceTag(listing, size: 20),
          if (listing.oldCents case final old?)
            Text(
              'vorher ${euros(old)}',
              style: muted.copyWith(decoration: TextDecoration.lineThrough),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Semantics(
        header: true,
        child: EmojiText(
          listing.title,
          style: TextStyle(
            color: skin.text,
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        [
          listing.type.label,
          if (listing.place case final place?) PlaceField.show(place),
          if (distance != null) showDistance(distance),
          ago(ad.card.at, DateTime.now()),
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
      for (final (label, value) in facts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 130, child: Text(label, style: muted)),
              Expanded(child: Text(value)),
            ],
          ),
        ),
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
        Row(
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
                    ad.listing.isTrader ? 'Gewerblich' : 'Privat',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Row(
              children: [
                if (canOffer) ...[
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('market-offer'),
                      onPressed: _busy ? null : () => _offer(ad),
                      child: const Text('Preis vorschlagen'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('market-contact'),
                    onPressed: _busy
                        ? null
                        : chats.isEmpty
                        ? () => _write(ad)
                        : () {
                            Navigator.pop(context);
                            widget.host.openChat(chats.first.id);
                          },
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: Text(chats.isEmpty ? 'Schreiben' : 'Zum Gespräch'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _write(Ad ad) async {
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.skin.surface,
      builder: (_) => _FirstMessage(ad: ad),
    );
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
      if (_store.moderates(ad))
        PopupMenuItem(
          value: () => _takeDown(ad),
          child: const MenuLine(Icons.delete_outline, 'Vom Markt entfernen'),
        ),
      if (_store.moderates(ad))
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
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Was stimmt nicht?'),
        children: [
          for (final reason in const [
            'Betrug oder Fälschung',
            'Verboten oder gefährlich',
            'Beleidigend oder anstößig',
            'Falsche Kategorie oder doppelt',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, reason),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(reason),
              ),
            ),
        ],
      ),
    );
    if (reason == null) return;
    await _run(
      () => widget.host.report(ad.card.roomId, ad.card.id, reason),
      done: 'Gemeldet an den Betreiber deines Servers',
    );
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
    final sure = await confirm(
      context,
      title: '${ad.card.sender.name} vom Markt ausschließen?',
      text: 'Die Anzeige verschwindet, neue sind dort nicht mehr möglich.',
      action: 'Ausschließen',
    );
    if (!sure) return;
    await _run(() async {
      await widget.host.excludeFromBoard(ad.card.roomId, ad.card.sender.id);
      await _store.remove(ad);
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

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: context.skin.surfaceRaised,
      borderRadius: BorderRadius.circular(context.skin.controlRadius),
    ),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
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
                  _FullImage(host: widget.host, image: images[shown]),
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
                  child: AnimatedSwitcher(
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

class _FullImage extends StatelessWidget {
  const _FullImage({required this.host, required this.image});

  final PluginHost host;
  final PluginImage image;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
    ),
    body: InteractiveViewer(
      maxScale: 5,
      child: SizedBox.expand(child: host.picture(image, fit: BoxFit.contain)),
    ),
  );
}

/// Die erste Nachricht: ein Vorschlag zum Antippen oder eigene Worte.
class _FirstMessage extends StatefulWidget {
  const _FirstMessage({required this.ad});

  final Ad ad;

  @override
  State<_FirstMessage> createState() => _FirstMessageState();
}

class _FirstMessageState extends State<_FirstMessage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<String> get _ideas => switch (widget.ad.listing.type) {
    ListingType.want => const [
      'Hallo, ich habe so etwas. Magst du ein Foto sehen?',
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
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Nachricht an ${widget.ad.card.sender.name}',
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
    ),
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
                () => store.renew(ad),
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
          'Zu sehen bis ${showDay(ad.listing.until)}',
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
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final state in ListingState.values)
        ChoiceChip(
          key: Key('market-state-${state.name}'),
          label: Text(state.label),
          selected: ad.listing.state == state,
          showCheckmark: false,
          onSelected: (_) => attempt(
            context,
            () => store.update(ad, ad.listing.copyWith(state: state)),
          ),
        ),
    ],
  );
}
