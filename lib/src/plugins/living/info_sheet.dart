import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'info.dart';
import 'pictures.dart';
import 'store.dart';

/// Fragt nach einer Zusage oder Absage und sendet sie.
Future<void> sendAnswer(
  BuildContext context,
  LivingStore store,
  PluginChat chat,
  Answer answer,
) async {
  final yes = answer == Answer.yes;
  final text = await askText(
    context,
    title: yes ? 'Zusagen' : 'Absagen',
    action: 'Senden',
    label: 'Nachricht',
    initial: yes
        ? 'Die Wohnung ist deine, wenn du sie noch möchtest.'
        : 'Danke für dein Interesse. Die Wohnung ist inzwischen vergeben.',
    note: yes
        ? 'Eine Zusage ist noch kein Mietvertrag. Nachweise darfst du erst '
              'jetzt verlangen.'
        : '',
    maxLength: 1000,
    lines: 6,
    required: false,
  );
  if (text == null || !context.mounted) return;
  await attempt(context, () => store.answer(chat.id, answer, text));
}

/// Fragt nach dem Text einer Absage an alle in [chats]. `null`: abgebrochen.
Future<String?> askDecline(BuildContext context, List<PluginChat> chats) =>
    askText(
      context,
      title: chats.length == 1 ? 'Absagen' : 'Allen übrigen absagen',
      action: chats.length == 1
          ? 'Absage senden'
          : '${chats.length} Absagen senden',
      label: 'Nachricht',
      initial: 'Danke für dein Interesse. Die Wohnung ist inzwischen vergeben.',
      note:
          'Geht einzeln an ${chats.map((c) => c.name).join(', ')}. Niemand '
          'sieht, wer sonst noch gefragt hat.',
      maxLength: 1000,
      lines: 6,
    );

/// Entfernt einen eigenen Eintrag. Wartet noch jemand auf Antwort, fragt Simul
/// vorher, ob abgesagt werden soll: Danach fehlt die Übersicht.
Future<void> removeHome(
  BuildContext context,
  LivingStore store,
  Entry<Home> entry,
) async {
  const kept = PluginException('Der Eintrag steht noch');
  final offers = entry.isOwn && entry.value.type.hasHome;
  if (offers) await store.syncAnswers(store.askersOf(entry));
  final waiting = offers ? store.undecided(entry) : const <PluginChat>[];
  if (waiting.isNotEmpty) {
    if (!context.mounted) throw kept;
    final decline = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          waiting.length == 1
              ? 'Eine Person wartet noch auf Antwort'
              : '${waiting.length} Personen warten noch auf Antwort',
        ),
        content: Text(
          '${waiting.map((c) => c.name).join(', ')}. Ist der Eintrag weg, '
          'fehlt die Übersicht, absagen kannst du dann nur noch einzeln im '
          'Gespräch.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            key: const Key('remove-silent'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ohne Absage entfernen'),
          ),
          FilledButton(
            key: const Key('remove-decline'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Absagen und entfernen'),
          ),
        ],
      ),
    );
    if (decline == null || !context.mounted) throw kept;
    if (decline) {
      final text = await askDecline(context, waiting);
      if (text == null) throw kept;
      await store.decline(waiting, text);
    }
  }
  await store.removeEntry(entry);
}

/// Verlässt nach Rückfrage Gespräche mit Abgesagten.
class LeaveDeclined extends StatelessWidget {
  const LeaveDeclined({super.key, required this.store, required this.chats});

  final LivingStore store;
  final List<PluginChat> chats;

  Future<void> _leave(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Gespräche mit Abgesagten verlassen?',
      text:
          '${chats.length == 1 ? 'Das Gespräch verschwindet' : '${chats.length} Gespräche verschwinden'} '
          'von deinen Geräten, samt allem, was dir gesendet wurde. Das lässt '
          'sich nicht zurücknehmen.',
      action: 'Verlassen',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, () => store.leave(chats));
  }

  @override
  Widget build(BuildContext context) => TextButton(
    key: const Key('clean-askers'),
    onPressed: () => _leave(context),
    child: const Text('Gespräche mit Abgesagten verlassen'),
  );
}

