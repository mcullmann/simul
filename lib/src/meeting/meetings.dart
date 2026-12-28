import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../notify/notifier.dart';
import '../settings/settings.dart';
import 'meeting_time.dart';

/// Die Uhr für Besprechungen. Tests stellen sie.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Die aktuelle Zeit, alle halbe Minute neu.
final nowProvider = Provider.autoDispose<DateTime>((ref) {
  final timer = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref.watch(clockProvider)();
});

/// Alle Besprechungen, die dieses Gerät kennt. Neu gelesen wird alle fünf
/// Minuten und wenn in einem Chat zuletzt eine Besprechung kam.
final meetingsProvider = FutureProvider.autoDispose<List<PlannedMeetingInfo>>((
  ref,
) async {
  if (ref.watch(sessionProvider).value == null) return const [];
  ref.watch(
    roomsProvider.select(
      (rooms) => [
        for (final room in rooms.value ?? const <RoomInfo>[])
          if (room.preview?.kind == MessageKind.meeting)
            '${room.id} ${room.lastActivityMs}',
      ].join(' '),
    ),
  );
  final timer = Timer(const Duration(minutes: 5), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref.watch(coreProvider).meetings();
});

/// Ein Termin einer Besprechung.
typedef Appointment = ({PlannedMeetingInfo planned, DateTime start});

/// Was noch kommt oder gerade läuft, das Nächste zuerst.
List<Appointment> upcoming(List<PlannedMeetingInfo> meetings, DateTime now) => [
  for (final planned in meetings)
    if (nextStart(planned.meeting, now) case final start?)
      (planned: planned, start: start),
]..sort((a, b) => a.start.compareTo(b.start));

/// Erinnert zehn Minuten vorher, solange Simul läuft. Abgesagtes und
/// stummgeschaltete Chats bleiben still.
final meetingReminderProvider = Provider<void>((ref) {
  final session = ref.watch(sessionProvider).value;
  final enabled = ref.watch(settingsProvider.select((s) => s.notifications));
  if (session == null || !enabled) return;
  final reminded = <String>{};

  void check() {
    final now = ref.read(nowProvider);
    final meetings = ref.read(meetingsProvider).value ?? const [];
    final rooms = {
      for (final room in ref.read(roomsProvider).value ?? const <RoomInfo>[])
        room.id: room,
    };
    for (final (:planned, :start) in upcoming(meetings, now)) {
      final room = rooms[planned.roomId];
      if (planned.declined || room == null || room.notify == Notify.nothing) {
        continue;
      }
      // Was schon läuft, braucht keine Erinnerung mehr.
      if (!isMeetingOpen(planned.meeting, now) || !now.isBefore(start)) {
        continue;
      }
      if (!reminded.add('${planned.eventId} $start')) continue;
      ref
          .read(systemNotifierProvider)
          .show(
            roomId: planned.roomId,
            title: planned.meeting.title,
            body: 'Beginnt um ${timeOf(start)} Uhr in ${room.name}',
          );
    }
  }

  ref.listen(nowProvider, (_, _) => check());
  ref.listen(meetingsProvider, (_, _) => check());
});
