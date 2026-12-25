import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../letter/write_letter.dart';
import '../watch/watch_dialog.dart';
import 'program.dart';
import 'together.dart';

/// Zeigt, was man in diesem Chat zusammen tun kann, und beginnt es.
Future<void> showTogetherSheet(BuildContext context, String roomId) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final start = await openSheet<Future<void> Function(BuildContext)>(
    context,
    _Sheet(roomId: roomId, container: container),
  );
  if (start != null && context.mounted) await start(context);
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.roomId, required this.container});

  final String roomId;
  final ProviderContainer container;

  Future<void> _start(BuildContext context, ChatProgram program) async {
    final card = await program.setUp(context);
    if (card == null || !context.mounted) return;
    await tryCore(context, () => postCard(container, roomId, program, card));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'Miteinander',
        style: TextStyle(
          color: context.skin.text,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      for (final program in chatPrograms)
        _Entry(
          id: program.id,
          icon: program.icon,
          name: program.name,
          tagline: program.tagline,
          onStart: (context) => _start(context, program),
        ),
      _Entry(
        id: 'schauen',
        icon: Icons.live_tv_outlined,
        name: 'Gemeinsam schauen oder hören',
        tagline: 'Film oder Musik, bei allen an derselben Stelle.',
        onStart: (context) => startWatching(context, roomId),
      ),
      _Entry(
        id: 'brief',
        icon: Icons.mail_outlined,
        name: 'Brief oder Zeitkapsel',
        tagline: 'Kommt erst in Tagen, Monaten oder Jahren an.',
        onStart: (context) => writeLetter(context, roomId),
      ),
    ],
  );
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.id,
    required this.icon,
    required this.name,
    required this.tagline,
    required this.onStart,
  });

  final String id;
  final IconData icon;
  final String name;
  final String tagline;
  final Future<void> Function(BuildContext context) onStart;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      color: Colors.transparent,
      child: ListTile(
        key: Key('together-$id'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon, color: skin.accent),
        title: Text(name, style: TextStyle(color: skin.text)),
        subtitle: Text(tagline, style: TextStyle(color: skin.textMuted)),
        onTap: () => Navigator.pop(context, onStart),
      ),
    );
  }
}
