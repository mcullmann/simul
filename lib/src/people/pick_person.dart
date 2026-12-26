import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../door/doors.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';

final _matrixId = RegExp(r'^@[^\s:]+:[^\s:]+(:\d+)?$');

/// Lässt jemanden aus den eigenen Direktchats wählen oder eine Matrix-ID
/// eintippen. Ein Bereich erfährt nur, wer am Ende gewählt ist.
Future<(String id, String name)?> pickPerson(
  BuildContext context, {
  required String title,
  String note = '',
  Set<String> without = const {},
}) async {
  final person = await showDialog<(String, String)>(
    context: context,
    builder: (_) => _PickPerson(title: title, without: without),
  );
  if (person == null || !context.mounted) return null;
  final (id, name) = person;
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: EmojiText('${name.isEmpty ? id : name} einladen?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text([if (name.isNotEmpty) id, ?_text(note)].join('\n\n')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('person-ok'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Einladen'),
        ),
      ],
    ),
  );
  return sure ?? false ? person : null;
}

String? _text(String text) => text.isEmpty ? null : text;

class _PickPerson extends ConsumerStatefulWidget {
  const _PickPerson({required this.title, required this.without});

  final String title;
  final Set<String> without;

  @override
  ConsumerState<_PickPerson> createState() => _PickPersonState();
}

class _PickPersonState extends ConsumerState<_PickPerson> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final wanted = _text.toLowerCase();
    final people = [
      for (final one in ref.watch(doorPeopleProvider))
        if (!widget.without.contains(one.userId) &&
            (one.name.toLowerCase().contains(wanted) ||
                one.userId.toLowerCase().contains(wanted)))
          one,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final typed =
        _matrixId.hasMatch(_text) &&
        _text.length <= 255 &&
        !widget.without.contains(_text) &&
        people.every((one) => one.userId != _text);
    return AlertDialog(
      title: EmojiText(widget.title),
      content: SizedBox(
        width: 420,
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            TextField(
              key: const Key('person-text'),
              autocorrect: false,
              onChanged: (value) => setState(() => _text = value.trim()),
              decoration: const InputDecoration(
                labelText: 'Name oder Matrix-ID',
                hintText: '@name:server.de',
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  if (typed)
                    ListTile(
                      key: const Key('person-typed'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.alternate_email),
                      title: Text(_text),
                      onTap: () => Navigator.pop(context, (_text, '')),
                    ),
                  for (final one in people)
                    ListTile(
                      key: Key('person-${one.userId}'),
                      contentPadding: EdgeInsets.zero,
                      leading: NameAvatar(
                        name: one.name,
                        picture: one.picture,
                        size: 36,
                      ),
                      title: EmojiText(
                        one.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Namen kann jeder frei wählen, die Kennung nicht.
                      subtitle: Text(
                        one.userId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () =>
                          Navigator.pop(context, (one.userId, one.name)),
                    ),
                  if (people.isEmpty && !typed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'Niemand aus deinen Direktchats passt. Du kannst auch '
                        'die vollständige Matrix-ID eintippen.',
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
      ],
    );
  }
}
