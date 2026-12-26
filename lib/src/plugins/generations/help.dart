import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'common.dart';
import 'guides.dart';
import 'offer.dart';
import 'scam.dart';
import 'store.dart';

/// Betrug erkennen, Anleitungen, Ansprechpersonen und die Schriftgröße.
class HelpPage extends StatelessWidget {
  HelpPage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host);

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => LargeText(
    store: store,
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageList(
        children: [
          Panel(
            title: 'Ist das Betrug?',
            hint:
                'Eine Nachricht, ein Anruf oder ein Brief kommt dir komisch '
                'vor? Prüf es hier. Der Text bleibt auf diesem Gerät.',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('open-check'),
                  onPressed: () =>
                      openLarge(context, store, CheckPage(store: store)),
                  child: const Text('Jetzt prüfen'),
                ),
                OutlinedButton(
                  key: const Key('open-safety'),
                  onPressed: () =>
                      openLarge(context, store, SafetyPage(host: store.host)),
                  child: const Text('Sicher bleiben'),
                ),
              ],
            ),
          ),
          SwitchListTile(
            key: const Key('large-text'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Größere Schrift'),
            subtitle: const Text('Gilt überall in diesem Bereich'),
            value: store.large ?? false,
            onChanged: (value) => attempt(context, () => store.setLarge(value)),
          ),
          if (store.boards.isNotEmpty) _Carers(store: store),
          const Heading(
            'Merkzettel',
            hint: 'Anleitungen aus deinen Gesprächen, nur auf diesem Gerät',
          ),
          if (store.guides.isEmpty)
            const Text(
              'Schickt dir jemand eine Anleitung, kannst du sie hier '
              'aufheben.',
            ),
          for (final guide in store.guides)
            GuideTile(store: store, guide: guide, kept: true),
          const Heading('So geht es in Simul'),
          for (final guide in simulGuides)
            GuideTile(store: store, guide: guide),
        ],
      ),
    ),
  );
}

/// An wen man sich in einem Kreis wendet.
class _Carers extends StatelessWidget {
  const _Carers({required this.store});

  final GenerationsStore store;

  Future<void> _write(BuildContext context, PluginUser user) async {
    if (!await isAdult(context, store) || !context.mounted) return;
    final text = await askText(
      context,
      title: '${shortName(user)} schreiben',
      action: 'Senden',
      label: 'Worum geht es?',
      maxLength: 1000,
      lines: 6,
    );
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.writeTo(user, text)),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Heading(
        'Ansprechpersonen',
        hint: 'Sie betreuen deine Kreise und kümmern sich um Meldungen.',
      ),
      for (final board in store.boards)
        for (final carer in store.carers(board.id))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: store.host.avatar(carer.user),
            title: Text(carer.isOwn ? 'Du' : shortName(carer.user)),
            subtitle: Text(board.name),
            trailing: carer.isOwn
                ? null
                : OutlinedButton(
                    key: Key('carer-${board.id}-${carer.user.id}'),
                    onPressed: () => _write(context, carer.user),
                    child: const Text('Schreiben'),
                  ),
          ),
    ],
  );
}

/// Eine Anleitung in einer Liste.
class GuideTile extends StatelessWidget {
  const GuideTile({
    super.key,
    required this.store,
    required this.guide,
    this.kept = false,
  });

  final GenerationsStore store;
  final Guide guide;

  /// Vom Merkzettel, also von jemand anderem.
  final bool kept;

