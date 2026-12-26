import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'ad_page.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'seller_page.dart';
import 'store.dart';

/// Suchaufträge mit ihren neuen Treffern und gemerkte Anzeigen.
class SavedPage extends StatelessWidget {
  const SavedPage({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final store = MarketStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (store.bookmarks.isEmpty &&
            store.alerts.isEmpty &&
            store.follows.isEmpty) {
          return EmptyHint(
            icon: Icons.bookmark_border,
            text: 'Noch nichts gemerkt',
            action: 'Stöbern',
            onAction: () => host.openSection('browse'),
          );
        }
        return LayoutBuilder(
          builder: (context, box) => ListView(
            padding: EdgeInsets.fromLTRB(
              sideMargin(box.maxWidth, 760),
              8,
              sideMargin(box.maxWidth, 760),
              32,
            ),
            children: [
              if (store.alerts.isNotEmpty) const Heading('Suchaufträge'),
              for (final alert in store.alerts) _alert(context, store, alert),
              if (store.follows.isNotEmpty) const Heading('Personen'),
              for (final follow in store.follows)
                _follow(context, store, follow),
              if (store.bookmarks.isNotEmpty) const Heading('Gemerkt'),
              for (final bookmark in store.bookmarks)
                _bookmark(context, store, bookmark),
            ],
          ),
        );
      },
    );
  }

  Widget _alert(BuildContext context, MarketStore store, SearchAlert alert) {
    final skin = context.skin;
    final news = store.news(alert).length;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Icon(
        Icons.saved_search,
        color: news > 0 ? skin.accent : skin.textMuted,
      ),
      title: EmojiText(alert.query.label),
      subtitle: Text(
        news == 0
            ? 'Nichts Neues'
            : (news == 1 ? '1 neue Anzeige' : '$news neue Anzeigen'),
      ),
      trailing: IconButton(
        tooltip: 'Suchauftrag löschen',
        onPressed: () => store.removeAlert(alert),
        icon: const Icon(Icons.close),
      ),
      onTap: () {
        store
          ..setQuery(alert.query)
          ..markSeen(alert);
        host.openSection('browse');
      },
    );
  }

  Widget _follow(BuildContext context, MarketStore store, Follow follow) {
    final skin = context.skin;
    final news = store.newsOf(follow).length;
    final user = PluginUser(id: follow.id, name: follow.name);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Icon(
        Icons.person_outline,
        color: news > 0 ? skin.accent : skin.textMuted,
      ),
      title: EmojiText(follow.name),
      subtitle: Text(
        news == 0
            ? 'Nichts Neues'
            : (news == 1 ? '1 neue Anzeige' : '$news neue Anzeigen'),
      ),
      trailing: IconButton(
        tooltip: 'Nicht mehr folgen',
        onPressed: () => store.setFollowed(user, false),
        icon: const Icon(Icons.close),
      ),
      onTap: () {
        store.markFollowSeen(follow.id);
        openPage(context, SellerPage(host: host, seller: user));
      },
    );
  }

  Widget _bookmark(BuildContext context, MarketStore store, Bookmark bookmark) {
    final skin = context.skin;
    final ad = store.ad(bookmark.id);
    final remove = IconButton(
      tooltip: 'Nicht mehr merken',
      onPressed: () => store.removeBookmark(bookmark.id),
      icon: const Icon(Icons.bookmark_remove_outlined),
    );
    if (ad == null || !ad.isVisible(DateTime.now())) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: Icon(Icons.sell_outlined, color: skin.textMuted),
        title: EmojiText(
          bookmark.title,
          style: TextStyle(color: skin.textMuted),
        ),
        subtitle: Text(
          ad != null
              ? 'Nicht mehr zu haben'
              : store.isLoading
              ? 'Wird geladen'
              : store.hasOlder
              ? 'Nicht gefunden'
              : 'Nicht mehr da',
        ),
        trailing: remove,
      );
    }
    final before = bookmark.cents, now = ad.listing.cents;
    final cheaper = before != null && now != null && now < before;
    return AdLine(
      host: host,
      ad: ad,
      note: cheaper
          ? '${euros(before - now)} günstiger'
          : (ad.listing.state == ListingState.reserved ? 'Reserviert' : null),
      noteColor: cheaper ? skin.accent : null,
      trailing: remove,
      onTap: () =>
          openPage(context, AdPage(host: host, adId: ad.id, initial: ad)),
    );
  }
}
