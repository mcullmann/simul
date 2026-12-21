import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'chat_providers.dart';
import 'format.dart';

/// Reaktionen zur schnellen Auswahl.
const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// Was der Nutzer mit einer Nachricht tun will.
sealed class MessageAction {
  const MessageAction();
}

class ReplyAction extends MessageAction {
  const ReplyAction();
}

class ReactAction extends MessageAction {
  const ReactAction(this.key);

  final String key;
}

class SaveAction extends MessageAction {
  const SaveAction();
}

class CopyAction extends MessageAction {
  const CopyAction();
}

class OpenImageAction extends MessageAction {
  const OpenImageAction();
}

/// Eine Zeile im Verlauf: Sprechblase mit Zitat, Anhang und Reaktionen.
class MessageView extends StatefulWidget {
  const MessageView({
    super.key,
    required this.roomId,
    required this.message,
    required this.showSender,
    required this.showAvatar,
    required this.joinsPrevious,
    required this.joinsNext,
    required this.onAction,
  });

  final String roomId;
  final MessageInfo message;

  /// Name des Absenders über der Blase (in Gruppen, am Anfang eines Blocks).
  final bool showSender;

  /// Platz für das Profilbild links (in Gruppen).
  final bool showAvatar;

  /// Gehört zum selben Block wie die Nachricht davor bzw. danach.
  final bool joinsPrevious;
  final bool joinsNext;
  final void Function(MessageAction action) onAction;

  @override
  State<MessageView> createState() => _MessageViewState();
}

class _MessageViewState extends State<MessageView> {
  bool _hover = false;

  MessageInfo get message => widget.message;

  bool get _canAct =>
      message.eventId != null &&
      message.kind != MessageKind.redacted &&
      message.kind != MessageKind.undecryptable;

  Future<void> _openMenu(Offset position) async {
    if (!_canAct) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<MessageAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const _ReactionRow(),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          key: Key('action-reply'),
          value: ReplyAction(),
          child: _MenuLine(Icons.reply, 'Antworten'),
        ),
        if (message.kind == MessageKind.text && message.body.isNotEmpty)
          const PopupMenuItem(
            key: Key('action-copy'),
            value: CopyAction(),
            child: _MenuLine(Icons.copy_outlined, 'Text kopieren'),
          ),
        if (message.attachment != null)
          const PopupMenuItem(
            key: Key('action-save'),
            value: SaveAction(),
            child: _MenuLine(Icons.download_outlined, 'Speichern'),
          ),
      ],
    );
    if (action != null) widget.onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;

    if (message.kind == MessageKind.dayDivider) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 12 * skin.gap),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: skin.surfaceRaised,
              borderRadius: BorderRadius.circular(skin.controlRadius),
            ),
            child: Text(
              dayLabel(message.timestampMs),
              style: TextStyle(color: skin.textMuted, fontSize: 12),
            ),
          ),
        ),
      );
    }

    final own = message.isOwn;
    final background = own ? skin.bubbleOwn : skin.bubbleOther;
    final foreground = own ? skin.onBubbleOwn : skin.onBubbleOther;
    final big = Radius.circular(skin.bubbleRadius);
    final small = Radius.circular(skin.bubbleRadius.clamp(0, 6));
    final radius = BorderRadius.only(
      topLeft: !own && widget.joinsPrevious ? small : big,
      bottomLeft: !own && widget.joinsNext ? small : big,
      topRight: own && widget.joinsPrevious ? small : big,
      bottomRight: own && widget.joinsNext ? small : big,
    );
    final isImage =
        message.kind == MessageKind.image && message.attachment != null;

    final bubble = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) => _openMenu(d.globalPosition),
      onSecondaryTapUp: (d) => _openMenu(d.globalPosition),
      child: Container(
        key: Key('bubble-${message.id}'),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: background, borderRadius: radius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isImage)
              _ImagePart(
                roomId: widget.roomId,
                message: message,
                onOpen: () => widget.onAction(const OpenImageAction()),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(12, 8 * skin.gap, 12, 7 * skin.gap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.showSender)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        message.senderName ?? message.sender,
                        style: TextStyle(
                          color: own ? foreground : skin.accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (message.replyTo case final reply?)
                    _Quote(reply: reply, foreground: foreground, own: own),
                  if (message.kind == MessageKind.file &&
                      message.attachment != null)
                    _FilePart(
                      message: message,
                      foreground: foreground,
                      onSave: _canAct
                          ? () => widget.onAction(const SaveAction())
                          : null,
                    ),
                  _Body(message: message, foreground: foreground),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final actions = AnimatedOpacity(
      opacity: _hover && _canAct ? 1 : 0,
      duration: const Duration(milliseconds: 100),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HoverButton(
            icon: Icons.add_reaction_outlined,
            tooltip: 'Reagieren',
            onTap: _openMenu,
          ),
          _HoverButton(
            icon: Icons.reply,
            tooltip: 'Antworten',
            onTap: (_) => widget.onAction(const ReplyAction()),
          ),
        ],
      ),
    );

    final reactions = message.reactions.isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(top: 4, left: widget.showAvatar ? 36 : 0),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: own ? WrapAlignment.end : WrapAlignment.start,
              children: [
                for (final reaction in message.reactions)
                  _ReactionChip(
                    key: Key('reaction-${message.id}-${reaction.key}'),
                    reaction: reaction,
                    onTap: _canAct
                        ? () => widget.onAction(ReactAction(reaction.key))
                        : null,
                  ),
              ],
            ),
          );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        padding: EdgeInsets.only(
          top: (widget.joinsPrevious ? 2 : 8) * skin.gap,
        ),
        child: Column(
          crossAxisAlignment: own
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: own
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (widget.showAvatar)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: widget.joinsNext
                        ? const SizedBox(width: 28)
                        : NameAvatar(
                            name: message.senderName ?? message.sender,
                            size: 28,
                          ),
                  ),
                if (own) actions,
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: bubble,
                  ),
                ),
                if (!own) actions,
              ],
            ),
            ?reactions,
          ],
        ),
      ),
    );
  }
}

