import '../call/call_widgets.dart';

import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../payment/amount_dialog.dart';
import '../payment/ledger_dialog.dart';
import '../payment/pay_dialog.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import '../voice/voice_audio.dart';
import '../voice/voice_controller.dart';
import 'chat_providers.dart';
import 'dialogs.dart';
import 'format.dart';
import 'message_view.dart';

/// Verlauf eines Chats mit Eingabefeld.
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({
    super.key,
    required this.roomId,
    this.eventId,
    this.showBackButton = true,
  });

  final String roomId;

  /// Nachricht, zu der die Ansicht springt.
  final String? eventId;
  final bool showBackButton;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _input = EmojiTextController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  bool _loadingOlder = false;
  bool _reachedStart = false;
  int _lastCount = -1;
  int _uploads = 0;
  MessageInfo? _replyTo;

  /// Die eigene Nachricht, die gerade bearbeitet wird, und was vorher im
  /// Eingabefeld stand.
  MessageInfo? _editing;
  String _draft = '';

  /// Nachricht, an der der Verlauf festgemacht ist. Sonst steht er am Ende.
  String? _focused;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (widget.eventId case final id?) _jumpTo(id);
  }

  @override
  void didUpdateWidget(ChatPage old) {
    super.didUpdateWidget(old);
    final id = widget.eventId;
    if (id != null && id != old.eventId) _jumpTo(id);
  }

  /// So oft lädt ein Sprung ältere Nachrichten nach, bevor er aufgibt.
  static const _maxJumpLoads = 40;

  /// Zeigt die Nachricht [eventId] und lädt den Verlauf dafür so weit wie
  /// nötig nach.
  Future<void> _jumpTo(String eventId) async {
    final roomId = widget.roomId;
    bool loaded() =>
        ref
            .read(messagesProvider(roomId))
            .value
            ?.any((m) => m.eventId == eventId) ??
        false;
    try {
      await ref.read(messagesProvider(roomId).future);
      var atStart = false;
      for (var i = 0; mounted && !loaded() && !atStart; i++) {
        if (i == _maxJumpLoads) break;
        atStart = await ref.read(coreProvider).loadOlder(roomId);
        // Die neue Fassung des Verlaufs kommt kurz nach dem Laden an.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } catch (_) {
      // Unten steht, dass die Nachricht nicht zu finden war.
    }
    if (!mounted) return;
    if (!loaded()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Nachricht nicht gefunden')));
      return;
    }
    setState(() => _focused = eventId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _toEnd() {
    setState(() => _focused = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Die Liste ist umgekehrt: Das Ende des Scrollbereichs ist der Anfang des Chats.
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || _reachedStart) return;
    setState(() => _loadingOlder = true);
    try {
      final reachedStart = await ref
          .read(coreProvider)
          .loadOlder(widget.roomId);
      if (mounted) setState(() => _reachedStart = reachedStart);
    } on CoreException {
      // Beim nächsten Scrollen erneut versuchen.
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// Führt einen Aufruf des Kerns aus und zeigt einen Fehler als Hinweis.
  Future<bool> _run(Future<void> Function(MessengerCore core) call) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call(ref.read(coreProvider));
      return true;
    } on CoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return false;
    } on VoiceException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return false;
    }
  }

  Future<void> _record() async {
    final voice = ref.read(voiceRecordingProvider(widget.roomId).notifier);
    await _run((_) => voice.start());
  }

  Future<void> _sendRecording() async {
    final voice = ref.read(voiceRecordingProvider(widget.roomId).notifier);
    final replyTo = _replyTo;
    if (_focused != null) _toEnd();
    final sent = await _run((_) => voice.send(replyTo: replyTo?.eventId));
    if (sent && mounted && _replyTo == replyTo) {
      setState(() => _replyTo = null);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (_editing case final message?) {
      _stopEditing();
      if (text == message.body) return;
      final saved = await _run(
        (core) => core.editText(widget.roomId, message.eventId!, text),
      );
      // Nicht gespeichert: Der neue Text soll nicht verloren gehen.
      if (!saved && mounted && _editing == null) {
        _startEditing(message, text);
      }
      return;
    }
    if (_focused != null) _toEnd();
    final replyTo = _replyTo?.eventId;
    _input.clear();
    setState(() => _replyTo = null);
    _inputFocus.requestFocus();
    await _run(
      (core) => replyTo == null
          ? core.sendText(widget.roomId, text)
          : core.sendReply(widget.roomId, replyTo, text),
    );
  }

  void _startEditing(MessageInfo message, [String? text]) {
    if (_editing == null) _draft = _input.text;
    setState(() {
      _editing = message;
      _replyTo = null;
    });
    final value = text ?? message.body;
    _input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _inputFocus.requestFocus();
  }

  /// Beendet das Bearbeiten und holt den Entwurf von vorher zurück.
  void _stopEditing() {
    _input.text = _draft;
    _draft = '';
    setState(() => _editing = null);
    _inputFocus.requestFocus();
  }

  Future<void> _delete(String eventId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Nachricht löschen?',
      text: 'Sie verschwindet für alle im Chat.',
      action: 'Löschen',
    );
    if (!confirmed || !mounted) return;
    if (_editing?.eventId == eventId) _stopEditing();
    await _run((core) => core.deleteMessage(widget.roomId, eventId));
  }

  Future<void> _insertEmoji() async {
    await showEmojiPicker(context, keepOpen: true, onPick: _input.insert);
    if (mounted) _inputFocus.requestFocus();
  }

  Future<void> _attach() async {
    final files = await ref.read(fileServiceProvider).pickFiles();
    if (files.isEmpty || !mounted) return;
    setState(() => _uploads += files.length);
    for (final file in files) {
      await _run(
        (core) => core.sendFile(
          widget.roomId,
          file.path,
          width: file.width,
          height: file.height,
        ),
      );
      if (mounted) setState(() => _uploads--);
    }
  }

  Future<void> _save(MessageInfo message) async {
    final eventId = message.eventId;
    final attachment = message.attachment;
    if (eventId == null || attachment == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final target = await ref
        .read(fileServiceProvider)
        .pickSaveTarget(attachment.name);
    if (target == null || !mounted) return;
    final saved = await _run(
      (core) => core.saveAttachment(widget.roomId, eventId, target),
    );
    if (saved) {
      messenger.showSnackBar(SnackBar(content: Text('Gespeichert: $target')));
    }
  }

  void _onAction(MessageInfo message, MessageAction action) {
    final eventId = message.eventId;
    if (eventId == null) return;
    switch (action) {
      case ReplyAction():
        if (_editing != null) _stopEditing();
        setState(() => _replyTo = message);
        _inputFocus.requestFocus();
      case ReactAction(:final key):
        rememberEmoji(ref, key);
        _run((core) => core.toggleReaction(widget.roomId, eventId, key));
      case PickReactionAction():
        showEmojiPicker(
          context,
          onPick: (emoji) => _run(
            (core) => core.toggleReaction(widget.roomId, eventId, emoji),
          ),
        );
      case EditAction():
        _startEditing(message);
      case DeleteAction():
        _delete(eventId);
      case ShowQuotedAction():
        _jumpTo(message.replyTo!.eventId);
      case SaveAction():
        _save(message);
      case CopyAction():
        Clipboard.setData(ClipboardData(text: message.body));
      case PayAction():
        showPayDialog(context, roomId: widget.roomId, message: message);
      case ConfirmPaymentAction():
        _run((core) => core.confirmPayment(widget.roomId, eventId));
      case OpenLedgerAction():
        showLedgerDialog(context, widget.roomId);
      case OpenImageAction():
        showDialog<void>(
          context: context,
          builder: (_) => ImageViewer(
            roomId: widget.roomId,
            message: message,
            onSave: () => _save(message),
          ),
        );
    }
  }

  void _onMessages(List<MessageInfo> messages) {
    if (messages.length == _lastCount) return;
    final first = _lastCount < 0;
    _lastCount = messages.length;
    // Neue Nachrichten in der offenen Ansicht gelten als gelesen.
    ref.read(coreProvider).markRead(widget.roomId).catchError((_) {});
    // Ist der geladene Verlauf noch kurz, gleich etwas nachladen.
    if (first && messages.length < 20) _loadOlder();
  }

  /// Ob zwei Nachrichten optisch einen Block bilden.
  static bool _sameBlock(MessageInfo a, MessageInfo b) =>
      a.kind != MessageKind.dayDivider &&
      b.kind != MessageKind.dayDivider &&
      a.sender == b.sender &&
      (b.timestampMs - a.timestampMs).abs() < BigInt.from(5 * 60 * 1000);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final messages = ref.watch(messagesProvider(widget.roomId));
    ref.listen(messagesProvider(widget.roomId), (_, next) {
      final value = next.value;
      if (value != null) _onMessages(value);
    });
    final room = ref
        .watch(roomsProvider)
        .value
        ?.where((r) => r.id == widget.roomId)
        .firstOrNull;
    final group = !(room?.isDirect ?? true);
    // Eine IBAN gehört nur in verschlüsselte Chats.
    final payments =
        ref.watch(settingsProvider.select((s) => s.payments)) &&
        room != null &&
        room.isEncrypted &&
        !room.isInvite;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // Der Chat ist selbst die oberste Seite; ohne eigenen Knopf gäbe es
        // auf schmalen Fenstern keinen Weg zurück zur Chatliste.
        leading: widget.showBackButton
            ? IconButton(
                key: const Key('chat-back'),
                tooltip: 'Zurück',
                onPressed: () => context.go('/'),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        titleSpacing: widget.showBackButton ? 0 : 16,
        shape: Border(bottom: BorderSide(color: skin.divider)),
        title: Row(
          children: [
            if (room != null) ...[
              NameAvatar(
                name: room.name,
                size: 34,
                fallbackIcon: group ? Icons.group : Icons.person,
              ),
              const SizedBox(width: 12),
            ],
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmojiText(
                    room?.name ?? '',
                    key: const Key('chat-title'),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (room?.isEncrypted ?? false)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock, size: 11, color: skin.textMuted),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Ende-zu-Ende-verschlüsselt',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (payments)
            PopupMenuButton<VoidCallback>(
              key: const Key('payment-menu'),
              tooltip: 'Bezahlen',
              icon: const Icon(Icons.payments_outlined),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const Key('request-money'),
                  value: () => showRequestDialog(context, ref, widget.roomId),
                  child: const Text('Geld anfordern'),
                ),
                PopupMenuItem(
                  key: const Key('open-ledger'),
                  value: () => showLedgerDialog(context, widget.roomId),
                  child: const Text('Gruppenkasse'),
                ),
              ],
            ),
          if (room != null && !room.isInvite)
            CallButton(roomId: widget.roomId, running: room.hasCall),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - skin.layout.chatMaxWidth) / 2).clamp(
            12.0,
            double.infinity,
          );
          return _body(context, messages, group, side);
        },
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncValue<List<MessageInfo>> messages,
    bool group,
    double side,
  ) {
    final skin = context.skin;
    final modules = ref.watch(uiModulesProvider);
    final frame = modules.messageFrame(skin.layout.message);
    final recording = ref.watch(voiceRecordingProvider(widget.roomId));
    return Column(
      children: [
        if (_loadingOlder) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: messages.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(child: Text('$error')),
            data: (messages) => messages.isEmpty
                ? Center(
                    child: Text(
                      'Noch keine Nachrichten',
                      style: TextStyle(color: skin.textMuted),
                    ),
                  )
                : _history(messages, frame, group, side),
          ),
        ),
        if (_uploads > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  _uploads == 1
                      ? 'Datei wird gesendet'
                      : '$_uploads Dateien werden gesendet',
                  style: TextStyle(color: skin.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side - 12),
          child: modules
              .composer(skin.layout.composer)
              .build(
                context,
                ComposerData(
                  controller: _input,
                  focusNode: _inputFocus,
                  reply: switch (_editing ?? _replyTo) {
                    final m? => ReplyPreview(
                      title: _editing != null
                          ? 'Nachricht bearbeiten'
                          : 'Antwort an ${m.senderName ?? m.sender}',
                      text: switch (m) {
                        _ when m.body.isNotEmpty => m.body,
                        _ when m.kind == MessageKind.voice => 'Sprachnachricht',
                        _ => m.attachment?.name ?? '',
                      },
                    ),
                    null => null,
                  },
                  onCancelReply: () => _editing != null
                      ? _stopEditing()
                      : setState(() => _replyTo = null),
                  onAttach: _attach,
                  onEmoji: _insertEmoji,
                  onSend: recording == null ? _send : _sendRecording,
                  onRecord: _editing == null ? _record : null,
                  recording: recording == null
                      ? null
                      : RecordingView(
                          elapsed: length(recording.elapsed),
                          levels: recording.levels,
                          sending: recording.sending,
                          onCancel: ref
                              .read(
                                voiceRecordingProvider(widget.roomId).notifier,
                              )
                              .cancel,
                        ),
                ),
              ),
        ),
      ],
    );
  }

  /// Der Verlauf, unten das Neueste. Nach einem Sprung ist er an der gesuchten
  /// Nachricht festgemacht: Neueres liegt darunter, Älteres darüber, und
  /// Nachladen verschiebt nichts.
  Widget _history(
    List<MessageInfo> messages,
    UiModule<MessageFrameData> frame,
    bool group,
    double side,
  ) {
    final skin = context.skin;
    final focused = _focused == null
        ? -1
        : messages.indexWhere((m) => m.eventId == _focused);

    Widget row(int i) {
      final message = messages[i];
      final previous = i > 0 ? messages[i - 1] : null;
      final next = i + 1 < messages.length ? messages[i + 1] : null;
      final joinsPrevious = previous != null && _sameBlock(previous, message);
      final view = MessageView(
        key: ValueKey(message.id),
        roomId: widget.roomId,
        message: message,
        frame: frame,
        showSender: group && !message.isOwn && !joinsPrevious,
        showAvatar: group && !message.isOwn,
        joinsPrevious: joinsPrevious,
        joinsNext: next != null && _sameBlock(message, next),
        onAction: (action) => _onAction(message, action),
      );
      if (i != focused) return view;
      return DecoratedBox(
        key: const Key('message-focused'),
        decoration: BoxDecoration(
          color: skin.accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(skin.cardRadius),
        ),
        child: view,
      );
    }

    // Die Liste ist umgekehrt: Der Rand unten gehört zum ersten Teil.
    final last = messages.length - 1;
    final end = focused < 0 ? last : focused;
    const center = ValueKey('message-center');
    return Stack(
      children: [
        CustomScrollView(
          key: const Key('message-list'),
          controller: _scroll,
          reverse: true,
          center: center,
          anchor: focused < 0 ? 0 : 0.4,
          slivers: [
            if (end < last)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                sliver: SliverList.builder(
                  itemCount: last - end,
                  itemBuilder: (context, index) => row(end + 1 + index),
                ),
              ),
            // Auf breiten Fenstern bleibt der Verlauf in der Mitte. Der Rand
            // gehört zur Liste, damit das Mausrad überall rollt.
            SliverPadding(
              key: center,
              padding: EdgeInsets.fromLTRB(side, 8, side, end < last ? 0 : 12),
              sliver: SliverList.builder(
                itemCount: end + 1,
                itemBuilder: (context, index) => row(end - index),
              ),
            ),
          ],
        ),
        if (focused >= 0)
          Positioned(
            right: 16,
            bottom: 12,
            child: FloatingActionButton.small(
              key: const Key('to-end'),
              tooltip: 'Zu den neuesten Nachrichten',
              onPressed: _toEnd,
              child: const Icon(Icons.arrow_downward),
            ),
          ),
      ],
    );
  }
}