  Future<void> _drop(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Anleitung entfernen?',
      text: 'Sie steht noch im Gespräch, bis du es löschst.',
      action: 'Entfernen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => store.drop(guide));
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    key: Key('guide-${guide.title}'),
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      kept ? Icons.checklist_outlined : Icons.lightbulb_outline,
      color: context.skin.accent,
    ),
    title: EmojiText(guide.title),
    subtitle: Text(
      [
        if (kept) guide.origin,
        guide.steps.length == 1
            ? 'Ein Schritt'
            : '${guide.steps.length} Schritte',
      ].join(' · '),
    ),
    trailing: kept
        ? IconButton(
            key: Key('guide-drop-${guide.title}'),
            tooltip: 'Entfernen',
            onPressed: () => _drop(context),
            icon: const Icon(Icons.delete_outline),
          )
        : const Icon(Icons.chevron_right),
    onTap: () => openLarge<void>(
      context,
      store,
      GuideReader(guide: guide, foreign: kept),
    ),
  );
}

/// Ein Schritt je Seite, groß, zum Mitmachen.
class GuideReader extends StatefulWidget {
  const GuideReader({super.key, required this.guide, required this.foreign});

  final Guide guide;

  /// Von jemand anderem, also mit Absender und Warnungen.
  final bool foreign;

  @override
  State<GuideReader> createState() => _GuideReaderState();
}

class _GuideReaderState extends State<GuideReader> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final guide = widget.guide;
    final last = _step == guide.steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text('Schritt ${_step + 1} von ${guide.steps.length}'),
      ),
      body: PageList(
        width: 620,
        children: [
          if (widget.foreign)
            Text(guide.origin, style: TextStyle(color: skin.textMuted)),
          EmojiText(
            guide.title,
            style: TextStyle(color: skin.textMuted, fontSize: 16),
          ),
          if (widget.foreign) Warnings(warningsIn(guide.asText)),
          const SizedBox(height: 28),
          EmojiText(
            guide.steps[_step],
            key: const Key('guide-step'),
            style: TextStyle(
              color: skin.text,
              fontSize: 26,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        width: 620,
        secondary: OutlinedButton(
          key: const Key('guide-back'),
          onPressed: _step == 0 ? null : () => setState(() => _step--),
          child: const Text('Zurück'),
        ),
        primary: FilledButton(
          key: const Key('guide-next'),
          onPressed: () =>
              last ? Navigator.pop(context) : setState(() => _step++),
          child: Text(last ? 'Fertig' : 'Weiter'),
        ),
      ),
    );
  }
}

/// Prüft einen Text auf bekannte Maschen, nur auf diesem Gerät. Nie heißt es,
/// etwas sei unbedenklich.
class CheckPage extends StatefulWidget {
  const CheckPage({super.key, required this.store, this.text = ''});

  final GenerationsStore store;

  /// Wird gleich geprüft.
  final String text;

  @override
  State<CheckPage> createState() => _CheckPageState();
}

class _CheckPageState extends State<CheckPage> {
  late final _text = TextEditingController(text: widget.text);
  late List<Warning>? _found = widget.text.isEmpty
      ? null
      : warningsIn(widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      return showNote(context, 'In der Zwischenablage ist kein Text.');
    }
    _text.text = text;
    _check();
  }

  void _check() => setState(() => _found = warningsIn(_text.text));

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Scaffold(
      appBar: AppBar(title: const Text('Ist das Betrug?')),
      body: PageList(
        children: [
          const Text(
            'Füg die Nachricht ein, oder schreib auf, was am Telefon gesagt '
            'wurde. Nichts davon verlässt dieses Gerät.',
          ),
          FormText(
            key: const Key('check-text'),
            controller: _text,
            label: 'Nachricht oder Anruf',
            maxLength: maxChecked,
            lines: 12,
            onChanged: (_) => setState(() => _found = null),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: const Key('check-run'),
                onPressed: _text.text.trim().isEmpty ? null : _check,
                child: const Text('Prüfen'),
              ),
              OutlinedButton(
                key: const Key('check-paste'),
                onPressed: _paste,
                child: const Text('Einfügen'),
              ),
            ],
          ),
          if (found != null) ...[
            Heading(
              key: const Key('check-result'),
              found.isEmpty ? 'Nichts Bekanntes gefunden' : 'Sei vorsichtig',
            ),
            if (found.isEmpty)
              const Text(
                'Das heißt nicht, dass es harmlos ist. Simul kennt nur einige '
                'Maschen, und Betrüger denken sich neue aus.',
              )
            else
              Warnings(found),
            const Heading('Das hilft immer'),
            const Text(
              '1. Antworte nicht, öffne keinen Link und zahle nichts.\n'
              '2. Ruf selbst an, unter der Nummer, die du schon kennst.\n'
              '3. Sprich mit jemandem, dem du vertraust.',
              style: TextStyle(fontSize: 16, height: 1.5),
            ),
            const SizedBox(height: 12),
            PhoneLine(
              host: widget.store.host,
              name: safetyNumbers.first.$1,
              number: safetyNumbers.first.$2,
              hint: safetyNumbers.first.$3,
            ),
            PhoneLine(
              host: widget.store.host,
              name: safetyNumbers[1].$1,
              number: safetyNumbers[1].$2,
              hint: safetyNumbers[1].$3,
            ),
          ],
        ],
      ),
    );
  }
}