/// Wählt Angaben der eigenen Selbstauskunft aus und sendet sie an eine Person.
class InfoPage extends StatefulWidget {
  const InfoPage({super.key, required this.store, required this.chat});

  final LivingStore store;
  final PluginChat chat;

  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage> {
  final _chosen = <InfoItem>{};
  List<CardImage> _proofs = const [];
  bool _wants = false;

  SelfInfo get _info => widget.store.info;

  /// Was in dieser Stufe schon gefragt ist und ausgefüllt wurde.
  Map<InfoItem, String> _items(InfoStage stage) => {
    for (final MapEntry(:key, :value) in _info.values.entries)
      if (_chosen.contains(key) && key.stage.index <= stage.index) key: value,
  };

  Future<void> _edit(InfoItem item) async {
    final value = item.answers.isEmpty
        ? await askText(
            context,
            title: item.label,
            action: 'Speichern',
            initial: _info.values[item] ?? '',
            note: 'Bleibt auf diesem Gerät, bis du es sendest.',
            maxLength: InfoItem.maxText,
            required: false,
          )
        : await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(item.label),
              children: [
                for (final answer in [...item.answers, ''])
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, answer),
                    child: Text(answer.isEmpty ? 'Keine Angabe' : answer),
                  ),
              ],
            ),
          );
    if (value == null || !mounted) return;
    await attempt(
      context,
      () => widget.store.setInfo(_info.having(item, value)),
    );
    if (!mounted) return;
    setState(() {
      if (value.trim().isEmpty) _chosen.remove(item);
    });
  }

  Future<bool> _send(BuildContext context, InfoStage stage) async {
    // Erst jetzt nachsehen: Die Zusage kann zurückgezogen sein.
    final cards = await widget.store.host.cards(widget.chat.id).first;
    if (!context.mounted) return false;
    final now = stageIn(cards, widget.chat.peer, wants: _wants);
    if (now.index < stage.index) {
      showNote(context, 'Die Zusage gilt nicht mehr.');
      return false;
    }
    return attempt(
      context,
      () => widget.store.host.post(
        widget.chat.id,
        infoDraft(
          _items(stage),
          stage == InfoStage.promised ? _proofs : const [],
        ),
      ),
      done: 'Gesendet',
    );
  }

  Widget _row(InfoItem item) {
    final value = _info.values[item];
    return Row(
      children: [
        Checkbox(
          key: Key('info-pick-${item.name}'),
          semanticLabel: '${item.label} mitsenden',
          value: _chosen.contains(item),
          onChanged: value == null
              ? null
              : (on) => setState(
                  () => on! ? _chosen.add(item) : _chosen.remove(item),
                ),
        ),
        Expanded(
          child: ListTile(
            key: Key('info-edit-${item.name}'),
            contentPadding: EdgeInsets.zero,
            title: Text(item.label),
            subtitle: Text(value ?? 'Nicht ausgefüllt'),
            trailing: const Icon(Icons.edit_outlined, size: 20),
            onTap: () => _edit(item),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => ChatCards(
      host: widget.store.host,
      chatId: widget.chat.id,
      builder: (context, cards) {
        final stage = stageIn(cards, widget.chat.peer, wants: _wants);
        final nothing =
            _items(stage).isEmpty &&
            (stage != InfoStage.promised || _proofs.isEmpty);
        return FormPage(
          title: 'Angaben senden',
          action: 'Senden',
          missing: nothing ? 'Wähle, was du senden möchtest.' : null,
          onSave: (context) => _send(context, stage),
          children: [
            Notice(
              icon: Icons.lock_outline,
              text:
                  'Nur ${widget.chat.name} bekommt, was du ankreuzt, '
                  'verschlüsselt. Was du weglässt, steht nirgends. Gesendetes '
                  'lässt sich nicht sicher zurückholen.',
            ),
            for (final step in InfoStage.values)
              if (step.index <= stage.index) ...[
                Heading(step.label, hint: step.hint),
                for (final item in InfoItem.values)
                  if (item.stage == step) _row(item),
                if (step == InfoStage.visit)
                  SwitchListTile(
                    key: const Key('info-wants'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Ich habe die Wohnung gesehen und möchte sie mieten',
                    ),
                    subtitle: const Text(
                      'Erst dann darf ein Vermieter nach mehr fragen',
                    ),
                    value: _wants,
                    onChanged: (value) => setState(() => _wants = value),
                  ),
                if (step == InfoStage.promised) ...[
                  const Notice(
                    icon: Icons.shield_outlined,
                    text:
                        'Schwärze auf Nachweisen alles, was niemanden angeht. '
                        'Beim Gehalt reichen Name, Arbeitgeber und Betrag. '
                        'Schick nie ein Bild deines Ausweises: Vorzeigen '
                        'genügt.',
                  ),
                  PictureChoice(
                    host: widget.store.host,
                    images: _proofs,
                    max: 5,
                    label: 'Nachweis hinzufügen',
                    onChanged: (images) => setState(() => _proofs = images),
                  ),
                ],
              ],
            const SizedBox(height: 12),
            Text(
              'Nach Familienstand, Herkunft, Religion, Schwangerschaft oder '
              'Vorstrafen darf niemand fragen.',
              style: TextStyle(color: context.skin.textMuted),
            ),
          ],
        );
      },
    ),
  );
}

/// Zusage, Absage und Selbstauskunft im Gespräch. Alles Fremde nennt, von wem
/// es kommt.
Widget? answerOrInfo(PluginHost host, PluginCard card) {
  final name = shortName(card.sender);
  final text = card.data.text('text', 2000);
  if (card.kind == answerKind) {
    final answer = Answer.of(card);
    if (answer == null) return null;
    final yes = answer == Answer.yes;
    return ChatPanel(
      icon: yes ? Icons.check_circle_outline : Icons.cancel_outlined,
      title: card.edited
          ? 'Nachträglich geändert, gilt nicht'
          : card.isOwn
          ? (yes ? 'Du hast zugesagt' : 'Du hast abgesagt')
          : '$name hat ${yes ? 'zugesagt' : 'abgesagt'}',
      children: [if (text.isNotEmpty) EmojiText(text)],
    );
  }
  if (card.kind != infoKind) return null;
  final items = readItems(card.data.child('items'));
  return ChatPanel(
    icon: Icons.assignment_ind_outlined,
    title: card.isOwn ? 'Deine Angaben' : 'Angaben von $name',
    children: [
      Details([
        for (final MapEntry(:key, :value) in items.entries) (key.label, value),
      ]),
      for (final image in card.images.take(5))
        Builder(
          builder: (context) => SizedBox(
            height: 160,
            child: Pictures(host: host, images: [image]),
          ),
        ),
      if (card.isOwn)
        Builder(
          builder: (context) => TextButton(
            key: const Key('info-remove'),
            onPressed: () async {
              final sure = await confirm(
                context,
                title: 'Angaben zurücknehmen?',
                text:
                    'Sie verschwinden aus dem Gespräch. Ob sie schon gelesen '
                    'oder gespeichert wurden, lässt sich nicht feststellen.',
                action: 'Zurücknehmen',
              );
              if (!sure || !context.mounted) return;
              await attempt(context, () => host.remove(card.roomId, card.id));
            },
            child: const Text('Zurücknehmen'),
          ),
        )
      else
        const Text(
          'Nutze sie nur für diese Wohnung und lösch sie, wenn du dich '
          'entschieden hast.',
        ),
    ],
  );
}
