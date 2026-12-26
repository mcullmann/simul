import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/text_format.dart';
import '../emoji/emoji_text.dart';
import '../skin/bevel.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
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
          if (data.formatting && data.recording == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(44, 0, 44, 2),
              child: _FormatBar(data: data),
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
            if (data.formatting && data.recording == null)
              _FormatBar(data: data),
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
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    key: const Key('attach-button'),
    tooltip: 'Datei, Umfrage und mehr',
    icon: Icon(Icons.add_circle_outline, color: context.skin.textMuted),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        key: const Key('attach-file'),
        value: data.onAttach,
        child: const MenuLine(Icons.attach_file, 'Datei oder Bild'),
      ),
      if (data.onGallery != null)
        PopupMenuItem(
          key: const Key('attach-gallery'),
          value: data.onGallery,
          child: const MenuLine(
            Icons.photo_library_outlined,
            'Fotos und Videos',
          ),
        ),
      if (data.onCamera != null)
        PopupMenuItem(
          key: const Key('attach-camera'),
          value: data.onCamera,
          child: const MenuLine(Icons.photo_camera_outlined, 'Foto aufnehmen'),
        ),
      if (data.onGif != null)
        PopupMenuItem(
          key: const Key('attach-gif'),
          value: data.onGif,
          child: const MenuLine(Icons.gif_box_outlined, 'GIF oder Sticker'),
        ),
      if (data.onLocation != null)
        PopupMenuItem(
          key: const Key('attach-location'),
          value: data.onLocation,
          child: const MenuLine(Icons.location_on_outlined, 'Standort'),
        ),
      if (data.onPoll != null)
        PopupMenuItem(
          key: const Key('attach-poll'),
          value: data.onPoll,
          child: const MenuLine(Icons.poll_outlined, 'Umfrage'),
        ),
      if (data.onMeeting != null)
        PopupMenuItem(
          key: const Key('attach-meeting'),
          value: data.onMeeting,
          child: const MenuLine(Icons.event_outlined, 'Besprechung'),
        ),
      if (data.onHelpers != null)
        PopupMenuItem(
          key: const Key('attach-helpers'),
          value: data.onHelpers,
          child: const MenuLine(
            Icons.volunteer_activism_outlined,
            'Helferliste',
          ),
        ),
      if (data.onTogether != null)
        PopupMenuItem(
          key: const Key('attach-together'),
          value: data.onTogether,
          child: const MenuLine(Icons.extension_outlined, 'Miteinander'),
        ),
      if (data.onSendLater != null)
        PopupMenuItem(
          key: const Key('attach-later'),
          value: data.onSendLater,
          child: const MenuLine(
            Icons.schedule_send_outlined,
            'Text später senden',
          ),
        ),
    ],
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
    final skin = context.skin;
    final border = skin.bevel
        ? BevelInputBorder(skin.surfaceRaised)
        : OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide.none,
          );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): data.onEnter,
        // Auf dem Mac liegen Kurzbefehle auf der Befehlstaste.
        for (final (key, format) in const [
          (LogicalKeyboardKey.keyB, TextFormat.bold),
          (LogicalKeyboardKey.keyI, TextFormat.italic),
        ]) ...{
          SingleActivator(key, control: true): () => data.onFormat(format),
          SingleActivator(key, meta: true): () => data.onFormat(format),
        },
        if (data.reply != null)
          const SingleActivator(LogicalKeyboardKey.escape): data.onCancelReply,
      },
      child: Actions(
        actions: {
          PasteTextIntent: CallbackAction<PasteTextIntent>(
            onInvoke: (_) => unawaited(_paste()),
          ),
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
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('format-button'),
                  tooltip: 'Formatieren',
                  onPressed: data.onToggleFormatting,
                  icon: Icon(
                    Icons.text_format,
                    color: data.formatting
                        ? context.skin.accent
                        : context.skin.textMuted,
                  ),
                ),
                IconButton(
                  key: const Key('emoji-button'),
                  tooltip: 'Emoji einfügen',
                  onPressed: data.onEmoji,
                  icon: Icon(
                    Icons.emoji_emotions_outlined,
                    color: context.skin.textMuted,
                  ),
                ),
              ],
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
      ),
    );
  }

  /// Dateien gehen als Anhang hinaus, Text landet wie gewohnt im Feld.
  Future<void> _paste() async {
    if (await data.onPasteFiles?.call() ?? false) return;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.isEmpty) return;
    final value = data.controller.value;
    final at = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    data.controller.value = value.replaced(at, text);
  }
}

/// Knöpfe für die Formatierung.
class _FormatBar extends StatelessWidget {
  const _FormatBar({required this.data});

  final ComposerData data;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Wrap(
      children: [
        for (final format in TextFormat.values)
          IconButton(
            key: Key('format-${format.name}'),
            tooltip: format.label,
            visualDensity: VisualDensity.compact,
            onPressed: () => data.onFormat(format),
            icon: Icon(format.icon, size: 20, color: context.skin.textMuted),
          ),
      ],
    ),
  );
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
