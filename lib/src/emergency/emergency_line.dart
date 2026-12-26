import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../skin/skin.dart';
import 'emergency.dart';
import 'emergency_page.dart';

/// Steht über der Chatliste, solange der Server ausgefallen ist.
class EmergencyBanner extends ConsumerWidget {
  const EmergencyBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(serverDownProvider)) return const SizedBox.shrink();
    final skin = context.skin;
    final status = ref.watch(emergencyStatusProvider).value;
    final ways = [
      for (final way in status?.ways ?? const <EmergencyWayInfo>[])
        if (way.devices > 0)
          '${wayName(way.way)} (${way.devices})'
        else if (way.state == EmergencyWayState.ready &&
            way.way != EmergencyWay.lan)
          wayName(way.way),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: Color.alphaBlend(
          skin.danger.withValues(alpha: .1),
          skin.surface,
        ),
        borderRadius: BorderRadius.circular(skin.controlRadius),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const Key('emergency-banner'),
          dense: true,
          leading: Icon(Icons.cloud_off_outlined, color: skin.danger),
          title: const Text(
            'Server nicht erreichbar',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: Text(
            ways.isEmpty
                ? 'Der Notfall-Betrieb sucht andere Wege.'
                : 'Nachrichten gehen über ${ways.join(', ')}.',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
          onTap: () => showEmergencyPage(context),
        ),
      ),
    );
  }
}

/// Steht im Chat über dem Eingabefeld und sagt, was ohne Server ankommt.
class EmergencyChatLine extends ConsumerWidget {
  const EmergencyChatLine({
    super.key,
    required this.roomId,
    required this.input,
    required this.side,
  });

  final String roomId;
  final TextEditingController input;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(serverDownProvider)) return const SizedBox.shrink();
    final chat = ref
        .watch(readyChatsProvider)
        .where((c) => c.room.id == roomId)
        .firstOrNull;
    final ready = chat?.ready.length ?? 0;
    return ValueListenableBuilder(
      valueListenable: input,
      builder: (context, value, _) {
        final skin = context.skin;
        final long = utf8.encode(value.text).length > maxEmergencyText;
        return Padding(
          key: const Key('emergency-chat-line'),
          padding: EdgeInsets.fromLTRB(side + 4, 2, side, 4),
          child: Row(
            spacing: 6,
            children: [
              Icon(
                ready > 0 && !long ? Icons.sensors : Icons.cloud_off_outlined,
                size: 15,
                color: skin.textMuted,
              ),
              Expanded(
                child: Text(switch (ready) {
                  0 =>
                    'Server nicht erreichbar. Hier wartet alles, bis er '
                        'wieder da ist.',
                  _ when long =>
                    'Zu lang für den Weg ohne Server. Kürzere Nachrichten '
                        'gehen sofort hinaus.',
                  _ when chat!.people == 1 =>
                    'Ohne Server: Texte gehen direkt von Gerät zu Gerät.',
                  _ =>
                    'Ohne Server: Texte erreichen $ready von '
                        '${chat.people} Personen.',
                }, style: TextStyle(color: skin.textMuted, fontSize: 12)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Was neben der Uhrzeit steht. `null`: Die Nachricht ging über den Server.
String? emergencyNote(EmergencyInfo? info, {required bool own}) {
  if (info == null) return null;
  if (!own) {
    return switch (info.way) {
      null => null,
      final way => 'ohne Server über ${wayName(way)}',
    };
  }
  if (!info.pending) return null;
  return switch (info.receivedBy.length) {
    0 => 'ohne Server unterwegs',
    1 => 'ohne Server angekommen',
    final n => 'ohne Server bei $n angekommen',
  };
}

/// Kopf eines Hilferufs oder Lebenszeichens.
class UrgencyLabel extends StatelessWidget {
  const UrgencyLabel({
    super.key,
    required this.urgency,
    required this.foreground,
    required this.own,
  });

  final Urgency urgency;
  final Color foreground;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final help = urgency == Urgency.help;
    final color = help && !own ? context.skin.danger : foreground;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(
            help ? Icons.sos_outlined : Icons.check_circle_outline,
            size: 18,
            color: color,
          ),
          Text(
            help ? 'Hilferuf' : 'Lebenszeichen',
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
