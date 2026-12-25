import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';

/// Arten der Karten in Gesprächen.
const loanKind = 'loan';
const returnKind = 'loan-back';

/// Etwas Verliehenes. Der Verleiher hält es im Gespräch fest, zurück meldet es
/// jeder der beiden; erledigt ist es, wenn der Verleiher zustimmt.
class Loan {
  const Loan({
    required this.chatId,
    required this.key,
    required this.lender,
    required this.isMine,
    required this.thing,
    required this.back,
    this.said = false,
  });

  static const maxThing = 60;

  static Loan? of(PluginCard card) {
    final data = card.data;
    final (key, thing) = (data.text('key', 40), data.text('thing', maxThing));
    final back = data.time('back');
    if (card.kind != loanKind || key.isEmpty || thing.isEmpty || back == null) {
      return null;
    }
    return Loan(
      chatId: card.roomId,
      key: key,
      lender: card.sender.id,
      isMine: card.isOwn,
      thing: thing,
      back: back,
    );
  }

  static Loan? fromJson(Map<dynamic, dynamic> json, String me) {
    final (chatId, key) = (json.text('chat', 255), json.text('key', 40));
    final (lender, thing) = (
      json.text('lender', 255),
      json.text('thing', maxThing),
    );
    final back = json.time('back');
    if ([chatId, key, lender, thing].any((s) => s.isEmpty) || back == null) {
      return null;
    }
    return Loan(
      chatId: chatId,
      key: key,
      lender: lender,
      isMine: lender == me,
      thing: thing,
      back: back,
      said: json.flag('said'),
    );
  }

  final String chatId;
  final String key;

  /// Matrix-ID.
  final String lender;

  /// Ob das eigene Konto verleiht.
  final bool isMine;
  final String thing;

  /// Der Tag, an dem es zurück sein soll.
  final DateTime back;

  /// Der andere sagt, es sei zurück. Bestätigt ist das noch nicht.
  final bool said;

  String get id => '$chatId ${entryId(lender, key)}';

  Map<String, dynamic> toJson() => {
    'chat': chatId,
    'key': key,
    'lender': lender,
    'thing': thing,
    'back': back.millisecondsSinceEpoch,
    if (said) 'said': true,
  };

  /// Wer im Gespräch die Rückgabe gemeldet hat.
  ({bool lender, bool borrower}) returned(List<PluginCard> cards) {
    final by = {
      for (final card in cards)
        if (card.kind == returnKind &&
            card.data.text('for', 40) == key &&
            card.data.text('owner', 255) == lender)
          card.sender.id,
    };
    return (lender: by.remove(lender), borrower: by.isNotEmpty);
  }
}

/// Liest aus den Gesprächen, was gerade verliehen ist, und merkt es sich auf
/// diesem Gerät. So bleibt es sichtbar, auch wenn die Karte weit oben steht.
class LoanBook {
  LoanBook(this.host, this._changed);

  static const _maxChats = 40;

  /// Danach fragt niemand mehr nach.
  static const _keep = Duration(days: 180);

  final PluginHost host;
  final VoidCallback _changed;
  final _loans = <String, Loan>{};
  final _watching = <String, StreamSubscription<List<PluginCard>>>{};
  bool _closed = false;

  /// Was noch aussteht, das Dringendste zuerst.
  List<Loan> get open =>
      _loans.values.toList()..sort((a, b) => a.back.compareTo(b.back));

  Future<void> restore() async {
    if (await host.read('loans') case final List<dynamic> all) {
      final oldest = DateTime.now().subtract(_keep);
      for (final json in all.whereType<Map<dynamic, dynamic>>()) {
        final loan = Loan.fromJson(json, host.me.id);
        if (loan != null && loan.back.isAfter(oldest)) _loans[loan.id] = loan;
      }
    }
  }

  void follow(List<PluginChat> chats) {
    if (_closed) return;
    final wanted = {
      for (final chat
          in chats.where((c) => !c.isGroup && !c.isRequest).take(_maxChats))
        chat.id,
    };
    for (final id in _watching.keys.toList()) {
      if (!wanted.contains(id)) unawaited(_watching.remove(id)?.cancel());
    }
    for (final id in wanted) {
      _watching[id] ??= host
          .cards(id)
          .listen((cards) => _read(id, cards), onError: (Object _) {});
    }
  }

  void close() {
    _closed = true;
    for (final subscription in _watching.values) {
      unawaited(subscription.cancel());
    }
  }

  void _read(String chatId, List<PluginCard> cards) {
    if (_closed) return;
    final before = {for (final loan in _loans.values) loan.id: loan.said};
    for (final loan in cards.map(Loan.of).nonNulls) {
      _loans.putIfAbsent(loan.id, () => loan);
    }
    // Auch Gemerktes prüfen, dessen Karte hier nicht mehr geladen ist.
    for (final loan in [..._loans.values]) {
      if (loan.chatId != chatId) continue;
      final (:lender, :borrower) = loan.returned(cards);
      if (lender || borrower && !loan.isMine) {
        _loans.remove(loan.id);
      } else if (borrower && !loan.said) {
        _loans[loan.id] = Loan.fromJson({
          ...loan.toJson(),
          'said': true,
        }, host.me.id)!;
      }
    }
    final same =
        before.length == _loans.length &&
        _loans.values.every((loan) => before[loan.id] == loan.said);
    if (same) return;
    unawaited(
      host
          .write('loans', [for (final loan in _loans.values) loan.toJson()])
          .catchError((Object _) {}),
    );
    _changed();
  }

