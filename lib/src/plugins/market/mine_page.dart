import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
import 'ad_page.dart';
import 'days.dart';
import 'edit_page.dart';
import 'listing.dart';
import 'parts.dart';
import 'store.dart';

/// Die eigenen Anzeigen: laufende, pausierte und vergangene.
class MinePage extends StatelessWidget {
  const MinePage({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final store = MarketStore.of(host);
    void create() => openPage(context, EditPage(host: host));
    List<Widget> drafts() => [
      if (store.drafts.isNotEmpty)
        const Heading('Entwürfe', hint: 'Nur auf diesem Gerät'),
      for (final draft in store.drafts)
        if (Listing.parse(draft) case final listing?)
          ListTile(
            key: Key('market-draft-${listing.key}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: const Icon(Icons.edit_note_outlined),
            title: EmojiText(
              listing.title == untitled ? 'Ohne Titel' : listing.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(listing.type.verb),
            trailing: IconButton(
              tooltip: 'Entwurf löschen',
              onPressed: () => store.removeDraft(listing.key),
              icon: const Icon(Icons.close),
            ),
            onTap: () =>
                openPage(context, EditPage(host: host, draft: listing)),
          ),
    ];
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final now = DateTime.now();
        final mine = store.mine;
        if (mine.isEmpty && store.drafts.isEmpty) {
          return EmptyHint(
            icon: Icons.sell_outlined,
            text: 'Du hast noch keine Anzeigen',
            action: 'Anzeige aufgeben',
            onAction: create,
          );
        }
        final active = [
          for (final ad in mine)
            if (ad.isVisible(now)) ad,
        ];
        final rest = [
          for (final ad in mine)
            if (!ad.isVisible(now)) ad,
        ];
        final paused = [
          for (final ad in rest)
            if (ad.listing.state == ListingState.paused && !ad.isExpired(now))
              ad,
        ].length;
        return LayoutBuilder(
          builder: (context, box) => ListView(
            padding: EdgeInsets.fromLTRB(
              sideMargin(box.maxWidth, 760),
              8,
              sideMargin(box.maxWidth, 760),
              32,
            ),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (active.length > 1 || paused > 1)
                      TextButton.icon(
                        key: const Key('market-pause-all'),
                        onPressed: () => attempt(
                          context,
                          () => store.pauseAll(active.isNotEmpty),
                        ),
                        icon: Icon(
                          active.isNotEmpty
                              ? Icons.pause_outlined
                              : Icons.play_arrow_outlined,
                          size: 18,
                        ),
                        label: Text(
                          active.isNotEmpty
                              ? 'Alle pausieren'
                              : 'Alle wieder zeigen',
                        ),
                      ),
                    TextButton.icon(
                      key: const Key('market-new-mine'),
                      onPressed: create,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Neu'),
                    ),
                  ],
                ),
              ),
              ...drafts(),
              if (active.isNotEmpty) ...[
                const Heading('Zu sehen'),
                for (final ad in active) _line(context, store, ad, now),
              ],
              if (rest.isNotEmpty) ...[
                const Heading('Nicht zu sehen'),
                for (final ad in rest) _line(context, store, ad, now),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _line(BuildContext context, MarketStore store, Ad ad, DateTime now) {
    final listing = ad.listing;
    final chats = store.chatsAbout(ad);
    final unread = chats.fold(0, (sum, chat) => sum + chat.unread);
    final left = ad.until.difference(dayOf(now)).inDays;
    final expired = ad.isExpired(now);
    return AdLine(
      key: ValueKey(ad.id),
      host: host,
      ad: ad,
      note: [
        if (expired)
          'abgelaufen'
        else if (listing.state != ListingState.open)
          listing.state.label
        else if (left < 8)
          left == 0 ? 'endet heute' : 'noch $left Tage',
        if (chats.isNotEmpty)
          chats.length == 1 ? '1 Gespräch' : '${chats.length} Gespräche',
      ].join(' · ').replaceFirst(RegExp(r'^$'), 'noch $left Tage'),
      onTap: () =>
          openPage(context, AdPage(host: host, adId: ad.id, initial: ad)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (unread > 0) CountBadge(count: unread),
          if (expired)
            TextButton(
              key: Key('renew-${ad.card.id}'),
              onPressed: () => attempt(
                context,
                () => store.renewAd(ad),
                done: 'Steht wieder ganz oben',
              ),
              child: const Text('Neu einstellen'),
            ),
        ],
      ),
    );
  }
}
