import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'parts.dart';

/// Schwebendes Eingabefeld mit runden Ecken und rundem Senden-Knopf.
Widget buildPillComposer(BuildContext context, ComposerData data) {
  final skin = context.skin;
  return SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (data.reply != null)
            _ReplyBar(
              data: data,
              margin: const EdgeInsets.fromLTRB(44, 0, 44, 6),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _AttachButton(data: data),
              Expanded(
                child: _Field(data: data, radius: skin.bubbleRadius),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                key: const Key('send-button'),
                tooltip: 'Senden',
                icon: const Icon(Icons.arrow_upward),
                onPressed: data.onSend,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Feste Leiste über die ganze Breite, vom Verlauf durch eine Linie getrennt.
Widget buildBarComposer(BuildContext context, ComposerData data) {
  final skin = context.skin;
  return DecoratedBox(
    decoration: BoxDecoration(
      color: skin.surface,
      border: Border(top: BorderSide(color: skin.divider)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (data.reply != null)
              _ReplyBar(
                data: data,
                margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _AttachButton(data: data),
                Expanded(
                  child: _Field(
                    data: data,
                    radius: skin.controlRadius,
                    fill: skin.background,
                  ),
                ),
                IconButton(
                  key: const Key('send-button'),
                  tooltip: 'Senden',
                  icon: Icon(Icons.send_rounded, color: skin.accent),
                  onPressed: data.onSend,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _AttachButton extends StatelessWidget {
  const _AttachButton({required this.data});

  final ComposerData data;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('attach-button'),
    tooltip: 'Datei oder Bild senden',
    onPressed: data.onAttach,
    icon: Icon(Icons.add_circle_outline, color: context.skin.textMuted),
  );
}

/// Das Textfeld. Eingabetaste sendet, Umschalt+Eingabe macht eine neue Zeile.
class _Field extends StatelessWidget {
  const _Field({required this.data, required this.radius, this.fill});

  final ComposerData data;
  final double radius;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide.none,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): data.onSend,
        if (data.reply != null)
          const SingleActivator(LogicalKeyboardKey.escape): data.onCancelReply,
      },
      child: TextField(
        key: const Key('message-input'),
        controller: data.controller,
        focusNode: data.focusNode,
        autofocus: true,
        minLines: 1,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'Nachricht',
          isDense: true,
          fillColor: fill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          border: border,
          enabledBorder: border,
          focusedBorder: border,
        ),
      ),
    );
  }
}

class _ReplyBar extends StatelessWidget {
  const _ReplyBar({required this.data, required this.margin});

  final ComposerData data;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final reply = data.reply!;
    return Container(
      key: const Key('reply-bar'),
      margin: margin,
      padding: const EdgeInsets.fromLTRB(10, 4, 0, 4),
      decoration: BoxDecoration(
        color: skin.surfaceRaised,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: skin.accent, width: 3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reply.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  reply.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('reply-cancel'),
            tooltip: 'Antwort verwerfen',
            visualDensity: VisualDensity.compact,
            onPressed: data.onCancelReply,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}
