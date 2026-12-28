import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/on_top.dart';
import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../call/call_widgets.dart';
import '../community/community_providers.dart';
import '../connection/connection.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emergency/emergency_line.dart';
import '../emoji/emoji_picker.dart';
import '../emoji/emoji_text.dart';
import '../files/file_drop.dart';
import '../gif/gif_picker.dart';
import '../gif/gif_service.dart';
import '../gif/send_gif.dart';
import '../helpers/helper_dialog.dart';
import '../location/location_dialog.dart';
import '../meeting/meeting_card.dart';
import '../meeting/meeting_dialog.dart';
import '../payment/amount_dialog.dart';
import '../payment/ledger_dialog.dart';
import '../payment/pay_dialog.dart';
import '../settings/settings.dart';
import '../shortcuts/quick_actions.dart';
import '../skin/backdrop.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../status/status.dart';
import '../together/together_sheet.dart';
import '../ui/modules.dart';
import '../ui/parts.dart';
import '../voice/voice_audio.dart';
import '../voice/voice_controller.dart';
import '../vanish/vanish.dart';
import '../voicechannel/voice_stage.dart';
import 'chat_providers.dart';
import 'dialogs.dart';
import 'files_dialog.dart';
import 'format.dart';
import 'forward_dialog.dart';
import 'mentions.dart';
import 'message_view.dart';
import 'pinned_bar.dart';
import 'poll_dialog.dart';
import 'rich_text.dart';
import 'room_menu.dart';
import 'scheduled.dart';
import 'text_format.dart';
import 'thread_line.dart';
import 'typing_line.dart';

/// Was ein Gespräch im Bereich eines Plugins anders macht als ein privater
/// Chat: eigener Weg zurück, eigenes Menü, eigene Karten. Anrufe, Bezahlen und
/// der Status des anderen fehlen dort.
class AreaChatParts {
  const AreaChatParts({
    required this.home,
    required this.buildCard,
    required this.onMenu,
    this.canCall = false,
    this.isGroup = false,
    this.title,
    this.header,
    this.actions = const [],
    this.messageActions,
  });

  /// Wohin der Zurück-Knopf führt.
  final String home;

  /// Die Karte in einer Nachricht. `null`: ihr Text.
  final Widget? Function(BuildContext context, MessageInfo message) buildCard;
  final void Function(BuildContext context, Offset position) onMenu;

  final bool canCall;

  /// Umfrage, Besprechung, Helferliste und Gruppenkasse gibt es nur in Gruppen.
  final bool isGroup;

  /// Statt des Namens, den der Server kennt.
  final String? title;

  /// Steht über dem Verlauf.
  final Widget? header;

  /// Knöpfe über dem Eingabefeld.
  final List<Widget> actions;

  /// Zusätzliche Einträge im Menü einer Textnachricht.
  final List<AreaMessageAction> Function(MessageInfo message)? messageActions;
}

