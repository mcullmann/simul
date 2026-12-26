import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show newKey;
import '../../plugin/kit/guard.dart';
import '../../plugin/kit/ical.dart';
import '../../plugin/kit/ui.dart';
import 'ad_page.dart';
import 'calendar.dart';
import 'days.dart';
import 'deal.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'store.dart';

/// Hört die Karten eines Gesprächs einmal ab, auch wenn das Umfeld oft neu baut.
class _DealBuilder extends StatefulWidget {
  const _DealBuilder({
    required this.host,
    required this.chatId,
    required this.builder,
  });

  final PluginHost host;
  final String chatId;
  final Widget Function(BuildContext context, Deal deal, List<PluginCard> cards)
  builder;

  @override
  State<_DealBuilder> createState() => _DealBuilderState();
}

class _DealBuilderState extends State<_DealBuilder> {
  late Stream<List<PluginCard>> _cards = widget.host.cards(widget.chatId);

  @override
  void didUpdateWidget(_DealBuilder old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId) {
      _cards = widget.host.cards(widget.chatId);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _cards,
    builder: (context, snapshot) {
      final cards = snapshot.data ?? const <PluginCard>[];
      return widget.builder(context, Deal.of(cards), cards);
    },
  );
}

/// Über dem Gespräch: die Anzeige, der Stand und Hinweise zur Sicherheit.
class DealHeader extends StatelessWidget {
  const DealHeader({super.key, required this.host, required this.chat});

