import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'pages.dart';
import 'store.dart';

/// Was die Karten der Generationen im Gespräch zeigen.
Widget? generationsCard(
  BuildContext context,
  PluginHost host,
  PluginCard card,
) {
  final data = card.data;
  switch (card.kind) {
    case helloKind:
      final roles = data.picks('roles', Role.values);
      final (story, text) = (data.text('story', 200), data.text('text', 1000));
      return ChatPanel(
        icon: Icons.diversity_1_outlined,
        title: story.isEmpty ? 'Zu einem Eintrag' : 'Zu einer Geschichte',
        children: [
          if (story.isNotEmpty) EmojiText(story),
          for (final role in roles)
            Text(
              '„${role.sentence}“',
              style: TextStyle(color: context.skin.textMuted),
            ),
          if (text.isNotEmpty) EmojiText(text),
        ],
      );
    case guideKind:
      final guide = Guide.fromData(data);
      if (guide == null) return null;
      final store = GenerationsStore.of(host);
      return ListenableBuilder(
        listenable: store,
        builder: (context, _) => ChatPanel(
          icon: Icons.checklist_outlined,
          title: guide.title,
          children: [
            Steps(guide.steps),
            if (!card.isOwn)
              store.has(guide)
                  ? Text(
                      'Steht auf deinem Merkzettel',
                      style: TextStyle(color: context.skin.textMuted),
                    )
                  : OutlinedButton(
                      key: Key('keep-${card.id}'),
                      onPressed: () => attempt(
                        context,
                        () => store.keep(
                          Guide(
                            title: guide.title,
                            steps: guide.steps,
                            from: shortName(card.sender),
                          ),
                        ),
                      ),
                      child: const Text('Auf den Merkzettel'),
                    ),
          ],
        ),
      );
    default:
      return null;
  }
}

List<PluginChatAction> generationsActions(PluginHost host, PluginChat chat) => [
  PluginChatAction(
    id: 'guide',
    label: 'Anleitung',
    icon: Icons.checklist_outlined,
    run: (context) => openPage<void>(
      context,
      WriteGuide(store: GenerationsStore.of(host), chatId: chat.id),
    ),
  ),
  PluginChatAction(
    id: 'question',
    label: 'Frage zum Erzählen',
    icon: Icons.menu_book_outlined,
    run: (context) async {
      final text = await askText(
        context,
        title: 'Frage zum Erzählen',
        action: 'Senden',
        initial: (weeklyPrompts.toList()..shuffle()).first,
        maxLength: Story.maxPrompt,
      );
      if (text == null || !context.mounted) return;
      await attempt(context, () => host.sendText(chat.id, text));
    },
  ),
  PluginChatAction(
    id: 'safety',
    label: 'Sicher bleiben',
    icon: Icons.shield_outlined,
    run: (context) => openPage<void>(context, const SafetyPage()),
  ),
];

class WriteGuide extends StatefulWidget {
  const WriteGuide({super.key, required this.store, required this.chatId});

  final GenerationsStore store;
  final String chatId;

  @override
  State<WriteGuide> createState() => _WriteGuideState();
}

class _WriteGuideState extends State<WriteGuide> {
  final _title = TextEditingController();
  final _steps = [TextEditingController(), TextEditingController()];

  @override
  void dispose() {
    for (final field in [_title, ..._steps]) {
      field.dispose();
    }
    super.dispose();
  }

  List<String> get _texts => [
    for (final step in _steps)
      if (step.text.trim() case final text when text.isNotEmpty) text,
  ];

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Anleitung schreiben',
    action: 'Senden',
    missing: _title.text.trim().isEmpty
        ? 'Wozu ist die Anleitung?'
        : _texts.isEmpty
        ? 'Schreib mindestens einen Schritt.'
        : null,
    onSave: (context) => attempt(
      context,
      () => widget.store.sendGuide(
        widget.chatId,
        Guide(title: _title.text.trim(), steps: _texts),
      ),
    ),
    children: [
      FormText(
        key: const Key('guide-title'),
        controller: _title,
        label: 'Wozu?',
        hint: 'Ein Foto verschicken',
        onChanged: (_) => setState(() {}),
      ),
      Heading(
        'Schritt für Schritt',
        hint: 'Ein Handgriff je Schritt, mit den Worten auf dem Bildschirm.',
      ),
      for (final (i, step) in _steps.indexed)
        FormText(
          key: Key('guide-step-$i'),
          controller: step,
          label: '${i + 1}. Schritt',
          maxLength: 300,
          lines: 3,
          onChanged: (_) => setState(() {}),
        ),
      if (_steps.length < Guide.maxSteps)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () =>
                setState(() => _steps.add(TextEditingController())),
            icon: const Icon(Icons.add),
            label: const Text('Weiterer Schritt'),
          ),
        ),
    ],
  );
}
