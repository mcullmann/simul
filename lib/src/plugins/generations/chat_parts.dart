import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'common.dart';
import 'help.dart';
import 'offer.dart';
import 'prompts.dart';
import 'scam.dart';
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
        title: story.isNotEmpty
            ? 'Zu einer Geschichte'
            : roles.isNotEmpty
            ? 'Zu einem Eintrag'
            : 'Aus dem Kreis',
        children: [
          if (story.isNotEmpty) EmojiText('„$story“'),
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
      return guide == null ? null : _GuideCard(host, card, guide);
    default:
      return null;
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard(this.host, this.card, this.sent);

  final PluginHost host;
  final PluginCard card;

  /// Wie sie im Gespräch steht. Von wem sie ist, sagt die Karte, nicht ihr
  /// Inhalt.
  final Guide sent;

  Guide get _guide => Guide(
    title: sent.title,
    steps: sent.steps,
    from: card.isOwn ? '' : shortName(card.sender),
  );

  Future<void> _keep(BuildContext context, List<Warning> warnings) async {
    if (warnings.isNotEmpty) {
      final sure = await confirm(
        context,
        title: 'Trotzdem aufheben?',
        text:
            '${warnings.map((w) => w.advice).join('\n\n')}\n\n'
            'Heb die Anleitung nur auf, wenn du ${shortName(card.sender)} '
            'wirklich kennst.',
        action: 'Aufheben',
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(context, () => GenerationsStore.of(host).keep(_guide));
  }

  @override
  Widget build(BuildContext context) {
    final store = GenerationsStore.of(host);
    final guide = _guide;
    final skin = context.skin;
    final warnings = card.isOwn ? const <Warning>[] : warningsIn(guide.asText);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => ChatPanel(
        icon: Icons.checklist_outlined,
        title: card.isOwn ? 'Deine Anleitung' : guide.origin,
        children: [
          EmojiText(
            guide.title,
            style: TextStyle(
              color: skin.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (warnings.isNotEmpty) Warnings(warnings),
          for (final (i, step) in guide.steps.indexed)
            EmojiText(
              '${i + 1}. $step',
              style: TextStyle(color: skin.text, fontSize: 16, height: 1.4),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                key: Key('read-${card.id}'),
                onPressed: () => openLarge<void>(
                  context,
                  store,
                  GuideReader(guide: guide, foreign: !card.isOwn),
                ),
                child: const Text('Schritt für Schritt'),
              ),
              if (!card.isOwn)
                store.has(guide)
                    ? Text(
                        'Steht auf deinem Merkzettel',
                        style: TextStyle(color: skin.textMuted),
                      )
                    : TextButton(
                        key: Key('keep-${card.id}'),
                        onPressed: () => _keep(context, warnings),
                        child: const Text('Auf den Merkzettel'),
                      ),
            ],
          ),
        ],
      ),
    );
  }
}

List<PluginChatAction> generationsActions(PluginHost host, PluginChat chat) {
  final store = GenerationsStore.of(host);
  return [
    PluginChatAction(
      id: 'guide',
      label: 'Anleitung',
      icon: Icons.checklist_outlined,
      run: (context) => openLarge<void>(
        context,
        store,
        WriteGuide(store: store, chatId: chat.id),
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
          initial: (allPrompts.toList()..shuffle()).first,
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
      run: (context) =>
          openLarge<void>(context, store, SafetyPage(host: host, chat: chat)),
    ),
  ];
}

/// Warnungen über einem Gespräch, bis sie gelesen sind.
class ChatWarnings extends StatelessWidget {
  const ChatWarnings({super.key, required this.store, required this.chat});

  final GenerationsStore store;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final warnings = store.warnings(chat.id);
      if (warnings.isEmpty) return const SizedBox.shrink();
      // Eine zur Zeit, sonst bleibt vom Gespräch nichts zu sehen.
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Warnings(
          [warnings.first],
          onRead: (warning) =>
              attempt(context, () => store.dismiss(chat.id, warning)),
        ),
      );
    },
  );
}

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
      const Heading(
        'Schritt für Schritt',
        hint: 'Ein Handgriff je Schritt, mit den Worten auf dem Bildschirm.',
      ),
      for (final (i, step) in _steps.indexed)
        FormText(
          key: Key('guide-step-$i'),
          controller: step,
          label: '${i + 1}. Schritt',
          maxLength: Guide.maxStep,
          lines: 3,
          onChanged: (_) => setState(() {}),
        ),
      if (_steps.length < Guide.maxSteps)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('guide-more'),
            onPressed: () =>
                setState(() => _steps.add(TextEditingController())),
            icon: const Icon(Icons.add),
            label: const Text('Weiterer Schritt'),
          ),
        ),
    ],
  );
}