  Future<void> lend(String chatId, String thing, DateTime back) => host.post(
    chatId,
    CardDraft(
      kind: loanKind,
      data: {
        'v': 1,
        'key': newKey(),
        'thing': thing,
        'back': back.millisecondsSinceEpoch,
      },
      text: 'Verliehen: $thing, zurück bis ${showDay(back)}',
    ),
  );

  Future<void> giveBack(Loan loan) => host.post(
    loan.chatId,
    CardDraft(
      kind: returnKind,
      data: {
        'v': 1,
        'for': loan.key,
        'owner': loan.lender,
        'thing': loan.thing,
      },
      text: loan.isMine
          ? 'Zurückbekommen: ${loan.thing}'
          : 'Zurückgegeben: ${loan.thing}',
    ),
  );

  PluginChatAction action(PluginChat chat) => PluginChatAction(
    id: 'loan',
    label: 'Verleih festhalten',
    icon: Icons.handshake_outlined,
    run: (context) async {
      final asked = [
        for (final card in await host.cards(chat.id).first)
          if (card.kind == introKind &&
              !card.isOwn &&
              card.data.pick('type', NoteType.values) == NoteType.borrow)
            card.data.text('title', Loan.maxThing),
      ];
      if (!context.mounted) return;
      await openSheet<void>(
        context,
        _LendSheet(this, chat.id, asked.lastOrNull ?? ''),
      );
    },
  );

  /// Die Darstellung im Gespräch. `null`: Die Karte gehört nicht hierher.
  Widget? card(PluginCard card) {
    if (card.kind == returnKind) {
      final thing = card.data.text('thing', Loan.maxThing);
      if (thing.isEmpty) return null;
      final byLender = card.data.text('owner', 255) == card.sender.id;
      return ChatPanel(
        icon: Icons.assignment_turned_in_outlined,
        title: byLender ? 'Zurückbekommen' : 'Zurückgegeben',
        children: [EmojiText(thing)],
      );
    }
    final loan = Loan.of(card);
    if (loan == null) return null;
    return ChatCards(
      host: host,
      chatId: card.roomId,
      builder: (context, cards) => _LoanCard(this, loan, cards),
    );
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard(this.book, this.loan, this.cards);

  final LoanBook book;
  final Loan loan;
  final List<PluginCard> cards;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (:lender, :borrower) = loan.returned(cards);
    final muted = TextStyle(color: skin.textMuted, fontSize: 13);
    return ChatPanel(
      icon: Icons.handshake_outlined,
      title: loan.isMine ? 'Verliehen' : 'Geliehen',
      children: [
        EmojiText(
          loan.thing,
          style: TextStyle(
            color: skin.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          'Zurück bis ${showDay(loan.back)}',
          style: TextStyle(color: skin.text),
        ),
        if (lender)
          Text('Ist zurück', style: muted)
        else ...[
          if (borrower)
            Text(
              loan.isMine
                  ? 'Laut Gegenüber schon zurück'
                  : 'Noch nicht bestätigt',
              style: muted,
            ),
          if (loan.isMine || !borrower)
            OutlinedButton(
              key: Key('loan-back-${loan.key}'),
              onPressed: () => attempt(context, () => book.giveBack(loan)),
              child: Text(loan.isMine ? 'Habe ich zurück' : 'Zurückgegeben'),
            ),
        ],
      ],
    );
  }
}

class _LendSheet extends StatefulWidget {
  const _LendSheet(this.book, this.chatId, this.thing);

  final LoanBook book;
  final String chatId;
  final String thing;

  @override
  State<_LendSheet> createState() => _LendSheetState();
}

class _LendSheetState extends State<_LendSheet> {
  late final _thing = TextEditingController(text: widget.thing);
  late DateTime _back = addDays(dayOf(DateTime.now()), 7);
  bool _busy = false;

  @override
  void dispose() {
    _thing.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final done = await attempt(
      context,
      () => widget.book.lend(widget.chatId, _thing.text.trim(), _back),
    );
    if (!mounted) return;
    if (done) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading(
        'Verleih festhalten',
        hint:
            'Für das, was du verleihst. Simul erinnert euch beide, sehen könnt '
            'es nur ihr zwei.',
      ),
      FormText(
        key: const Key('loan-thing'),
        controller: _thing,
        label: 'Was?',
        hint: 'Bohrmaschine',
        maxLength: Loan.maxThing,
        onChanged: (_) => setState(() {}),
      ),
      DayTimeField(
        keyName: 'loan',
        day: _back,
        minutes: null,
        now: DateTime.now(),
        dayLabel: 'Zurück bis',
        withTime: false,
        onDay: (day) => setState(() => _back = day),
        onMinutes: (_) {},
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('loan-send'),
        onPressed: _busy || _thing.text.trim().isEmpty ? null : _send,
        child: const Text('Festhalten'),
      ),
    ],
  );
}
