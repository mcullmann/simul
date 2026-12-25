import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ui.dart';
import 'ad_page.dart';
import 'deal.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'store.dart';

/// Alle Anzeigen einer Person, einzeln oder mehrere zusammen anzufragen.
class SellerPage extends StatefulWidget {
  const SellerPage({super.key, required this.host, required this.seller});

  final PluginHost host;
  final PluginUser seller;

  @override
  State<SellerPage> createState() => _SellerPageState();
}

class _SellerPageState extends State<SellerPage> {
  late final _store = MarketStore.of(widget.host);

  /// Ausgewählte Anzeigen. `null`: Es wird gerade nicht ausgewählt.
  Set<String>? _chosen;
  bool _busy = false;

  Future<void> _ask(List<Ad> ads) async {
    final text = await openSheet<String>(context, FirstMessage(ads: ads));
    if (text == null || !mounted) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    String? chat;
    await attempt(context, () async {
      final id = await _store.contact(ads);
      await widget.host.sendText(id, text);
      chat = id;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (chat case final id?) {
      navigator.popUntil((route) => route.isFirst);
      widget.host.openChat(id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final skin = context.skin;
      final seller = widget.seller;
      final ads = _store.adsBy(seller.id);
      final followed = _store.isFollowed(seller.id);
      final chosen = _chosen;
      final picked = [
        for (final ad in ads)
          if (chosen?.contains(ad.id) ?? false) ad,
      ];
      final total = picked.isEmpty ? null : totalCents(picked);
      return Scaffold(
        appBar: AppBar(
          title: EmojiText(seller.name),
          actions: [
            if (ads.length > 1)
              TextButton(
                key: const Key('market-choose'),
                onPressed: () =>
                    setState(() => _chosen = chosen == null ? {} : null),
                child: Text(chosen == null ? 'Auswählen' : 'Abbrechen'),
              ),
            const SizedBox(width: 4),
          ],
        ),
        bottomNavigationBar: chosen == null
            ? null
            : BottomActions(
                primary: FilledButton(
                  key: const Key('market-ask-together'),
                  onPressed: _busy || picked.isEmpty
                      ? null
                      : () => _ask(picked),
                  child: Text(
                    picked.isEmpty
                        ? 'Anzeigen antippen'
                        : [
                            '${picked.length} zusammen anfragen',
                            if (total != null && total > 0) euros(total),
                          ].join(' · '),
                  ),
                ),
              ),
        body: LayoutBuilder(
          builder: (context, box) {
            final side = sideMargin(box.maxWidth, 1100);
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 12),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        widget.host.avatar(seller),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            ads.length == 1
                                ? '1 Anzeige'
                                : '${ads.length} Anzeigen',
                            style: TextStyle(color: skin.textMuted),
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const Key('market-follow'),
                          onPressed: () => attempt(
                            context,
                            () => _store.setFollowed(seller, !followed),
                            done: followed
                                ? null
                                : 'Simul meldet neue Anzeigen. '
                                      '${seller.name} erfährt davon nichts.',
                          ),
                          icon: Icon(
                            followed
                                ? Icons.notifications_active_outlined
                                : Icons.notification_add_outlined,
                            size: 18,
                          ),
                          label: Text(
                            followed ? 'Nicht mehr folgen' : 'Folgen',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (ads.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 48),
                      child: EmptyHint(
                        icon: Icons.sell_outlined,
                        text: 'Gerade keine Anzeigen',
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 32),
                    sliver: AdGrid(
                      count: ads.length,
                      itemBuilder: (context, i) {
                        final ad = ads[i];
                        return AdTile(
                          key: ValueKey(ad.id),
                          host: widget.host,
                          ad: ad,
                          home: _store.home,
                          chosen: chosen?.contains(ad.id),
                          onOpen: chosen == null
                              ? () => openPage(
                                  context,
                                  AdPage(
                                    host: widget.host,
                                    adId: ad.id,
                                    initial: ad,
                                  ),
                                )
                              : () => setState(
                                  () => chosen.contains(ad.id)
                                      ? chosen.remove(ad.id)
                                      : chosen.length < maxTogether
                                      ? chosen.add(ad.id)
                                      : null,
                                ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      );
    },
  );
}
