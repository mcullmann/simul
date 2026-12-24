import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'forum_logic.dart';
import 'forum_providers.dart';

/// Meldet einen Beitrag oder Kommentar.
Future<void> showReportDialog(
  BuildContext context,
  String roomId,
  MessageInfo message,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = await showDialog<bool>(
    context: context,
    builder: (_) => _ReportDialog(roomId: roomId, message: message),
  );
  if (done ?? false) {
    messenger.showSnackBar(const SnackBar(content: Text('Gemeldet')));
  }
}

/// So viele aus der Moderation bekommen eine Meldung höchstens.
const _maxReceivers = 3;

class _ReportDialog extends ConsumerStatefulWidget {
  const _ReportDialog({required this.roomId, required this.message});

  final String roomId;
  final MessageInfo message;

  @override
  ConsumerState<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends ConsumerState<_ReportDialog> {
  final _note = EmojiTextController();
  String? _reason;
  bool _toServer = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final note = _note.text.trim();
    final reason = [?_reason, if (note.isNotEmpty) note].join(': ');
    if (reason.isEmpty) {
      setState(() => _error = 'Wähle einen Grund oder schreib einen');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final core = ref.read(coreProvider);
      if (_toServer) {
        await core.reportMessage(
          widget.roomId,
          widget.message.eventId!,
          reason,
        );
      } else {
        await _tellModerators(core, reason);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  /// Schickt die Meldung in einen Direktchat. Matrix hat dafür nichts Eigenes,
  /// und im Forum selbst könnten sie alle lesen.
  Future<void> _tellModerators(MessengerCore core, String reason) async {
    final people = await core.people(widget.roomId);
    final receivers = [
      for (final p in people.people)
        if (!p.isOwn &&
            p.role != Role.member &&
            p.presence == Presence.joined &&
            p.userId != widget.message.sender)
          p.userId,
    ];
    if (receivers.isEmpty) {
      throw const CoreException(
        'In diesem Forum gibt es sonst niemanden, der moderiert',
      );
    }
    final name = ref
        .read(roomsProvider)
        .value
        ?.where((r) => r.id == widget.roomId)
        .firstOrNull
        ?.name;
    final message = widget.message;
    final text = [
      'Meldung aus dem Forum „${name ?? widget.roomId}“',
      '„${postTitle(message)}“ von ${message.sender}',
      'Grund: $reason',
      'https://matrix.to/#/${Uri.encodeComponent(widget.roomId)}/'
          '${Uri.encodeComponent(message.eventId!)}',
    ].join('\n');
    for (final receiver in receivers.take(_maxReceivers)) {
      await core.sendText(await core.startDirectChat(receiver), text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final rules =
        ref.watch(forumProvider(widget.roomId)).value?.rules ?? const [];
    return AlertDialog(
      title: const Text('Melden'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, reason) in [
                    for (final rule in rules) 'Regel „$rule“',
                    'Werbung',
                    'Beleidigung oder Hass',
                    'Falsche Angaben',
                  ].indexed)
                    ChoiceChip(
                      key: Key('reason-$i'),
                      label: EmojiText(reason),
                      selected: reason == _reason,
                      onSelected: (chosen) =>
                          setState(() => _reason = chosen ? reason : null),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('report-note'),
                controller: _note,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Dazu sagen (freiwillig)',
                ),
              ),
              SwitchListTile(
                key: const Key('report-server'),
                contentPadding: EdgeInsets.zero,
                value: _toServer,
                onChanged: (value) => setState(() => _toServer = value),
                title: const Text('An deinen Server statt an die Moderation'),
                subtitle: Text(
                  _toServer
                      ? 'Wer den Server betreibt, sieht deinen Grund. Den '
                            'Inhalt nur, wenn das Forum nicht verschlüsselt ist.'
                      : 'Die Moderation bekommt eine Nachricht von dir und '
                            'sieht damit, wer gemeldet hat.',
                ),
              ),
              if (_error case final error?)
                Text(
                  error,
                  key: const Key('report-error'),
                  style: TextStyle(color: skin.danger),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('report-submit'),
          onPressed: _busy ? null : _submit,
          child: const Text('Melden'),
        ),
      ],
    );
  }
}
