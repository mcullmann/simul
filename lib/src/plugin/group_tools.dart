import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../chat/poll_card.dart';
import '../chat/poll_dialog.dart';
import '../core/messenger_core.dart';
import '../helpers/helper_card.dart';
import '../helpers/helper_dialog.dart';
import '../meeting/meeting_card.dart';
import '../meeting/meeting_dialog.dart';
import '../payment/ledger_dialog.dart';
import 'api.dart';
import 'area_accounts.dart';

Future<void> openGroupTool(
  BuildContext context,
  String roomId,
  GroupTool tool,
) => switch (tool) {
  GroupTool.poll => showPollDialog(context, roomId),
  GroupTool.helpers => showHelperDialog(context, roomId),
  GroupTool.meeting => showMeetingDialog(context, roomId),
  GroupTool.ledger => showLedgerDialog(context, roomId),
};

/// Alle Umfragen, Helferlisten oder Besprechungen einer Gruppe, so wie sie auch
/// im Verlauf stehen.
class GroupToolList extends ConsumerStatefulWidget {
  const GroupToolList({super.key, required this.roomId, required this.tool});

  final String roomId;
  final GroupTool tool;

  @override
  ConsumerState<GroupToolList> createState() => _GroupToolListState();
}

class _GroupToolListState extends ConsumerState<GroupToolList> {
  /// So viele Abschnitte des Verlaufs sieht die Liste von selbst durch.
  static const _maxLoads = 10;

  bool _loading = true;
  bool _complete = false;

  MessengerCore get _core => ref.read(coreProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (var i = 0; i < _maxLoads && mounted && !_complete; i++) {
      try {
        _complete = await _core.loadOlder(widget.roomId);
      } on CoreException {
        break;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _run(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } on CoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on CallException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _endPoll(String id) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Umfrage beenden?',
      text: 'Danach kann niemand mehr abstimmen.',
      action: 'Beenden',
    );
    if (sure && mounted) await _run(() => _core.endPoll(widget.roomId, id));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final messages = ref.watch(messagesProvider(widget.roomId));
    final members = ref.watch(membersProvider(widget.roomId)).value ?? const [];
    final me = ref.watch(ownIdProvider(widget.roomId));
    String nameOf(String id) => id == me
        ? 'Du'
        : members.where((m) => m.userId == id).firstOrNull?.name ?? id;
    final parts = [
      for (final message in messages.value ?? const <MessageInfo>[])
        ?_part(message, nameOf),
    ];
    if (messages.error case final error?) return Text('$error');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in parts.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: skin.surface,
              borderRadius: BorderRadius.circular(skin.cardRadius),
              child: Padding(padding: const EdgeInsets.all(16), child: part),
            ),
          ),
        if (_loading || messages.isLoading)
          const LinearProgressIndicator(minHeight: 2)
        else if (!_complete)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Ältere durchsehen'),
            ),
          )
        else if (parts.isEmpty)
          Text(switch (widget.tool) {
            GroupTool.poll => 'Hier stehen eure Umfragen.',
            GroupTool.helpers => 'Hier stehen eure Helferlisten.',
            GroupTool.meeting => 'Hier stehen eure Besprechungen.',
            GroupTool.ledger => '',
          }, style: TextStyle(color: skin.textMuted)),
      ],
    );
  }

  Widget? _part(MessageInfo message, String Function(String id) nameOf) {
    final foreground = context.skin.text;
    final (room, id) = (widget.roomId, message.eventId);
    return switch (widget.tool) {
      GroupTool.poll when message.poll != null => PollPart(
        roomId: room,
        key: ValueKey(message.id),
        message: message,
        foreground: foreground,
        nameOf: nameOf,
        onVote: (answers) {
          if (id != null) _run(() => _core.vote(room, id, answers));
        },
        onEnd: () {
          if (id != null) _endPoll(id);
        },
      ),
      GroupTool.helpers when message.helpers != null => HelperPart(
        key: ValueKey(message.id),
        message: message,
        foreground: foreground,
        nameOf: nameOf,
        onToggle: id == null
            ? null
            : (key) => _run(() => _core.toggleReaction(room, id, key)),
      ),
      GroupTool.meeting when message.meeting != null => MeetingPart(
        key: ValueKey(message.id),
        message: message,
        foreground: foreground,
        names: (ids) => ids.map(nameOf).join(', '),
        onAnswer: (answer) {
          if (id == null) return;
          _run(() => answerMeeting(_core, room, message, answer));
        },
        onJoin: () => _run(() => ref.read(callProvider.notifier).start(room)),
      ),
      _ => null,
    };
  }
}
