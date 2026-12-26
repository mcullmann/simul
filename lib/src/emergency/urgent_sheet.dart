import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../location/location_service.dart';
import '../location/place_text.dart';
import '../plugin/kit/kit.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../together/together.dart' show tryCore;
import 'emergency.dart';

/// Schickt ein Lebenszeichen oder einen Hilferuf an ausgewählte Chats.
Future<void> showUrgentSheet(BuildContext context, Urgency urgency) =>
    openSheet<void>(context, _UrgentSheet(urgency));

class _UrgentSheet extends ConsumerStatefulWidget {
  const _UrgentSheet(this.urgency);

  final Urgency urgency;

  @override
  ConsumerState<_UrgentSheet> createState() => _UrgentSheetState();
}

class _UrgentSheetState extends ConsumerState<_UrgentSheet> {
  late final _help = widget.urgency == Urgency.help;
  late final _text = EmojiTextController(
    text: _help ? 'Ich brauche Hilfe.' : 'Mir geht es gut.',
  );
  late final _chosen = {...ref.read(settingsProvider).emergency.contacts};
  DevicePosition? _place;
  bool _locating = false;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _message => [
    _text.text.trim(),
    if (_place case (:final place, :final accuracy))
      'Standort: ${coordinates(place.lat, place.lon)} '
          '(auf ${distance(accuracy)} genau)',
  ].where((line) => line.isNotEmpty).join('\n');

  Future<void> _locate(bool on) async {
    if (!on) return setState(() => _place = null);
    setState(() => _locating = true);
    try {
      final place = await ref.read(locationServiceProvider).current();
      if (mounted) setState(() => _place = place);
    } on LocationException catch (error) {
      if (mounted) showNote(context, error.message);
    }
    if (mounted) setState(() => _locating = false);
  }

  Future<void> _send(List<RoomInfo> rooms) async {
    setState(() => _busy = true);
    final chosen = [
      for (final room in rooms)
        if (_chosen.contains(room.id)) room,
    ];
    final settings = ref.read(settingsProvider);
    await ref
        .read(settingsProvider.notifier)
        .change(
          settings.copyWith(
            emergency: settings.emergency.copyWith(
              contacts: [for (final room in chosen) room.id],
            ),
          ),
        );
    var sent = 0;
    for (final room in chosen) {
      if (!mounted) return;
      final done = await tryCore(
        context,
        () => ref
            .read(coreProvider)
            .sendUrgent(room.id, _message, widget.urgency),
      );
      if (!done) continue;
      sent++;
      // Klappt ein anderer Chat nicht, geht es dort beim nächsten Versuch
      // nicht noch einmal hinaus.
      _chosen.remove(room.id);
    }
    if (!mounted) return;
    if (sent < chosen.length) return setState(() => _busy = false);
    showNote(
      context,
      ref.read(serverDownProvider)
          ? 'Unterwegs ohne Server. Im Chat steht, wer es bekommen hat.'
          : sent == 1
          ? 'An einen Chat gesendet'
          : 'An $sent Chats gesendet',
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ready = {
      for (final chat in ref.watch(readyChatsProvider))
        if (chat.ready.isNotEmpty) chat.room.id,
    };
    // Fällt der Server aus, stehen die vorn, die man noch erreicht.
    final down = ref.watch(serverDownProvider);
    final rooms = [
      for (final room in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
        if (!room.isInvite && !room.isForum) room,
    ];
    if (down) {
      rooms.sort(
        (a, b) =>
            (ready.contains(b.id) ? 1 : 0) - (ready.contains(a.id) ? 1 : 0),
      );
    }
    final chosen = rooms.where((r) => _chosen.contains(r.id)).toList();
    final waiting = down && chosen.any((r) => !ready.contains(r.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _help ? 'Hilferuf' : 'Lebenszeichen',
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _help
              ? 'Geht vor allen anderen Nachrichten hinaus und ist im Chat '
                    'hervorgehoben. Bei Gefahr für Leib und Leben wähle zuerst '
                    'die 112.'
              : 'Geht vor gewöhnlichen Nachrichten hinaus, damit niemand sich '
                    'sorgen muss.',
          style: TextStyle(color: skin.textMuted, height: 1.35),
        ),
        const Heading('An wen'),
        if (rooms.isEmpty)
          const Notice(text: 'Du hast noch keine Chats.')
        else
          Choices<RoomInfo>(
            values: rooms,
            selected: (room) => _chosen.contains(room.id),
            label: (room) => room.name,
            icon: down
                ? (room) => ready.contains(room.id)
                      ? Icons.sensors
                      : Icons.cloud_off_outlined
                : null,
            keyOf: (room) => Key('urgent-room-${room.id}'),
            onTap: (room) => setState(() {
              if (!_chosen.remove(room.id)) _chosen.add(room.id);
            }),
          ),
        if (waiting)
          const Notice(
            key: Key('urgent-waiting'),
            strong: true,
            text:
                'Nicht alle Gewählten sind ohne Server erreichbar. Dort kommt '
                'es an, sobald er wieder da ist.',
          ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('urgent-text'),
          controller: _text,
          minLines: 1,
          maxLines: 4,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Nachricht',
            errorText: _tooLong ? 'Zu lang. Kürze den Text etwas.' : null,
          ),
        ),
        SwitchListTile(
          key: const Key('urgent-place'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Standort mitschicken'),
          subtitle: Text(
            _locating
                ? 'Das Gerät sucht seinen Ort.'
                : switch (_place) {
                    (:final place, :final accuracy) =>
                      '${coordinates(place.lat, place.lon)}, auf '
                          '${distance(accuracy)} genau',
                    null => 'Einmalig, danach läuft nichts mit.',
                  },
            style: TextStyle(color: skin.textMuted),
          ),
          value: _place != null || _locating,
          onChanged: _locating || _busy ? null : _locate,
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            key: const Key('urgent-send'),
            style: _help
                ? FilledButton.styleFrom(backgroundColor: skin.danger)
                : null,
            onPressed:
                chosen.isEmpty ||
                    _busy ||
                    _locating ||
                    _message.isEmpty ||
                    _tooLong
                ? null
                : () => _send(rooms),
            child: Text(_help ? 'Hilferuf senden' : 'Lebenszeichen senden'),
          ),
        ),
      ],
    );
  }

  bool get _tooLong => utf8.encode(_message).length > maxEmergencyText;
}
