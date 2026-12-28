import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emergency/emergency_line.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../forum/post_text.dart';
import '../helpers/helper_card.dart';
import '../location/location_card.dart';
import '../meeting/meeting_card.dart';
import '../payment/payment_card.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../together/together_card.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import '../video/video_files.dart';
import '../video/video_tile.dart';
import '../video/video_viewer.dart';
import '../voice/voice_widgets.dart';
import 'chat_providers.dart';
import 'format.dart';
import 'poll_card.dart';
import 'rich_text.dart';
import 'thread_line.dart';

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

/// Öffnet die Auswahl aller Emojis für eine Reaktion.
class PickReactionAction extends MessageAction {
  const PickReactionAction();
}

class SaveAction extends MessageAction {
  const SaveAction();
}

/// Sendet eine Nachricht noch einmal, die nicht hinausging.
class ResendAction extends MessageAction {
  const ResendAction();
}

/// Verwirft eine Nachricht, die nicht hinausging.
class DiscardAction extends MessageAction {
  const DiscardAction();
}

class CopyAction extends MessageAction {
  const CopyAction();
}

class EditAction extends MessageAction {
  const EditAction();
}

class DeleteAction extends MessageAction {
  const DeleteAction();
}

/// Heftet die Nachricht für alle an oder löst sie wieder.
class PinAction extends MessageAction {
  const PinAction();
}

/// Schickt den Inhalt in andere Chats.
class ForwardAction extends MessageAction {
  const ForwardAction();
}

/// Öffnet die Unterhaltung zu dieser Nachricht.
class OpenThreadAction extends MessageAction {
  const OpenThreadAction();
}

/// Stimmt in einer Umfrage ab. Die Auswahl ersetzt die vorige.
class VoteAction extends MessageAction {
  const VoteAction(this.answers);

  final List<String> answers;
}

/// Sagt zu einer Besprechung zu oder ab.
class AnswerMeetingAction extends MessageAction {
  const AnswerMeetingAction(this.answer);

  final MeetingAnswer answer;
}

/// Tritt dem Anruf zu einer Besprechung bei oder beginnt ihn.
class JoinMeetingAction extends MessageAction {
  const JoinMeetingAction();
}

class EndPollAction extends MessageAction {
  const EndPollAction();
}

/// Springt zur zitierten Nachricht.
class ShowQuotedAction extends MessageAction {
  const ShowQuotedAction();
}

/// Zeigt, wie sich eine Zahlungsanfrage bezahlen lässt.
class PayAction extends MessageAction {
  const PayAction();
}

/// Das Geld zu einer eigenen Anfrage ist angekommen.
class ConfirmPaymentAction extends MessageAction {
  const ConfirmPaymentAction();
}

class OpenLedgerAction extends MessageAction {
  const OpenLedgerAction();
}

