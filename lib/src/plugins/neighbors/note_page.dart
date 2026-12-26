import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/ical.dart';
import 'edit_note.dart';
import 'note.dart';
import 'replies.dart';
import 'store.dart';

void openNote(BuildContext context, NeighborStore store, String id) =>
    openPage<void>(context, NotePage(store: store, id: id));

class NotePage extends StatelessWidget {
  const NotePage({super.key, required this.store, required this.id});

  final NeighborStore store;
  final String id;

  Future<void> _accept(
    BuildContext context,
    Entry<Note> note,
    PluginUser helper,
  ) => attempt(context, () async {
    final chat = await store.accept(note, helper);
    if (context.mounted) Navigator.pop(context);
    store.host.openChat(chat);
  });

  Future<void> _export(BuildContext context, Entry<Note> note) =>
      attempt(context, () async {
        final value = note.value;
        final path = await store.host.saveFile(
          'termin.ics',
          utf8.encode(
            writeIcs('', [
              IcsDraft(
                uid: '${note.key}@simul',
                title: value.title,
                start: value.at!,
                end: value.at!.add(const Duration(hours: 1)),
                note: value.text,
              ),
            ], now: store.now),
          ),
        );
        if (path != null && context.mounted) showNote(context, 'Gespeichert');
      });

  Future<void> _answer(BuildContext context, Entry<Note> note) async {
    String? chat;
    final done = await attempt(context, () async {
      chat = await store.answer(note);
    });
    if (!done || !context.mounted) return;
    Navigator.pop(context);
    store.host.openChat(chat!);
  }

