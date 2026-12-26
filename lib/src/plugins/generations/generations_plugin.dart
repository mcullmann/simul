import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'book_store.dart';
import 'chat_parts.dart';
import 'common.dart';
import 'export.dart';
import 'help.dart';
import 'people.dart';
import 'rhythm.dart';
import 'store.dart';
import 'stories.dart';

const _dates = Proposals(
  label: 'Termin vorschlagen',
  title: 'Terminvorschlag',
  ways: {'call': 'Anruf', 'meet': 'Treffen'},
  minutes: 60,
);

/// Generationen: Jung und Alt reden, erklären und lernen voneinander. Aufbau in
/// `docs/menschen.md`.
class GenerationsPlugin extends SimulPlugin {
  const GenerationsPlugin();

  @override
  String get id => 'generations';
  @override
  String get name => 'Generationen';
  @override
  String get tagline => 'Jung und Alt erzählen, erklären und lernen.';
  @override
  IconData get icon => Icons.diversity_1_outlined;
  @override
  Color get color => const Color(0xFF84506A);
  @override
  PluginGroup get group => PluginGroup.people;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.signals,
    PluginNeed.calls,
    PluginNeed.pictures,
    PluginNeed.voice,
  };
  @override
  String get privacyNote =>
      'Deinen Eintrag und deine Geschichten lesen die Mitglieder deiner '
      'Kreise, mit deinem Namen und deiner Matrix-ID. Dein Lebensbuch liest '
      'nur, wen du dazu einlädst. Merkzettel, Entwürfe und Betrugsprüfung '
      'bleiben auf diesem Gerät. Der Server sieht, in welchen Kreisen du bist, '
      'dass du ein Lebensbuch hast, wer dort mitliest und mit wem du schreibst, '
      'aber nicht was. Ob jemand wirklich volljährig ist, kann Simul nicht '
      'prüfen.';

  @override
  void start(PluginHost host) {
    GenerationsStore.of(host);
    BookStore.of(host);
  }

  @override
  void stop(PluginHost host) {
    GenerationsStore.slot.close(host);
    BookStore.slot.close(host);
  }

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'people',
      label: 'Menschen',
      icon: Icons.people_outline,
      build: (context, host) => PeoplePage(host: host),
    ),
    PluginSection(
      id: 'stories',
      label: 'Erzählen',
      icon: Icons.menu_book_outlined,
      build: (context, host) => StoriesPage(host: host),
    ),
    PluginSection(
      id: 'help',
      label: 'Hilfe',
      icon: Icons.checklist_outlined,
      build: (context, host) => HelpPage(host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      generationsCard(context, host, card) ??
      rhythmCard(host, card) ??
      _dates.card(host, card);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    _dates.action(host, chat),
    if (!chat.isGroup) rhythmAction(host, chat),
    ...generationsActions(host, chat),
  ];

  @override
  List<PluginChatAction> messageActions(
    PluginHost host,
    PluginChat chat,
    PluginMessage message,
  ) => [
    if (!message.isOwn)
      PluginChatAction(
        id: 'check',
        label: 'Ist das Betrug?',
        icon: Icons.shield_outlined,
        run: (context) {
          final store = GenerationsStore.of(host);
          return openLarge<void>(
            context,
            store,
            CheckPage(store: store, text: message.text),
          );
        },
      ),
  ];

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NextDate(host: host, chat: chat, proposals: _dates),
      NextRhythm(store: GenerationsStore.of(host), chat: chat),
      ChatWarnings(store: GenerationsStore.of(host), chat: chat),
    ],
  );

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OwnData(
        store: GenerationsStore.of(host),
        hint: 'Dein Lebensbuch ist hier nicht dabei.',
      ),
      _BookData(host),
    ],
  );

  @override
  Widget? buildTile(BuildContext context, PluginHost host) => ListenableBuilder(
    listenable: GenerationsStore.of(host),
    builder: (context, _) => Text(
      GenerationsStore.of(host).prompt,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// Das Lebensbuch in den Einstellungen des Bereichs.
class _BookData extends StatelessWidget {
  const _BookData(this.host);

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final books = BookStore.of(host);
    return ListenableBuilder(
      listenable: books,
      builder: (context, _) => books.mine.isEmpty
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Heading('Dein Lebensbuch'),
                Text(switch (books.stories.length) {
                  1 => 'Eine Geschichte',
                  final count => '$count Geschichten',
                }, style: TextStyle(color: context.skin.textMuted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      key: const Key('book-data-export'),
                      onPressed: () => exportBook(context, books),
                      child: const Text('Kopie speichern'),
                    ),
                    TextButton(
                      key: const Key('book-data-remove'),
                      onPressed: () => _remove(context, books),
                      child: const Text('Lebensbuch löschen'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Future<void> _remove(BuildContext context, BookStore books) async {
    final sure = await confirm(
      context,
      title: 'Lebensbuch löschen?',
      text:
          'Alle Geschichten verschwinden, auch für die, die mitlesen. Das lässt '
          'sich nicht zurücknehmen. Speichere vorher eine Kopie.',
      action: 'Endgültig löschen',
    );
    if (sure && context.mounted) {
      await attempt(context, books.removeBook, done: 'Gelöscht');
    }
  }
}
