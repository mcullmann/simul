import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../voice/waveform.dart';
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
              if (data.recording case final recording?)
                Expanded(
                  child: _Recording(
                    recording: recording,
                    radius: skin.bubbleRadius,
                    fill: skin.surfaceRaised,
                  ),
                )
              else ...[
                _AttachButton(data: data),
                Expanded(
                  child: _Field(data: data, radius: skin.bubbleRadius),
                ),
              ],
              const SizedBox(width: 4),
              _MainButton(
                data: data,
                builder: (key, tooltip, record, onPressed) => IconButton.filled(
                  key: key,
                  tooltip: tooltip,
                  icon: Icon(record ? Icons.mic_none : Icons.arrow_upward),
                  onPressed: onPressed,
                ),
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
                if (data.recording case final recording?)
                  Expanded(
                    child: _Recording(
                      recording: recording,
                      radius: skin.controlRadius,
                      fill: skin.background,
                    ),
                  )
                else ...[
                  _AttachButton(data: data),
                  Expanded(
                    child: _Field(
                      data: data,
                      radius: skin.controlRadius,
                      fill: skin.background,
                    ),
                  ),
                ],
                _MainButton(
                  data: data,
                  builder: (key, tooltip, record, onPressed) => IconButton(
                    key: key,
                    tooltip: tooltip,
                    icon: Icon(
                      record ? Icons.mic_none : Icons.send_rounded,
                      color: skin.accent,
                    ),
                    onPressed: onPressed,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Der Knopf rechts: Mikrofon bei leerem Feld, sonst Senden.
class _MainButton extends StatelessWidget {
  const _MainButton({required this.data, required this.builder});

  final ComposerData data;
  final Widget Function(
    Key key,
    String tooltip,
    bool record,
    VoidCallback? onPressed,
  )
  builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data.controller,
    builder: (context, _) {
      final recording = data.recording;
      final record =
          recording == null &&
          data.onRecord != null &&
          data.controller.text.trim().isEmpty;
      return record
          ? builder(
              const Key('record-button'),
              'Sprachnachricht aufnehmen',
              true,
              data.onRecord,
            )
          : builder(
              const Key('send-button'),
              'Senden',
              false,
              recording?.sending ?? false ? null : data.onSend,
            );
    },
  );
}

/// Steht während einer Aufnahme an der Stelle des Textfelds.
class _Recording extends StatelessWidget {
  const _Recording({
    required this.recording,
    required this.radius,
    required this.fill,
  });

  final RecordingView recording;
  final double radius;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('recording-cancel'),
            tooltip: 'Aufnahme verwerfen',
            onPressed: recording.sending ? null : recording.onCancel,
            icon: Icon(Icons.delete_outline, color: skin.textMuted),
          ),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: skin.danger,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            recording.elapsed,
            key: const Key('recording-time'),
            style: TextStyle(
              color: skin.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 28,
              child: Waveform(
                levels: recording.levels,
                color: skin.accent,
                alignEnd: true,
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
      ),
    );
  }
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
          suffixIcon: IconButton(
            key: const Key('emoji-button'),
            tooltip: 'Emoji einfügen',
            onPressed: data.onEmoji,
            icon: Icon(
              Icons.emoji_emotions_outlined,
              color: context.skin.textMuted,
            ),
          ),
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
                EmojiText(
                  reply.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                EmojiText(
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