  Future<void> _gather(BuildContext context, Entry<Note> note) async {
    String? name;
    if (store.groupOf(note) == null) {
      name = await askText(
        context,
        title: 'Gruppe eröffnen',
        action: 'Eröffnen',
        label: 'Name',
        note:
            'Eingeladen wird, wer sich angeschlossen hat. Den Namen der Gruppe '
            'kann der Server lesen, die Nachrichten nicht.',
        initial: note.value.type.label,
        maxLength: 60,
        lines: 1,
      );
      if (name == null || !context.mounted) return;
    }
    await attempt(context, () async {
      final chat = await store.gather(note, name: name);
      if (context.mounted) Navigator.pop(context);
      store.host.openChat(chat);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final note = store.note(id);
      if (note == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.push_pin_outlined,
            text: 'Dieser Zettel hängt nicht mehr',
          ),
        );
      }
      final value = note.value;
      final open = value.isOpen(store.now);
      final echoes = store.echoes(note);
      final joined = echoes.any((e) => e.isOwn);
      final helper = store.helperOf(note);
      return Scaffold(
        appBar: AppBar(
          title: Text(value.type.label),
          actions: [
            CardMenu(
              host: store.host,
              onRemove: store.removeCard,
              card: note.card,
              moderates: store.moderates(note.boardId),
              own: [
                if (open)
                  (
                    Icons.edit_outlined,
                    'Bearbeiten',
                    () => openPage<bool>(
                      context,
                      EditNote(store: store, entry: note),
                    ),
                  ),
                if (open)
                  (
                    Icons.more_time,
                    'Länger hängen lassen',
                    () => attempt(
                      context,
                      () => store.extend(note),
                      done: 'Hängt wieder ${value.type.days} Tage',
                    ),
                  ),
              ],
              onGone: () => Navigator.maybePop(context),
            ),
          ],
        ),
        body: PageList(
          children: [
            SelectableText(
              value.title,
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                store.host.avatar(note.sender, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Facts([
                    note.isOwn ? 'Von dir' : shortName(note.sender),
                    showAgo(note.since),
                    if (open) 'hängt bis ${showDay(value.until)}',
                    if (note.card.edited) 'geändert',
                  ]),
                ),
              ],
            ),
            if (store.isUrgent(note) || value.at != null) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (store.isUrgent(note)) Tag('Eilig', color: skin.danger),
                  if (value.at case final at?) ...[
                    Tag(showWhen(at, store.now), icon: Icons.event_outlined),
                    TextButton(
                      key: const Key('note-ics'),
                      onPressed: () => _export(context, note),
                      child: const Text('Für den Kalender speichern'),
                    ),
                  ],
                ],
              ),
            ],
            if (value.text.isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(
                value.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            ],
            if (note.card.images.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Pictures(host: store.host, images: note.card.images),
              ),
            const SizedBox(height: 18),
            if (value.type == NoteType.found && open)
              Notice(
                icon: Icons.key_outlined,
                text: note.isOwn
                    ? 'Lass dir ein Merkmal nennen, das hier nicht steht, bevor '
                          'du den Fund herausgibst.'
                    : 'Gehört es dir? Nenn im Gespräch ein Merkmal, das hier '
                          'nicht steht.',
              ),
            if (helper != null)
              Notice(
                icon: Icons.handshake_outlined,
                text: helper.id == store.host.me.id
                    ? 'Du hilfst hier.'
                    : '${shortName(helper)} hilft.',
              )
            else if (echoes.isNotEmpty &&
                !(note.isOwn && value.type == NoteType.need))
              Notice(
                icon: Icons.group_outlined,
                text: '${value.type.echo}: ${namesOf(echoes)}',
              ),
            if (store.changedSince(note))
              const Notice(
                icon: Icons.edit_note_outlined,
                text:
                    'Der Zettel wurde geändert, seit du dich angeschlossen '
                    'hast. Deine Zustimmung zählt nicht mehr.',
              ),
            if (open &&
                note.isOwn &&
                helper == null &&
                value.type == NoteType.need &&
                echoes.isNotEmpty)
              Panel(
                title: 'Wer helfen will',
                child: Column(
                  children: [
                    for (final echo in echoes)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: store.host.avatar(echo.sender, size: 36),
                        title: Text(shortName(echo.sender)),
                        trailing: OutlinedButton(
                          key: Key('accept-${echo.sender.id}'),
                          onPressed: () => _accept(context, note, echo.sender),
                          child: const Text('Annehmen'),
                        ),
                      ),
                  ],
                ),
              ),
            if (!open) ...[
              Text(
                value.done ? 'Erledigt' : 'Abgelaufen',
                style: TextStyle(color: skin.textMuted),
              ),
              if (note.isOwn) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('note-again'),
                  onPressed: () => attempt(
                    context,
                    () => store.extend(note),
                    done: 'Hängt wieder',
                  ),
                  child: const Text('Noch einmal aufhängen'),
                ),
              ],
            ] else if (note.isOwn) ...[
              if (value.type == NoteType.idea && echoes.isNotEmpty) ...[
                OutlinedButton.icon(
                  key: const Key('note-group'),
                  onPressed: () => _gather(context, note),
                  icon: const Icon(Icons.forum_outlined),
                  label: Text(
                    store.groupOf(note) == null
                        ? 'Gruppe mit allen, die dabei sind'
                        : 'Zur Gruppe',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton.icon(
                key: const Key('note-done'),
                onPressed: () async {
                  if (await attempt(context, () => store.finish(note)) &&
                      context.mounted) {
                    Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.check),
                label: const Text('Erledigt, Zettel abnehmen'),
              ),
            ] else ...[
              if (value.type.echo case final echo?) ...[
                FilledButton.icon(
                  key: const Key('note-echo'),
                  onPressed: () => attempt(
                    context,
                    () => store.echo(note, '$echo: ${value.title}'),
                  ),
                  icon: Icon(joined ? Icons.check : Icons.add),
                  label: Text(joined ? '$echo, zurücknehmen' : echo),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('note-answer'),
                  onPressed: () => _answer(context, note),
                  child: Text(value.type.answer),
                ),
              ] else
                FilledButton(
                  key: const Key('note-answer'),
                  onPressed: () => _answer(context, note),
                  child: Text(value.type.answer),
                ),
            ],
            Replies(store: store, note: note, open: open),
          ],
        ),
      );
    },
  );
}