/// Ein Eintrag, den der Bereich eines Plugins beisteuert.
class AreaMessageAction extends MessageAction {
  const AreaMessageAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.run,
  });

  final String id;
  final String label;
  final IconData icon;
  final Future<void> Function(BuildContext context) run;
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
    required this.frame,
    required this.showSender,
    required this.showAvatar,
    required this.joinsPrevious,
    required this.joinsNext,
    required this.pinned,
    required this.nameOf,
    required this.onAction,
    this.inThread = false,
    this.canForward = true,
    this.buildCard,
    this.areaActions,
  });

  /// Was der Bereich eines Plugins im Menü anbietet.
  final List<AreaMessageAction> Function()? areaActions;

  /// Wie die Karte eines Plugins aussieht. `null`: ihr Text.
  final bool canForward;
  final Widget? Function()? buildCard;

  /// Kennung des Chats oder der Unterhaltung.
  final String roomId;
  final MessageInfo message;

  /// Der Baustein für die äußere Form (Sprechblase, flache Zeile ...).
  final UiModule<MessageFrameData> frame;

  /// Name des Absenders über der Blase (in Gruppen, am Anfang eines Blocks).
  final bool showSender;

  /// Platz für das Profilbild links (in Gruppen).
  final bool showAvatar;

  /// Gehört zum selben Block wie die Nachricht davor bzw. danach.
  final bool joinsPrevious;
  final bool joinsNext;
  final bool pinned;

  /// Steht in einer Unterhaltung. Dort beginnt keine neue.
  final bool inThread;

  /// Anzeigename zu einer Matrix-ID, „Du“ für das eigene Konto.
  final String Function(String userId) nameOf;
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

  bool get _canForward =>
      widget.canForward &&
      switch (message.kind) {
        MessageKind.text ||
        MessageKind.image ||
        MessageKind.video ||
        MessageKind.sticker ||
        MessageKind.file ||
        MessageKind.location ||
        MessageKind.voice => true,
        _ => false,
      };

  /// Was mit einer eigenen Nachricht geht, die noch nicht draußen ist.
  Future<void> _openUnsentMenu(Offset position) async {
    final action = await showMenu<MessageAction>(
      context: context,
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
      position: menuPosition(context, position),
      items: [
        if (message.sendState == SendState.failed)
          const PopupMenuItem(
            key: Key('action-resend'),
            value: ResendAction(),
            child: MenuLine(Icons.refresh, 'Noch einmal senden'),
          ),
        if (message.kind == MessageKind.text && message.body.isNotEmpty)
          const PopupMenuItem(
            key: Key('action-copy'),
            value: CopyAction(),
            child: MenuLine(Icons.copy_outlined, 'Text kopieren'),
          ),
        const PopupMenuItem(
          key: Key('action-discard'),
          value: DiscardAction(),
          child: MenuLine(Icons.delete_outline, 'Nicht senden'),
        ),
      ],
    );
    if (action != null) widget.onAction(action);
  }

  Future<void> _openMenu(Offset position) async {
    if (message.isOwn && message.sendState != SendState.sent) {
      return _openUnsentMenu(position);
    }
    if (!_canAct) return;
    final action = await showMenu<MessageAction>(
      context: context,
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
      position: menuPosition(context, position),
      items: [
        const _ReactionRow(),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          key: Key('action-reply'),
          value: ReplyAction(),
          child: MenuLine(Icons.reply, 'Antworten'),
        ),
        if (!widget.inThread)
          const PopupMenuItem(
            key: Key('action-thread'),
            value: OpenThreadAction(),
            child: MenuLine(Icons.forum_outlined, 'In Unterhaltung antworten'),
          ),
        if (message.kind == MessageKind.text && message.body.isNotEmpty)
          const PopupMenuItem(
            key: Key('action-copy'),
            value: CopyAction(),
            child: MenuLine(Icons.copy_outlined, 'Text kopieren'),
          ),
        if (message.kind == MessageKind.text && message.body.isNotEmpty)
          for (final action
              in widget.areaActions?.call() ?? const <AreaMessageAction>[])
            PopupMenuItem(
              key: Key('action-area-${action.id}'),
              value: action,
              child: MenuLine(action.icon, action.label),
            ),
        if (_canForward)
          const PopupMenuItem(
            key: Key('action-forward'),
            value: ForwardAction(),
            child: MenuLine(Icons.forward_outlined, 'Weiterleiten'),
          ),
        PopupMenuItem(
          key: const Key('action-pin'),
          value: const PinAction(),
          child: MenuLine(
            Icons.push_pin_outlined,
            widget.pinned ? 'Lösen' : 'Anheften',
          ),
        ),
        if (message.attachment != null)
          const PopupMenuItem(
            key: Key('action-save'),
            value: SaveAction(),
            child: MenuLine(Icons.download_outlined, 'Speichern'),
          ),
        if (message.isOwn && message.kind == MessageKind.text)
          const PopupMenuItem(
            key: Key('action-edit'),
            value: EditAction(),
            child: MenuLine(Icons.edit_outlined, 'Bearbeiten'),
          ),
        if (message.isOwn)
          const PopupMenuItem(
            key: Key('action-delete'),
            value: DeleteAction(),
            child: MenuLine(Icons.delete_outline, 'Löschen'),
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
    final sticker = message.kind == MessageKind.sticker;
    final isImage =
        (message.kind == MessageKind.image ||
            message.kind == MessageKind.video ||
            message.kind == MessageKind.post ||
            sticker) &&
        message.attachment != null;

    Widget content({
      required Color foreground,
      required EdgeInsets padding,
      Widget? header,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isImage)
          SpoilerCover(
            hidden: message.post?.spoiler ?? false,
            child: MessageImage(
              roomId: widget.roomId,
              message: message,
              onOpen: sticker
                  ? null
                  : () => widget.onAction(const OpenImageAction()),
            ),
          ),
        Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ?header,
              if (message.replyTo case final reply?)
                GestureDetector(
                  onTap: () => widget.onAction(const ShowQuotedAction()),
                  child: _Quote(reply: reply, foreground: foreground, own: own),
                ),
              if (message.kind == MessageKind.file &&
                  message.attachment != null)
                FilePart(
                  message: message,
                  foreground: foreground,
                  onSave: _canAct
                      ? () => widget.onAction(const SaveAction())
                      : null,
                ),
              if (message.kind == MessageKind.voice &&
                  message.attachment != null)
                VoicePart(
                  roomId: widget.roomId,
                  message: message,
                  foreground: foreground,
                ),
              if (message.payment != null)
                PaymentPart(
                  roomId: widget.roomId,
                  message: message,
                  foreground: foreground,
                  onPay: () => widget.onAction(const PayAction()),
                  onConfirm: () =>
                      widget.onAction(const ConfirmPaymentAction()),
                  onLedger: () => widget.onAction(const OpenLedgerAction()),
                ),
              if (message.meeting != null)
                MeetingPart(
                  message: message,
                  foreground: foreground,
                  names: _names,
                  onAnswer: (answer) =>
                      widget.onAction(AnswerMeetingAction(answer)),
                  onJoin: () => widget.onAction(const JoinMeetingAction()),
                ),
              if (message.place != null)
                LocationPart(message: message, foreground: foreground),
              if (message.helpers != null)
                HelperPart(
                  message: message,
                  foreground: foreground,
                  nameOf: widget.nameOf,
                  onToggle: _canAct
                      ? (key) => widget.onAction(ReactAction(key))
                      : null,
                ),
              if (message.together != null)
                TogetherPart(
                  roomId: widget.roomId,
                  message: message,
                  nameOf: widget.nameOf,
                ),
              if (message.post case final post?)
                PostText(
                  post: post,
                  formatted: message.formatted,
                  foreground: foreground,
                ),
              if (message.card != null)
                widget.buildCard?.call() ??
                    _Body(
                      message: message,
                      foreground: foreground,
                      pinned: widget.pinned,
                    ),
              if (message.poll != null)
                PollPart(
                  roomId: widget.roomId,
                  message: message,
                  foreground: foreground,
                  nameOf: widget.nameOf,
                  onVote: (answers) => widget.onAction(VoteAction(answers)),
                  onEnd: () => widget.onAction(const EndPollAction()),
                ),
              if (message.card == null)
                _Body(
                  message: message,
                  foreground: foreground,
                  pinned: widget.pinned,
                ),
            ],
          ),
        ),
      ],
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

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: _withReaders(
        context,
        widget.frame.build(
          context,
          MessageFrameData(
            id: message.id,
            own: own,
            senderName: message.senderName ?? message.sender,
            senderPicture: message.senderPicture,
            showSender: widget.showSender,
            showAvatar: widget.showAvatar,
            joinsPrevious: widget.joinsPrevious,
            joinsNext: widget.joinsNext,
            content: content,
            // Karten zum Mitmachen haben einen eigenen Rahmen.
            bare: sticker || message.together != null,
            actions: actions,
            onMenu: _openMenu,
            reactions: [
              if (!widget.inThread && message.threadReplies > 0)
                ThreadChip(
                  key: Key('thread-${message.id}'),
                  replies: message.threadReplies,
                  onOpen: () => widget.onAction(const OpenThreadAction()),
                ),
              for (final reaction in message.reactions)
                if (!_inCard(reaction.key))
                  _ReactionChip(
                    key: Key('reaction-${message.id}-${reaction.key}'),
                    reaction: reaction,
                    who: _names(reaction.senders),
                    onTap: _canAct
                        ? () => widget.onAction(ReactAction(reaction.key))
                        : null,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  /// Zu- und Absagen und Einträge zum Helfen stehen schon in der Karte.
  bool _inCard(String reaction) =>
      message.meeting != null && MeetingAnswer.keys.contains(reaction) ||
      (message.helpers?.tasks.any((t) => t.key == reaction) ?? false);

  String _names(List<String> userIds) {
    final names = userIds.map(widget.nameOf).toList();
    if (names.length < 2) return names.join();
    return '${names.take(names.length - 1).join(', ')} und ${names.last}';
  }

  /// Zeigt rechts unter der Nachricht, wer bis hierher gelesen hat.
  Widget _withReaders(BuildContext context, Widget child) {
    final readers = message.readBy;
    if (readers.isEmpty) return child;
    const shown = 5;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        Align(
          alignment: Alignment.centerRight,
          child: Tooltip(
            message: 'Gelesen von ${_names(readers)}',
            child: Padding(
              key: Key('read-${message.id}'),
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final reader in readers.take(shown))
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: NameAvatar(name: widget.nameOf(reader), size: 15),
                    ),
                  if (readers.length > shown)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '+${readers.length - shown}',
                        style: TextStyle(
                          color: context.skin.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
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
              child: EmojiText(emoji, style: const TextStyle(fontSize: 22)),
            ),
          ),
        IconButton(
          key: const Key('more-reactions'),
          tooltip: 'Mehr Emojis',
          onPressed: () =>
              Navigator.pop<MessageAction>(context, const PickReactionAction()),
          icon: const Icon(Icons.add_reaction_outlined),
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
          EmojiText(
            reply.senderName ?? reply.sender,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: bar,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          EmojiText(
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
  const _Body({
    required this.message,
    required this.foreground,
    required this.pinned,
  });

  final MessageInfo message;
  final Color foreground;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final attachment = message.attachment;
    final (String text, bool muted) = switch (message.kind) {
      MessageKind.text => (message.body, false),
      // Bei Anhängen steht im Text nur dann etwas Eigenes, wenn es eine
      // Bildunterschrift gibt.
      MessageKind.image ||
      MessageKind.video ||
      MessageKind.file ||
      MessageKind.voice => (
        attachment == null || message.body == attachment.name
            ? ''
            : message.body,
        false,
      ),
      // Die Angaben stehen in der Karte.
      MessageKind.sticker ||
      MessageKind.payment ||
      MessageKind.poll ||
      MessageKind.meeting ||
      MessageKind.helpers ||
      MessageKind.together ||
      MessageKind.location ||
      MessageKind.post => ('', false),
      MessageKind.card => (message.body, false),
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
    final urgency = message.emergency?.urgency ?? Urgency.text;
    final note = emergencyNote(message.emergency, own: message.isOwn);
    final status = switch (message.sendState) {
      SendState.sending => note == null ? 'wird gesendet' : null,
      SendState.failed => 'nicht gesendet',
      SendState.sent => null,
    };
    final time = Text(
      [
        clock(message.timestampMs),
        if (message.edited) 'bearbeitet',
        ?note,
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
    final meta = !pinned
        ? time
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.push_pin,
                key: Key('pin-${message.id}'),
                size: 11,
                color: foreground.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 3),
              time,
            ],
          );
    if (text.isEmpty) return meta;
    // Ein paar Emojis allein stehen groß da.
    final only = message.kind == MessageKind.text ? emojiOnlyCount(text) : 0;
    final large = only > 0 && only <= 5;
    final style = TextStyle(
      color: foreground,
      fontSize: large ? 36 : 15,
      height: large ? 1.15 : 1.3,
      fontStyle: muted ? FontStyle.italic : null,
    );
    final formatted = message.formatted;
    final rich = formatted == null || large || message.kind != MessageKind.text
        ? [
            if (!muted && hasLink(text)) RichBlock([RichRun(text)]),
          ]
        : parseRich(formatted);
    // Text und Uhrzeit teilen sich die letzte Zeile, wenn Platz ist.
    final body = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 10,
      runSpacing: 2,
      children: [
        if (rich.isEmpty)
          EmojiText(text, style: style)
        else
          RichBody(blocks: rich, style: style),
        meta,
      ],
    );
    if (urgency == Urgency.text) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        UrgencyLabel(
          urgency: urgency,
          foreground: foreground,
          own: message.isOwn,
        ),
        body,
      ],
    );
  }
}

class FilePart extends StatelessWidget {
  const FilePart({
    super.key,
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

/// Ein Bild oder das Vorschaubild eines Videos.
class MessageImage extends ConsumerWidget {
  const MessageImage({
    super.key,
    required this.roomId,
    required this.message,
    required this.onOpen,
    this.maxWidth = 340,
    this.maxHeight = 360,
  });

  final String roomId;
  final MessageInfo message;
  final VoidCallback? onOpen;
  final double maxWidth;
  final double maxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final attachment = message.attachment!;
    final sticker = message.kind == MessageKind.sticker;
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

    if (isVideo(message)) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: AspectRatio(
          aspectRatio: ratio,
          child: VideoTile(
            id: message.id,
            attachment: attachment,
            // Viele Clients senden kein Vorschaubild mit.
            preview: bytes?.value,
            onOpen: eventId == null ? null : onOpen,
          ),
        ),
      );
    }

    Widget placeholder(Widget child) => ColoredBox(
      color: sticker ? Colors.transparent : skin.surfaceRaised,
      child: Center(child: child),
    );

    return ConstrainedBox(
      constraints: sticker
          ? const BoxConstraints(maxWidth: 180, maxHeight: 180)
          : BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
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
              fit: sticker ? BoxFit.contain : BoxFit.cover,
              gaplessPlayback: true,
              // Im Verlauf genügt die angezeigte Größe; spart Speicher.
              cacheWidth: (maxWidth * 2).round(),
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
  const _ReactionChip({
    super.key,
    required this.reaction,
    required this.who,
    required this.onTap,
  });

  final ReactionInfo reaction;

  /// Namen derer, die so reagiert haben.
  final String who;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final mine = reaction.mine;
    final chip = Material(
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
              EmojiText(reaction.key, style: const TextStyle(fontSize: 14)),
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
    return who.isEmpty ? chip : Tooltip(message: who, child: chip);
  }
}

/// Ein Bild oder Video groß, je nachdem, was die Nachricht trägt.
Widget attachmentViewer({
  required String roomId,
  required MessageInfo message,
  required VoidCallback onSave,
}) => isVideo(message)
    ? VideoViewer(roomId: roomId, message: message, onSave: onSave)
    : ImageViewer(roomId: roomId, message: message, onSave: onSave);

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