/// Verlauf eines Chats mit Eingabefeld.
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({
    super.key,
    required this.roomId,
    this.threadId,
    this.eventId,
    this.showBackButton = true,
    this.area,
  });

  final String roomId;

  /// Erste Nachricht einer Unterhaltung. Dann zeigt die Seite nur diese.
  final String? threadId;

  /// Nachricht, zu der die Ansicht springt.
  final String? eventId;
  final bool showBackButton;

  /// Nur in Gesprächen von Plugins.
  final AreaChatParts? area;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  /// Worum es dem Kern geht: der Chat oder die Unterhaltung darin.
  late final _chat = switch (widget.threadId) {
    final thread? => threadChat(widget.roomId, thread),
    null => widget.roomId,
  };

  bool get _inThread => widget.threadId != null;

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

  /// Weit genug oben, dass ein Knopf zurück ans Ende hilft.
  bool _away = false;

  bool _formatting = false;

  /// Vorschläge für die Erwähnung an der Schreibmarke.
  List<MemberInfo> _suggestions = const [];
  int _suggestion = 0;

  /// Das `@`, zu dem nichts mehr vorgeschlagen werden soll.
  int? _mentionDone;

  /// Aus der Liste gewählte Namen und wen sie meinen.
  final _picked = <String, String>{};

  /// Was zuletzt im Feld stand, um Tippen von Klicken zu unterscheiden.
  String _typed = '';
  late final AppLifecycleListener _lifecycle;

  /// Wartet kurz, damit nicht jeder Buchstabe den Entwurf speichert.
  Timer? _draftTimer;
  late final _core = ref.read(coreProvider);
  bool _unseen = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _input.addListener(_onInput);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_unseen) _markRead();
      },
    );
    if (widget.eventId case final id?) _jumpTo(id);
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    final String? draft;
    try {
      draft = await _core.draft(_chat);
    } on CoreException {
      return;
    }
    // Wer schon tippt oder bearbeitet, behält seinen Text.
    if (draft == null || !mounted || _typed.isNotEmpty || _editing != null) {
      return;
    }
    // Ein geladener Entwurf ist kein Tippen.
    _typed = draft;
    _input.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  void _saveDraft() {
    _draftTimer?.cancel();
    _draftTimer = null;
    final text = _editing == null ? _input.text : _draft;
    _core.setDraft(_chat, text).catchError((_) {});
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
    final roomId = _chat;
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
    if (_draftTimer != null) _saveDraft();
    _lifecycle.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final away = _scroll.position.pixels > 600;
    if (away != _away) setState(() => _away = away);
    // Die Liste ist umgekehrt: Das Ende des Scrollbereichs ist der Anfang des Chats.
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || _reachedStart) return;
    setState(() => _loadingOlder = true);
    try {
      final reachedStart = await ref.read(coreProvider).loadOlder(_chat);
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

  bool get _group => !(_room?.isDirect ?? true);

  RoomInfo? get _room => ref.read(roomProvider(widget.roomId));

  List<MemberInfo> get _members =>
      ref.read(membersProvider(widget.roomId)).value ?? const [];

  void _onInput() {
    if (_input.text != _typed) {
      _typed = _input.text;
      // Bearbeiten ist kein Schreiben: Es kommt keine neue Nachricht.
      if (_editing == null) _tellTyping(_typed.trim().isNotEmpty);
      _draftTimer?.cancel();
      _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
    }
    final query = _group ? mentionQuery(_input.value) : null;
    if (query?.start != _mentionDone) _mentionDone = null;
    final next = query == null || query.start == _mentionDone
        ? const <MemberInfo>[]
        : matchMembers(_members, query.text);
    if (next.isEmpty && _suggestions.isEmpty) return;
    setState(() {
      _suggestions = next;
      _suggestion = 0;
    });
  }

  void _tellTyping(bool typing) {
    if (!ref.read(settingsProvider).typingNotices) return;
    ref.read(coreProvider).setTyping(widget.roomId, typing).catchError((_) {});
  }

  void _pickMention(MemberInfo member) {
    final query = mentionQuery(_input.value);
    if (query == null) return;
    _picked[member.name] = member.userId;
    _mentionDone = query.start;
    final end = _input.selection.start;
    final name = '@${member.name} ';
    _input.value = TextEditingValue(
      text: _input.text.replaceRange(query.start, end, name),
      selection: TextSelection.collapsed(offset: query.start + name.length),
    );
    _inputFocus.requestFocus();
  }

  void _closeSuggestions() {
    _mentionDone = mentionQuery(_input.value)?.start;
    setState(() => _suggestions = const []);
  }

  void _moveSuggestion(int by) =>
      setState(() => _suggestion = (_suggestion + by) % _suggestions.length);

  void _onEnter() {
    if (_suggestions.isEmpty) {
      _send();
    } else {
      _pickMention(_suggestions[_suggestion]);
    }
  }

  void _format(TextFormat format) {
    _input.value = applyFormat(_input.value, format);
    _inputFocus.requestFocus();
  }

  List<MentionInfo> _mentions(String text) =>
      mentionsFor(text, _members, _picked, group: _group);

  Future<void> _record() async {
    final voice = ref.read(voiceRecordingProvider(_chat).notifier);
    await _run((_) => voice.start());
  }

  Future<void> _sendRecording() async {
    final voice = ref.read(voiceRecordingProvider(_chat).notifier);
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
    final mentions = _mentions(text);
    if (_editing case final message?) {
      _stopEditing();
      if (text == message.body) return;
      final saved = await _run(
        (core) =>
            core.editText(_chat, message.eventId!, text, mentions: mentions),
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
    _saveDraft();
    setState(() => _replyTo = null);
    _inputFocus.requestFocus();
    await _run(
      (core) => replyTo == null
          ? core.sendText(_chat, text, mentions: mentions)
          : core.sendReply(_chat, replyTo, text, mentions: mentions),
    );
  }

  Future<void> _sendLater() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_input.text.trim().isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Schreib zuerst den Text')),
      );
      return;
    }
    final at = await showSendLaterDialog(context);
    final text = _input.text.trim();
    if (at == null || !mounted || text.isEmpty) return;
    final done = await _run(
      (core) => core.scheduleText(_chat, text, at, mentions: _mentions(text)),
    );
    if (!done || !mounted) return;
    ref.invalidate(scheduledProvider);
    _input.clear();
    _saveDraft();
    setState(() => _replyTo = null);
    _inputFocus.requestFocus();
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
    await _run((core) => core.deleteMessage(_chat, eventId));
  }

  Future<void> _insertEmoji() async {
    await showEmojiPicker(context, keepOpen: true, onPick: _input.insert);
    if (mounted) _inputFocus.requestFocus();
  }

  void _openThread(String eventId) => context.go(
    '/room/${Uri.encodeComponent(widget.roomId)}'
    '?thread=${Uri.encodeQueryComponent(eventId)}',
  );

  Future<void> _showFiles() async {
    final eventId = await showFilesDialog(context, widget.roomId);
    if (eventId != null && mounted) _jumpTo(eventId);
  }

  Future<void> _location() async {
    if (_focused != null) _toEnd();
    await showLocationDialog(context, _chat);
  }

  Future<void> _poll() async {
    if (_focused != null) _toEnd();
    await showPollDialog(context, _chat);
  }

  Future<void> _answerMeeting(MessageInfo message, MeetingAnswer answer) =>
      _run((core) => answerMeeting(core, _chat, message, answer));

  Future<void> _joinMeeting() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(callProvider.notifier).start(widget.roomId);
    } on CallException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _endPoll(String eventId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Umfrage beenden?',
      text: 'Danach kann niemand mehr abstimmen.',
      action: 'Beenden',
    );
    if (!confirmed || !mounted) return;
    await _run((core) => core.endPoll(_chat, eventId));
  }

  Future<void> _attach() async =>
      _sendFiles(await ref.read(fileServiceProvider).pickFiles());

  Future<void> _gallery() async =>
      _sendFiles(await ref.read(fileServiceProvider).pickMedia());

  Future<void> _camera() async =>
      _sendFiles([?await ref.read(fileServiceProvider).takePhoto()]);

  Future<void> _gif() async {
    final choice = await showGifPicker(context);
    if (choice == null || !mounted) return;
    if (_focused != null) _toEnd();
    setState(() => _uploads++);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(gifServiceProvider);
      await _run((core) => sendGif(core, service, _chat, choice));
    } on GifException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) setState(() => _uploads--);
  }

  void _confirmFiles(List<PickedFile> files) => unawaited(
    confirmFiles(context, ref.read(fileServiceProvider), files, _sendFiles),
  );

  Future<void> _sendFiles(List<PickedFile> files, {String? caption}) async {
    if (files.isEmpty || !mounted) return;
    final replyTo = _replyTo?.eventId;
    setState(() {
      _uploads += files.length;
      _replyTo = null;
    });
    for (final (i, file) in files.indexed) {
      await _run(
        (core) => core.sendFile(
          _chat,
          file,
          caption: i == 0 ? caption : null,
          replyTo: replyTo,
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
      (core) => core.saveAttachment(_chat, eventId, target),
    );
    if (saved) {
      messenger.showSnackBar(SnackBar(content: Text('Gespeichert: $target')));
    }
  }

  void _onAction(MessageInfo message, MessageAction action) {
    switch (action) {
      case ResendAction():
        _run((core) => core.resendMessage(_chat, message.id));
        return;
      case DiscardAction():
        _run((core) => core.discardMessage(_chat, message.id));
        return;
      case CopyAction():
        Clipboard.setData(ClipboardData(text: message.body));
        return;
      default:
    }
    final eventId = message.eventId;
    if (eventId == null) return;
    switch (action) {
      case ReplyAction():
        if (_editing != null) _stopEditing();
        setState(() => _replyTo = message);
        _inputFocus.requestFocus();
      case ReactAction(:final key):
        rememberEmoji(ref, key);
        _run((core) => core.toggleReaction(_chat, eventId, key));
      case PickReactionAction():
        showEmojiPicker(
          context,
          onPick: (emoji) =>
              _run((core) => core.toggleReaction(_chat, eventId, emoji)),
        );
      case ForwardAction():
        showForwardDialog(context, roomId: _chat, message: message);
      case OpenThreadAction():
        _openThread(eventId);
      case VoteAction(:final answers):
        _run((core) => core.vote(_chat, eventId, answers));
      case AnswerMeetingAction(:final answer):
        _answerMeeting(message, answer);
      case JoinMeetingAction():
        _joinMeeting();
      case EndPollAction():
        _endPoll(eventId);
      case PinAction():
        _setPinned(eventId, !(_room?.pinned.contains(eventId) ?? false));
      case EditAction():
        _startEditing(message);
      // Schon oben erledigt, das geht auch ohne Antwort des Servers.
      case ResendAction() || DiscardAction() || CopyAction():
      case DeleteAction():
        _delete(eventId);
      case ShowQuotedAction():
        _jumpTo(message.replyTo!.eventId);
      case SaveAction():
        _save(message);
      case PayAction():
        showPayDialog(context, roomId: _chat, message: message);
      case ConfirmPaymentAction():
        _run((core) => core.confirmPayment(_chat, eventId));
      case OpenLedgerAction():
        showLedgerDialog(context, widget.roomId);
      case AreaMessageAction(:final run):
        unawaited(run(context));
      case OpenImageAction():
        showDialog<void>(
          context: context,
          builder: (_) => attachmentViewer(
            roomId: _chat,
            message: message,
            onSave: () => _save(message),
          ),
        );
    }
  }

  Future<void> _setPinned(String eventId, bool pinned) =>
      _run((core) => core.setPinned(widget.roomId, eventId, pinned));

  /// Was ankommt, während die App im Hintergrund ist, hat niemand gelesen.
  void _markRead() {
    final state = WidgetsBinding.instance.lifecycleState;
    _unseen = state != null && state != AppLifecycleState.resumed;
    if (_unseen) return;
    ref
        .read(coreProvider)
        .markRead(_chat, tell: ref.read(settingsProvider).readReceipts)
        .catchError((_) {});
  }

  void _onMessages(List<MessageInfo> messages) {
    if (messages.length == _lastCount) return;
    final first = _lastCount < 0;
    _lastCount = messages.length;
    // Neue Nachrichten in der offenen Ansicht gelten als gelesen.
    _markRead();
    // Vielleicht ist jemand gekommen oder gegangen.
    if (messages.lastOrNull?.kind == MessageKind.notice) {
      ref.invalidate(membersProvider(widget.roomId));
    }
    // Ist der geladene Verlauf noch kurz, gleich etwas nachladen.
    if (first && messages.length < 20) _loadOlder();
  }

  /// Antworten aus Unterhaltungen stehen im Chat als Zeile für sich.
  bool _joined(MessageInfo a, MessageInfo b) =>
      (_inThread || (a.threadRoot == null && b.threadRoot == null)) &&
      _sameBlock(a, b);

  /// Ob zwei Nachrichten optisch einen Block bilden.
  static bool _sameBlock(MessageInfo a, MessageInfo b) =>
      a.kind != MessageKind.dayDivider &&
      b.kind != MessageKind.dayDivider &&
      a.sender == b.sender &&
      (b.timestampMs - a.timestampMs).abs() < BigInt.from(5 * 60 * 1000);

  @override
  Widget build(BuildContext context) {
    ref.listen(gifRequestProvider, (_, _) {
      // Über Einstellungen und anderen Fenstern bleibt die Taste ohne Wirkung.
      // Das gilt auch, wenn die Suche schon offen ist.
      final here = isOnTop(context);
      if (here && !(_room?.isInvite ?? false)) _gif();
    });
    final skin = context.skin;
    final messages = ref.watch(messagesProvider(_chat));
    ref.listen(messagesProvider(_chat), (_, next) {
      final value = next.value;
      if (value != null) _onMessages(value);
    });
    final room = ref.watch(roomProvider(widget.roomId));
    final group = !(room?.isDirect ?? true);
    final area = widget.area;
    final name = area?.title ?? room?.name ?? '';
    final status = switch (area == null ? room?.peer : null) {
      final peer? => ref.watch(statusProvider(peer)).value,
      null => null,
    };
    // Eine IBAN gehört nur in verschlüsselte Chats.
    final payments =
        (area?.isGroup ?? true) &&
        ref.watch(settingsProvider.select((s) => s.payments)) &&
        room != null &&
        room.isEncrypted &&
        !room.isInvite;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // Der Chat ist selbst die oberste Seite; ohne eigenen Knopf gäbe es
        // auf schmalen Fenstern keinen Weg zurück zur Chatliste.
        leading: _inThread || widget.showBackButton
            ? IconButton(
                key: const Key('chat-back'),
                tooltip: 'Zurück',
                onPressed: () => context.go(
                  _inThread
                      ? '/room/${Uri.encodeComponent(widget.roomId)}'
                      : area?.home ?? '/',
                ),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        titleSpacing: _inThread || widget.showBackButton ? 0 : 16,
        shape: Border(bottom: BorderSide(color: skin.divider)),
        title: Row(
          children: [
            if (room != null && !_inThread) ...[
              NameAvatar(
                name: name,
                picture: room.picture,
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: EmojiText(
                          _inThread ? 'Unterhaltung' : name,
                          key: const Key('chat-title'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (room?.vanishMs case final lifetime?)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: VanishBadge(lifetimeMs: lifetime.toInt()),
                        ),
                    ],
                  ),
                  if (_inThread)
                    EmojiText(
                      'in $name',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.headerMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    )
                  else if (room != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          room.isEncrypted
                              ? Icons.lock
                              : Icons.lock_open_outlined,
                          size: 11,
                          color: skin.headerMuted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: EmojiText(
                            // Das Schloss davor bleibt, auch mit Status.
                            status != null
                                ? statusLine(status)
                                : room.isEncrypted
                                ? 'Ende-zu-Ende-verschlüsselt'
                                : 'Nicht verschlüsselt',
                            key: const Key('chat-subtitle'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.headerMuted,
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
          if (payments && !_inThread)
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
          if ((area?.canCall ?? true) &&
              room != null &&
              !room.isInvite &&
              !room.isVoice &&
              !_inThread)
            CallButton(roomId: widget.roomId, running: room.hasCall),
          if (room != null && !room.isInvite && !_inThread)
            Builder(
              builder: (context) => IconButton(
                key: const Key('chat-menu'),
                tooltip: 'Mehr',
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  if (area != null) {
                    return area.onMenu(
                      context,
                      box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                    );
                  }
                  showRoomMenu(
                    context,
                    ref,
                    room,
                    box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                    channel: ref.read(communityRoomsProvider).contains(room.id),
                    onFiles: _showFiles,
                  );
                },
                icon: const Icon(Icons.more_vert),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - skin.layout.chatMaxWidth) / 2).clamp(
            12.0,
            double.infinity,
          );
          return Column(
            children: [
              if (!_inThread) ?area?.header,
              if (!_inThread && (room?.isVoice ?? false))
                SizedBox(
                  height: (box.maxHeight * 0.45).clamp(0, 460),
                  child: InRoomVoiceStage(roomId: widget.roomId),
                ),
              if (!_inThread && (room?.pinned.isNotEmpty ?? false))
                PinnedBar(
                  roomId: widget.roomId,
                  onOpen: _jumpTo,
                  onUnpin: (eventId) => _setPinned(eventId, false),
                ),
              Expanded(
                child: _body(
                  context,
                  messages,
                  group,
                  side,
                  room?.pinned ?? const [],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncValue<List<MessageInfo>> messages,
    bool group,
    double side,
    List<String> pinned,
  ) {
    final skin = context.skin;
    final modules = ref.watch(uiModulesProvider);
    final frame = modules.messageFrame(skin.layout.message);
    final recording = ref.watch(voiceRecordingProvider(_chat));
    final gallery = ref.watch(fileServiceProvider).hasGallery;
    final gifs = ref.watch(settingsProvider.select((s) => s.gifs));
    return FileDrop(
      onFiles: _confirmFiles,
      child: Column(
        children: [
          if (_loadingOlder) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: SkinBackdrop(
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
                    : _history(messages, frame, group, side, pinned),
              ),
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
          if (_suggestions.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 4),
              child: MentionList(
                members: _suggestions,
                selected: _suggestion,
                onPick: _pickMention,
              ),
            ),
          TypingLine(roomId: widget.roomId, side: side),
          ScheduledBar(chat: _chat, side: side),
          if (widget.area == null) ConnectionLine(side: side),
          if (widget.area == null && !_inThread)
            EmergencyChatLine(roomId: widget.roomId, input: _input, side: side),
          if (widget.area?.actions case final actions?
              when actions.isNotEmpty && !_inThread)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 4, side, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 8, children: actions),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side - 12),
            child: CallbackShortcuts(
              bindings: {
                if (_suggestions.isNotEmpty) ...{
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _moveSuggestion(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _moveSuggestion(-1),
                  const SingleActivator(LogicalKeyboardKey.tab): _onEnter,
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _closeSuggestions,
                },
              },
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
                          text: oneLine(m),
                        ),
                        null => null,
                      },
                      onCancelReply: () => _editing != null
                          ? _stopEditing()
                          : setState(() => _replyTo = null),
                      onAttach: _attach,
                      onPasteFiles: () => pasteFiles(
                        context,
                        ref.read(fileServiceProvider),
                        _sendFiles,
                      ),
                      onGallery: gallery ? _gallery : null,
                      onCamera: gallery ? _camera : null,
                      onGif: gifs ? _gif : null,
                      onLocation: widget.area == null ? _location : null,
                      onPoll: widget.area?.isGroup ?? true ? _poll : null,
                      onMeeting: _inThread || !(widget.area?.isGroup ?? true)
                          ? null
                          : () => showMeetingDialog(context, widget.roomId),
                      onHelpers: _inThread || !(widget.area?.isGroup ?? true)
                          ? null
                          : () => showHelperDialog(context, widget.roomId),
                      onTogether: _inThread || widget.area != null
                          ? null
                          : () => showTogetherSheet(context, widget.roomId),
                      onSendLater: _editing == null && widget.area == null
                          ? _sendLater
                          : null,
                      onEmoji: _insertEmoji,
                      onSend: recording == null ? _send : _sendRecording,
                      onEnter: _onEnter,
                      formatting: _formatting,
                      onToggleFormatting: () =>
                          setState(() => _formatting = !_formatting),
                      onFormat: _format,
                      onRecord: _editing == null ? _record : null,
                      recording: recording == null
                          ? null
                          : RecordingView(
                              elapsed: length(recording.elapsed),
                              levels: recording.levels,
                              sending: recording.sending,
                              onCancel: ref
                                  .read(voiceRecordingProvider(_chat).notifier)
                                  .cancel,
                            ),
                    ),
                  ),
            ),
          ),
        ],
      ),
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
    List<String> pinned,
  ) {
    final skin = context.skin;
    final members = ref.watch(membersProvider(widget.roomId)).value ?? const [];
    String nameOf(String userId) {
      final member = members.where((m) => m.userId == userId).firstOrNull;
      if (member?.isOwn ?? false) return 'Du';
      return member?.name ?? userId;
    }

    final focused = _focused == null
        ? -1
        : messages.indexWhere((m) => m.eventId == _focused);

    Widget row(int i) {
      final message = messages[i];
      final previous = i > 0 ? messages[i - 1] : null;
      final next = i + 1 < messages.length ? messages[i + 1] : null;
      final joinsPrevious = previous != null && _joined(previous, message);
      final thread = _inThread ? null : message.threadRoot;
      final Widget view = thread != null
          ? ThreadLine(
              key: ValueKey(message.id),
              message: message,
              name: nameOf(message.sender),
              onOpen: () => _openThread(thread),
            )
          : MessageView(
              key: ValueKey(message.id),
              roomId: _chat,
              message: message,
              frame: frame,
              showSender: group && !message.isOwn && !joinsPrevious,
              showAvatar: group && !message.isOwn,
              joinsPrevious: joinsPrevious,
              joinsNext: next != null && _joined(message, next),
              inThread: _inThread,
              // Aus einem Bereich geht nichts in private Chats.
              canForward: widget.area == null,
              buildCard: switch (widget.area) {
                final area? => () => area.buildCard(context, message),
                null => null,
              },
              areaActions: switch (widget.area?.messageActions) {
                // Gemerktes würde Verschwindendes überdauern.
                final actions? when _room?.vanishMs == null => () => actions(
                  message,
                ),
                _ => null,
              },
              pinned: pinned.contains(message.eventId),
              nameOf: nameOf,
              onAction: (action) => _onAction(message, action),
            );
      if (i != focused && message.mentionsMe) {
        return DecoratedBox(
          key: Key('mentioned-${message.id}'),
          decoration: BoxDecoration(
            color: skin.accent.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(skin.cardRadius),
          ),
          child: view,
        );
      }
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
        if (focused >= 0 || _away)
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