/// Rat gegen Betrug. Aus einem Gespräch heraus auch mit Melden und Blockieren.
class SafetyPage extends StatelessWidget {
  const SafetyPage({super.key, required this.host, this.chat});

  final PluginHost host;
  final PluginChat? chat;

  /// Gemeldet wird die jüngste fremde Karte. Einzelne Nachrichten sieht ein
  /// Bereich nicht.
  Future<void> _report(BuildContext context, PluginCard card) async {
    final reason = await askText(
      context,
      title: 'Melden',
      action: 'Melden',
      label: 'Was ist passiert?',
      note:
          'Die Meldung geht an den Betreiber deines Servers. Er sieht, dass sie '
          'von dir kommt. Das Gespräch kann er nicht lesen, beschreib es '
          'deshalb.',
      lines: 6,
    );
    if (reason == null || !context.mounted) return;
    await attempt(
      context,
      () => host.report(card.roomId, card.id, reason),
      done: 'Gemeldet',
    );
  }

  Future<void> _block(BuildContext context, String userId) async {
    final sure = await confirm(
      context,
      title: 'Person blockieren?',
      text:
          'Du siehst dann nichts mehr von ihr, auch nicht in anderen Teilen '
          'von Simul. Sie erfährt davon nichts. Willst du sie melden, tu das '
          'zuerst: Danach findet der Server ihre Nachrichten nicht mehr.',
      action: 'Blockieren',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => host.block(userId)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final peer = chat?.isGroup ?? true ? null : chat?.peer;
    return Scaffold(
      appBar: AppBar(title: const Text('Sicher bleiben')),
      body: PageList(
        children: [
          if (peer != null)
            Panel(
              title: 'Stimmt hier etwas nicht?',
              hint:
                  'Du musst nicht antworten und nichts erklären. Kommt die '
                  'Person aus einem deiner Kreise, sag es auch der '
                  'Ansprechperson. Du findest sie unter „Hilfe“.',
              child: ChatCards(
                host: host,
                chatId: chat!.id,
                builder: (context, cards) {
                  final card = cards.where((c) => !c.isOwn).lastOrNull;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (card != null)
                        FilledButton(
                          key: const Key('safety-report'),
                          onPressed: () => _report(context, card),
                          child: const Text('Melden'),
                        ),
                      OutlinedButton(
                        key: const Key('safety-block'),
                        onPressed: () => _block(context, peer),
                        child: const Text('Person blockieren'),
                      ),
                    ],
                  );
                },
              ),
            ),
          for (final (title, text) in safetyRules)
            Panel(
              title: title,
              child: Text(
                text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.45),
              ),
            ),
          const Heading('Hier hilft jemand', hint: 'Nummern für Deutschland'),
          for (final (name, number, hint) in safetyNumbers)
            PhoneLine(host: host, name: name, number: number, hint: hint),
        ],
      ),
    );
  }
}
