import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';
import 'store.dart';
import 'ui.dart';

/// Eigenes mitnehmen oder entfernen, für die Einstellungen eines Bereichs.
class OwnData extends StatefulWidget {
  const OwnData({super.key, required this.store, this.asText, this.hint});

  final AreaStore store;

  /// Der Text zum Kopieren, falls die Karten allein ihn nicht hergeben.
  final String Function()? asText;

  /// Was dabei fehlt.
  final String? hint;

  @override
  State<OwnData> createState() => _OwnDataState();
}

class _OwnDataState extends State<OwnData> {
  bool _busy = false;

  AreaStore get _store => widget.store;

  List<PluginCard> get _own => [
    for (final card in _store.cards)
      if (card.isOwn) card,
  ]..sort((a, b) => a.at.compareTo(b.at));

  String _asText() => [
    for (final card in _own)
      if (card.text.isNotEmpty)
        '${showDay(card.at)}, ${showTime(card.at)}, '
            '${_store.board(card.roomId)?.name ?? ''}\n${card.text}',
  ].join('\n\n');

  Future<void> _remove() async {
    final own = _own;
    final sure = await confirm(
      context,
      title: 'Alles Eigene entfernen?',
      text:
          '${own.length} Einträge verschwinden für alle von den Tafeln. '
          'Gespräche bleiben. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    await attempt(context, () async {
      for (final card in own) {
        await _store.removeCard(card);
      }
    }, done: 'Entfernt');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final own = _own;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Heading('Deine Einträge'),
          Text(
            own.isEmpty
                ? 'Auf den Tafeln steht nichts von dir.'
                : '${own.length} auf den Tafeln'
                      '${_store.hasOlder ? ', soweit geladen' : ''}.',
            style: TextStyle(color: context.skin.textMuted),
          ),
          if (widget.hint case final hint?)
            Text(hint, style: TextStyle(color: context.skin.textMuted)),
          if (own.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('own-copy'),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: (widget.asText ?? _asText)()),
                    );
                    if (context.mounted) showNote(context, 'Kopiert');
                  },
                  child: const Text('Als Text kopieren'),
                ),
                TextButton(
                  key: const Key('own-remove'),
                  onPressed: _busy ? null : _remove,
                  child: const Text('Alle entfernen'),
                ),
              ],
            ),
          ],
        ],
      );
    },
  );
}