class _MenuLine extends StatelessWidget {
  const _MenuLine(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
  );
}

/// Menüzeile mit den schnellen Reaktionen.
class _ReactionRow extends PopupMenuEntry<MessageAction> {
  const _ReactionRow();

  @override
  double get height => 48;

  @override
  bool represents(MessageAction? value) => false;

  @override
  State<_ReactionRow> createState() => _ReactionRowState();
}

class _ReactionRowState extends State<_ReactionRow> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final emoji in quickReactions)
          InkWell(
            key: Key('quick-$emoji'),
            borderRadius: BorderRadius.circular(20),
            onTap: () =>
                Navigator.pop<MessageAction>(context, ReactAction(emoji)),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(emoji, style: const TextStyle(fontSize: 22)),
            ),
          ),
      ],
    ),
  );
}

class _HoverButton extends StatelessWidget {
  const _HoverButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final void Function(Offset position) onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        radius: 16,
        onTapUp: (d) => onTap(d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 18, color: skin.textMuted),
        ),
      ),
    );
  }
}

class _Quote extends StatelessWidget {
  const _Quote({
    required this.reply,
    required this.foreground,
    required this.own,
  });

  final ReplyInfo reply;
  final Color foreground;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final bar = own ? foreground : skin.accent;
    return Container(
      key: const Key('quote'),
      margin: const EdgeInsets.only(bottom: 6, top: 2),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: bar, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reply.senderName ?? reply.sender,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: bar,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            reply.body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground.withValues(alpha: 0.8),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.message, required this.foreground});

  final MessageInfo message;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final attachment = message.attachment;
    final (String text, bool muted) = switch (message.kind) {
      MessageKind.text => (message.body, false),
      // Bei Anhängen steht im Text nur dann etwas Eigenes, wenn es eine
      // Bildunterschrift gibt.
      MessageKind.image || MessageKind.file => (
        attachment == null || message.body == attachment.name
            ? ''
            : message.body,
        false,
      ),
      MessageKind.unsupported => (
        '${message.body} (wird noch nicht angezeigt)',
        true,
      ),
      MessageKind.undecryptable => (
        'Nachricht kann noch nicht entschlüsselt werden',
        true,
      ),
      MessageKind.redacted => ('Nachricht gelöscht', true),
      MessageKind.notice => (message.body, true),
      MessageKind.dayDivider => ('', true),
    };
    final status = switch (message.sendState) {
      SendState.sending => 'wird gesendet',
      SendState.failed => 'nicht gesendet',
      SendState.sent => null,
    };
    final meta = Text(
      [
        clock(message.timestampMs),
        if (message.edited) 'bearbeitet',
        ?status,
      ].join(' · '),
      style: TextStyle(
        fontSize: 11,
        color: message.sendState == SendState.failed
            ? (message.isOwn ? foreground : skin.danger)
            : foreground.withValues(alpha: 0.65),
        fontWeight: message.sendState == SendState.failed
            ? FontWeight.w700
            : null,
      ),
    );
    if (text.isEmpty) return meta;
    // Text und Uhrzeit teilen sich die letzte Zeile, wenn Platz ist.
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 10,
      runSpacing: 2,
      children: [
        Text(
          text,
          style: TextStyle(
            color: foreground,
            fontSize: 15,
            height: 1.3,
            fontStyle: muted ? FontStyle.italic : null,
          ),
        ),
        meta,
      ],
    );
  }
}