  final PluginHost host;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) {
    final store = MarketStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => _DealBuilder(
        host: host,
        chatId: chat.id,
        builder: (context, deal, cards) {
          final skin = context.skin;
          final ads = store.adsOf(chat);
          final ad = ads.firstOrNull;
          final report = store.isReport(chat.id);
          final risk = Risk.values
              .where((r) => store.warnings[chat.id]?.contains(r) ?? false)
              .firstOrNull;
          return Material(
            color: skin.surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (report)
                  _report(context, ad, cards)
                else if (ad != null)
                  AdLine(
                    host: host,
                    ad: ad,
                    note: [
                      ?_status(ad, deal),
                      if (ads.length > 1) 'und ${ads.length - 1} weitere',
                    ].join(' · '),
                    noteColor: deal.agreed == null ? null : skin.accent,
                    onTap: ads.length > 1
                        ? () => openSheet<void>(
                            context,
                            _Together(host: host, ads: ads),
                          )
                        : () => openPage(
                            context,
                            AdPage(host: host, adId: ad.id, initial: ad),
                          ),
                    trailing: _action(context, store, ad, deal),
                  )
                else
                  _gone(context, cards),
                if (risk != null)
                  Padding(
                    key: const Key('market-risk'),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Notice(
                      strong: true,
                      icon: Icons.shield_outlined,
                      text: risk.advice,
                      actions: [
                        TextButton(
                          key: const Key('market-risk-ok'),
                          onPressed: () => store.dismissWarning(chat.id, risk),
                          child: const Text('Verstanden'),
                        ),
                        if (chat.peer case final peer?)
                          TextButton(
                            key: const Key('market-risk-block'),
                            onPressed: () => _block(context, peer),
                            child: const Text('Blockieren'),
                          ),
                      ],
                    ),
                  ),
                if (!report && deal.agreed != null && !deal.isDone)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('market-safe'),
                      onPressed: () => openSheet<void>(
                        context,
                        _SafeTrade(
                          sells: ad?.card.isOwn ?? false,
                          ships: ad?.listing.shipping ?? true,
                          meets: ad?.listing.pickup ?? true,
                        ),
                      ),
                      icon: const Icon(Icons.verified_user_outlined, size: 18),
                      label: const Text('Sicher abschließen'),
                    ),
                  ),
                const Divider(),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _block(BuildContext context, String peer) async {
    final sure = await confirm(
      context,
      title: '${chat.name} blockieren?',
      text:
          'Diese Person kann dir nicht mehr schreiben, und ihre Anzeigen '
          'verschwinden.',
      action: 'Blockieren',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () => host.block(peer), done: 'Blockiert');
  }

  Widget _report(BuildContext context, Ad? ad, List<PluginCard> cards) {
    final card = cards.where((c) => c.kind == reportKind).firstOrNull;
    final data = card?.data;
    final reason = data?['reason'];
    return ListTile(
      key: const Key('market-reported'),
      leading: const Icon(Icons.flag_outlined),
      title: EmojiText(
        'Gemeldete Anzeige: '
        '${ad?.listing.title ?? (card == null ? 'unbekannt' : introLabel(card))}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (reportReasons.contains(reason)) '$reason',
          if (ad == null) 'nicht mehr da oder noch nicht geladen',
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ad == null ? null : const Icon(Icons.chevron_right),
      onTap: ad == null
          ? null
          : () =>
                openPage(context, AdPage(host: host, adId: ad.id, initial: ad)),
    );
  }

  String? _status(Ad ad, Deal deal) {
    if (deal.isDone) return 'Übergabe erledigt';
    if (deal.meeting case final card?) {
      return 'Übergabe ${Meet.parse(card)!.label}';
    }
    if (deal.agreed case final card?) {
      return 'Einig: ${Offer.parse(card)!.label}';
    }
    return ad.listing.state == ListingState.open
        ? null
        : ad.listing.state.label;
  }

  /// Der eine Schritt, der für den Besitzer jetzt naheliegt.
  Widget? _action(BuildContext context, MarketStore store, Ad ad, Deal deal) {
    if (!ad.card.isOwn) return null;
    final agreed = deal.agreed == null ? null : Offer.parse(deal.agreed!);
    if (agreed?.span case final span?) {
      if (ad.listing.type != ListingType.lend || !ad.listing.isFree(span)) {
        return null;
      }
      return TextButton(
        key: const Key('market-book'),
        onPressed: () => attempt(
          context,
          () => store.book(ad, span),
          done: 'Tage eingetragen',
        ),
        child: const Text('Eintragen'),
      );
    }
    if (ad.listing.type == ListingType.lend) return null;
    if (deal.isDone && ad.listing.state != ListingState.done) {
      return TextButton(
        key: const Key('market-done'),
        onPressed: () => attempt(
          context,
          () => store.update(ad, ad.listing.copyWith(state: ListingState.done)),
        ),
        child: const Text('Vergeben'),
      );
    }
    if (ad.listing.state != ListingState.open) return null;
    return TextButton(
      key: const Key('market-reserve'),
      onPressed: () => attempt(
        context,
        () =>
            store.update(ad, ad.listing.copyWith(state: ListingState.reserved)),
      ),
      child: const Text('Reservieren'),
    );
  }

  Widget _gone(BuildContext context, List<PluginCard> cards) {
    final intro = cards.where((c) => c.kind == introKind).firstOrNull;
    return ListTile(
      leading: const Icon(Icons.sell_outlined),
      title: EmojiText(
        intro == null ? 'Anzeige' : introLabel(intro),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: const Text(
        'Nicht mehr da oder noch nicht geladen',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Mehrere Anzeigen, um die es zusammen geht.
class _Together extends StatelessWidget {
  const _Together({required this.host, required this.ads});

  final PluginHost host;
  final List<Ad> ads;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading('${ads.length} Anzeigen'),
      for (final ad in ads)
        AdLine(
          host: host,
          ad: ad,
          onTap: () =>
              openPage(context, AdPage(host: host, adId: ad.id, initial: ad)),
        ),
    ],
  );
}

/// Worauf es zwischen Einigung und Übergabe ankommt.
class _SafeTrade extends StatelessWidget {
  const _SafeTrade({
    required this.sells,
    required this.ships,
    required this.meets,
  });

  final bool sells;
  final bool ships;
  final bool meets;

  @override
  Widget build(BuildContext context) {
    final points = sells
        ? [
            if (meets) ...[
              'Triff dich an einem belebten Ort oder nimm jemanden mit.',
              'Gib die Sache erst her, wenn du das Geld hast. Bei einer '
                  'Überweisung zählt der Eingang auf deinem Konto, nicht ein '
                  'Bild davon.',
            ],
            if (ships) ...[
              'Verschicke erst, wenn das Geld auf deinem Konto ist, und nur '
                  'mit Sendungsnummer.',
              'Fotografiere Sache und Verpackung, bevor du sie abgibst.',
            ],
            'Um Geld zu bekommen, brauchst du nie einen Link, einen QR-Code '
                'oder deine Kartendaten.',
          ]
        : [
            if (meets) ...[
              'Triff dich an einem belebten Ort oder nimm jemanden mit.',
              'Prüfe die Sache in Ruhe, bevor du zahlst.',
            ],
            if (ships) ...[
              'Zahle bei Versand nur mit Käuferschutz. Geld an „Freunde und '
                  'Familie“ und Überweisungen bekommst du kaum zurück.',
              'Lass dir ein neues Foto mit einem Zettel schicken, auf dem das '
                  'heutige Datum steht.',
            ],
            'Zahle nie mit Gutscheinkarten und nie über einen Link aus dem '
                'Gespräch.',
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading('Sicher abschließen'),
        for (final point in points)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.check, size: 18, color: context.skin.accent),
                const SizedBox(width: 10),
                Expanded(child: Text(point)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Eine Karte im Gespräch. `null`: Simul zeigt den Text.
Widget? dealCard(BuildContext context, PluginHost host, PluginCard card) {
  if (card.kind == introKind) {
    return _Intro(host: host, card: card);
  }
  if (card.kind == reportKind) {
    final reason = card.data['reason'];
    return _Line(
      icon: Icons.flag_outlined,
      text: !MarketStore.of(host).isReport(card.roomId)
          ? 'Diese Meldung gilt nicht. Du beaufsichtigst den Markt nicht.'
          : [
              card.isOwn ? 'Du hast eine Anzeige gemeldet' : 'Anzeige gemeldet',
              if (reportReasons.contains(reason)) '$reason',
            ].join(': '),
    );
  }
  if (card.kind == handoverKind) {
    return _Line(
      icon: Icons.handshake_outlined,
      text: card.edited
          ? 'Eine Bestätigung wurde nachträglich geändert und gilt nicht'
          : card.isOwn
          ? 'Du hast die Übergabe bestätigt'
          : 'Dein Gegenüber hat die Übergabe bestätigt',
    );
  }
  if (card.kind == answerKind) {
    return _DealBuilder(
      host: host,
      chatId: card.roomId,
      builder: (context, deal, _) => _answer(card, deal),
    );
  }
  final offer = Offer.parse(card);
  final meet = Meet.parse(card);
  if (offer == null && meet == null) return null;
  return _DealBuilder(
    host: host,
    chatId: card.roomId,
    builder: (context, deal, _) => _Proposal(
      host: host,
      card: card,
      icon: offer != null ? Icons.sell_outlined : Icons.place_outlined,
      title: offer?.label ?? meet!.label,
      note: offer?.note ?? meet!.place,
      reply: deal.replies[card.id] ?? Reply.open,
    ),
  );
}

/// Der Text einer Antwort entsteht hier. Was die Gegenseite dazu schreibt, sähe
/// mit Haken sonst wie eine Auskunft von Simul aus.
Widget _answer(PluginCard card, Deal deal) {
  final proposal = deal.answers[card.id];
  if (proposal == null) {
    return const _Line(
      icon: Icons.info_outline,
      text: 'Eine Antwort, die zu keinem offenen Vorschlag passt',
    );
  }
  final label = Offer.parse(proposal)?.label ?? Meet.parse(proposal)?.label;
  return switch (deal.replies[proposal.id]) {
    Reply.accepted => _Line(icon: Icons.check, text: 'Angenommen: $label'),
    Reply.withdrawn => _Line(icon: Icons.close, text: 'Zurückgezogen: $label'),
    _ => _Line(icon: Icons.close, text: 'Abgelehnt: $label'),
  };
}

/// Worum es geht, möglichst aus den geladenen Anzeigen.
class _Intro extends StatelessWidget {
  const _Intro({required this.host, required this.card});

  final PluginHost host;
  final PluginCard card;

  @override
  Widget build(BuildContext context) {
    final store = MarketStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final own = Topic.of([card], me: host.me.id, peer: card.sender.id);
        final ads = [
          for (final id in own?.ads ?? const <String>[]) ?store.ad(id),
        ];
        return _Line(
          icon: Icons.sell_outlined,
          text: ads.isEmpty || ads.length < (own?.ads.length ?? 0)
              ? 'Es geht um: ${introLabel(card)}'
              : [
                  'Es geht um:',
                  for (final ad in ads)
                    '${ad.listing.title} (${ad.listing.priceLabel})',
                ].join(ads.length == 1 ? ' ' : '\n'),
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: context.skin.accent),
        const SizedBox(width: 8),
        Flexible(
          child: EmojiText(text, style: TextStyle(color: context.skin.text)),
        ),
      ],
    ),
  );
}

/// Ein Vorschlag mit den Knöpfen, die gerade gehen.
class _Proposal extends StatefulWidget {
  const _Proposal({
    required this.host,
    required this.card,
    required this.icon,
    required this.title,
    required this.note,
    required this.reply,
  });

  final PluginHost host;
  final PluginCard card;
  final IconData icon;
  final String title;
  final String note;
  final Reply reply;

  @override
  State<_Proposal> createState() => _ProposalState();
}

class _ProposalState extends State<_Proposal> {
  bool _busy = false;

  Future<void> _answer(bool yes) async {
    setState(() => _busy = true);
    await attempt(context, () async {
      await widget.host.post(
        widget.card.roomId,
        answerDraft(widget.card, yes: yes),
      );
      // Eine frühere Übergabe gilt damit nicht mehr.
      if (yes && widget.card.kind == meetKind) {
        await widget.host.cancelReminder(meetReminder(widget.card.roomId));
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final card = widget.card;
    final open = widget.reply == Reply.open;
    final accepted = widget.reply == Reply.accepted;
    return ChatPanel(
      icon: widget.icon,
      title: card.kind == offerKind ? 'Vorschlag' : 'Übergabe',
      children: [
        Text(
          widget.title,
          style: TextStyle(
            color: skin.text,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            decoration: open || accepted ? null : TextDecoration.lineThrough,
          ),
        ),
        if (widget.note.isNotEmpty)
          EmojiText(
            widget.note,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.text),
          ),
        if (accepted) _Remember(host: widget.host, card: card),
        if (!open)
          Text(
            switch (widget.reply) {
              Reply.accepted => 'Angenommen',
              Reply.declined => 'Abgelehnt',
              Reply.withdrawn => 'Zurückgezogen',
              Reply.changed =>
                'Nachträglich geändert, gilt nicht. Bitte neu vorschlagen.',
              _ => 'Durch einen neuen Vorschlag ersetzt',
            },
            style: TextStyle(
              color: accepted ? skin.accent : skin.textMuted,
              fontWeight: FontWeight.w600,
            ),
          )
        else if (card.pending)
          Text('Wird gesendet', style: TextStyle(color: skin.textMuted))
        else if (card.isOwn)
          TextButton(
            key: Key('withdraw-${card.id}'),
            onPressed: _busy ? null : () => _answer(false),
            child: const Text('Zurückziehen'),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                key: Key('accept-${card.id}'),
                onPressed: _busy ? null : () => _answer(true),
                child: const Text('Annehmen'),
              ),
              TextButton(
                key: Key('decline-${card.id}'),
                onPressed: _busy ? null : () => _answer(false),
                child: const Text('Ablehnen'),
              ),
            ],
          ),
      ],
    );
  }
}

/// Eine zugesagte Übergabe oder ein Leihzeitraum für den eigenen Kalender. Der
/// Eintrag nennt weder Namen noch Matrix-ID des Gegenübers.
class _Remember extends StatelessWidget {
  const _Remember({required this.host, required this.card});

  final PluginHost host;
  final PluginCard card;

  @override
  Widget build(BuildContext context) {
    final meet = Meet.parse(card);
    final span = Offer.parse(card)?.span;
    if (meet == null && span == null) return const SizedBox.shrink();
    final at = meet?.at.subtract(const Duration(hours: 1));
    return Wrap(
      spacing: 8,
      children: [
        TextButton.icon(
          key: Key('calendar-${card.id}'),
          onPressed: () => _save(context, meet, span),
          icon: const Icon(Icons.event_outlined, size: 18),
          label: const Text('In den Kalender'),
        ),
        if (at != null && at.isAfter(DateTime.now()))
          TextButton.icon(
            key: Key('remind-${card.id}'),
            onPressed: () => attempt(
              context,
              () => host.remind(
                meetReminder(card.roomId),
                at,
                'Übergabe ${meet!.label}',
              ),
              done: 'Simul erinnert dich eine Stunde vorher',
            ),
            icon: const Icon(Icons.notifications_none, size: 18),
            label: const Text('Erinnern'),
          ),
      ],
    );
  }

  Future<void> _save(BuildContext context, Meet? meet, DaySpan? span) async {
    final store = MarketStore.of(host);
    final title = store.titleOf(card.roomId) ?? 'Marktplatz';
    final event = meet != null
        ? IcsDraft(
            uid: '${newKey()}@simul',
            title: 'Übergabe: $title',
            start: meet.at,
            end: meet.at.add(const Duration(minutes: 30)),
            place: meet.place,
          )
        : IcsDraft(
            uid: '${newKey()}@simul',
            title: 'Leihe: $title',
            start: span!.from,
            end: span.to.add(const Duration(days: 1)),
            allDay: true,
          );
    String? path;
    final done = await attempt(context, () async {
      path = await host.saveFile(
        'uebergabe.ics',
        utf8.encode(writeIcs('', [event], now: DateTime.now())),
      );
    });
    if (done && path != null && context.mounted) {
      showNote(context, 'Gespeichert. Öffne die Datei mit deinem Kalender.');
    }
  }
}

/// Knöpfe über dem Eingabefeld.
List<PluginChatAction> dealActions(PluginHost host, PluginChat chat) {
  final store = MarketStore.of(host);
  if (store.isReport(chat.id)) return const [];
  // Simul baut die Knöpfe nicht neu, wenn der Bezug später geladen ist, deshalb
  // fragt jeder beim Tippen noch einmal nach. Ein Preis für alles zusammen hat
  // mit dem der ersten Anzeige nichts zu tun.
  Ad? current() => switch (store.adsOf(chat)) {
    [final only] => only,
    _ => null,
  };
  Future<void> send(BuildContext context, CardDraft draft) =>
      attempt(context, () => host.post(chat.id, draft));
  return [
    PluginChatAction(
      id: 'offer',
      label: current()?.listing.type == ListingType.lend
          ? 'Zeitraum vorschlagen'
          : 'Preis vorschlagen',
      icon: Icons.sell_outlined,
      run: (context) async {
        final ad = current();
        final offer = ad?.listing.type == ListingType.lend
            ? await showSpanDialog(context, ad!.listing)
            : await showOfferDialog(context, ad?.listing);
        if (offer != null && context.mounted) {
          await send(context, offer.toDraft());
        }
      },
    ),
    PluginChatAction(
      id: 'meet',
      label: 'Übergabe',
      icon: Icons.event_outlined,
      run: (context) async {
        final meet = await showDialog<Meet>(
          context: context,
          builder: (_) => const _MeetDialog(),
        );
        if (meet != null && context.mounted) {
          await send(context, meet.toDraft());
          await host.cancelReminder(meetReminder(chat.id));
        }
      },
    ),
    PluginChatAction(
      id: 'done',
      label: 'Übergabe bestätigen',
      icon: Icons.handshake_outlined,
      run: (context) async {
        final sure = await confirm(
          context,
          title: 'Übergabe erledigt?',
          text:
              'Bestätigen das beide, gilt der Handel als abgeschlossen. Nur ihr '
              'zwei seht das.',
          action: 'Bestätigen',
        );
        if (sure && context.mounted) await send(context, handoverDraft);
      },
    ),
  ];
}

Future<Offer?> showOfferDialog(BuildContext context, Listing? listing) =>
    showDialog<Offer>(
      context: context,
      builder: (_) => _OfferDialog(listing: listing),
    );

class _OfferDialog extends StatefulWidget {
  const _OfferDialog({required this.listing});

  final Listing? listing;

  @override
  State<_OfferDialog> createState() => _OfferDialogState();
}

class _OfferDialogState extends State<_OfferDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseEuros(_amount.text);
    final asked = widget.listing?.cents;
    return AlertDialog(
      title: const Text('Preis vorschlagen'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (asked != null)
                Text(
                  widget.listing!.type.isWanted
                      ? 'Gesucht bis ${euros(asked)}'
                      : 'Angegeben sind ${euros(asked)}',
                  style: TextStyle(color: context.skin.textMuted),
                ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('market-offer-amount'),
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Dein Vorschlag',
                  suffixText: '€',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                maxLength: 300,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Nachricht (freiwillig)',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('market-offer-send'),
          onPressed: cents == null
              ? null
              : () => Navigator.pop(
                  context,
                  Offer(cents: cents, note: _note.text.trim()),
                ),
          child: const Text('Vorschlagen'),
        ),
      ],
    );
  }
}

Future<Offer?> showSpanDialog(BuildContext context, Listing listing) {
  DaySpan? span;
  return showDialog<Offer>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Wann?'),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: SpanCalendar(
              booked: listing.booked,
              value: span,
              onChanged: (value) => setState(() => span = value),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: span == null
                ? null
                : () => Navigator.pop(context, Offer(span: span)),
            child: const Text('Vorschlagen'),
          ),
        ],
      ),
    ),
  );
}

class _MeetDialog extends StatefulWidget {
  const _MeetDialog();

  @override
  State<_MeetDialog> createState() => _MeetDialogState();
}

class _MeetDialogState extends State<_MeetDialog> {
  final _place = TextEditingController();
  late DateTime _day = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  DateTime get _at =>
      DateTime(_day.year, _day.month, _day.day, _time.hour, _time.minute);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Übergabe vorschlagen'),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(showDay(_day)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final day = await showDatePicker(
                      context: context,
                      initialDate: _day,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 365)),
                    );
                    if (day != null) setState(() => _day = day);
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(_time.format(context)),
                  onPressed: () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime: _time,
                    );
                    if (time != null) setState(() => _time = time);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('market-meet-place'),
              controller: _place,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Treffpunkt'),
            ),
            Text(
              'Der Treffpunkt ist verschlüsselt, nur ihr zwei lest ihn. Ein '
              'belebter Ort am Tag ist die sicherste Wahl.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        key: const Key('market-meet-send'),
        onPressed: _at.isBefore(DateTime.now())
            ? null
            : () => Navigator.pop(
                context,
                Meet(at: _at, place: _place.text.trim()),
              ),
        child: const Text('Vorschlagen'),
      ),
    ],
  );
}