class _FilePart extends StatelessWidget {
  const _FilePart({
    required this.message,
    required this.foreground,
    required this.onSave,
  });

  final MessageInfo message;
  final Color foreground;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final attachment = message.attachment!;
    final size = fileSize(attachment.size);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: foreground.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.insert_drive_file_outlined, color: foreground),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (size.isNotEmpty)
                  Text(
                    size,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: Key('save-${message.id}'),
            tooltip: 'Speichern',
            color: foreground,
            onPressed: onSave,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
    );
  }
}

class _ImagePart extends ConsumerWidget {
  const _ImagePart({
    required this.roomId,
    required this.message,
    required this.onOpen,
  });

  final String roomId;
  final MessageInfo message;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final attachment = message.attachment!;
    final w = (attachment.width ?? 0) > 0 ? attachment.width!.toDouble() : 4.0;
    final h = (attachment.height ?? 0) > 0
        ? attachment.height!.toDouble()
        : 3.0;
    // Sehr schmale oder sehr hohe Bilder bleiben im Verlauf handlich.
    final ratio = (w / h).clamp(0.6, 2.4);
    final eventId = message.eventId;
    final AsyncValue<Uint8List>? bytes = eventId == null
        ? null
        : ref.watch(
            attachmentProvider((
              roomId: roomId,
              eventId: eventId,
              preview: true,
            )),
          );

    Widget placeholder(Widget child) => ColoredBox(
      color: skin.surfaceRaised,
      child: Center(child: child),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340, maxHeight: 360),
      child: AspectRatio(
        aspectRatio: ratio,
        child: switch (bytes) {
          null => placeholder(
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          AsyncData(:final value) => GestureDetector(
            key: Key('image-${message.id}'),
            onTap: onOpen,
            child: Image.memory(
              value,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              // Im Verlauf genügt die angezeigte Größe; spart Speicher.
              cacheWidth: 680,
              semanticLabel: attachment.name,
              errorBuilder: (_, _, _) => placeholder(
                Icon(Icons.broken_image_outlined, color: skin.textMuted),
              ),
            ),
          ),
          AsyncError() => placeholder(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image_outlined, color: skin.textMuted),
                const SizedBox(height: 4),
                Text(
                  'Bild lässt sich nicht laden',
                  style: TextStyle(color: skin.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          _ => placeholder(
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        },
      ),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({super.key, required this.reaction, required this.onTap});

  final ReactionInfo reaction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final mine = reaction.mine;
    return Material(
      color: mine ? skin.accent.withValues(alpha: 0.16) : skin.surfaceRaised,
      shape: StadiumBorder(
        side: BorderSide(color: mine ? skin.accent : Colors.transparent),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(reaction.key, style: const TextStyle(fontSize: 14)),
              const SizedBox(width: 4),
              Text(
                '${reaction.count}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: mine ? skin.accent : skin.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bild in voller Größe, zum Zoomen und Speichern.
class ImageViewer extends ConsumerWidget {
  const ImageViewer({
    super.key,
    required this.roomId,
    required this.message,
    required this.onSave,
  });

  final String roomId;
  final MessageInfo message;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(
      attachmentProvider((
        roomId: roomId,
        eventId: message.eventId!,
        preview: false,
      )),
    );
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: bytes.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
              error: (_, _) => const Center(
                child: Text(
                  'Bild lässt sich nicht laden',
                  style: TextStyle(color: Colors.white),
                ),
              ),
              data: (value) => InteractiveViewer(
                maxScale: 6,
                child: Center(
                  child: Image.memory(value, key: const Key('viewer-image')),
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Speichern',
                    color: Colors.white,
                    onPressed: onSave,
                    icon: const Icon(Icons.download_outlined),
                  ),
                  IconButton(
                    key: const Key('viewer-close'),
                    tooltip: 'Schließen',
                    color: Colors.white,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
