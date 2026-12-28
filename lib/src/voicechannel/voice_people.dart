import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../call/call_people.dart';
import '../call/call_media.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../plugin/area_accounts.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../sound/sound_dialog.dart';

/// Grün heißt überall: Hier wird gesprochen.
const voiceGreen = Color(0xFF2EA66A);

/// Jemand in einem Sprachkanal, mit allem, was von ihm zu sehen ist.
@immutable
class VoicePerson {
  const VoicePerson({
    required this.userId,
    required this.name,
    this.own = false,
    this.audio = const CallPerson(),
    this.deafened = false,
    this.camera = false,
    this.sharing = false,
  });

  final String userId;
  final String name;
  final bool own;
  final CallPerson audio;

  /// Nur vom eigenen Konto bekannt.
  final bool deafened;
  final bool camera;
  final bool sharing;
}

/// Alle in einem Sprachkanal. Wer spricht oder teilt, weiß man nur von dem
/// Kanal, in dem man selbst sitzt.
List<VoicePerson> watchVoicePeople(
  WidgetRef ref,
  String roomId,
  List<CallerInfo> callers,
) {
  final session = ref.watch(callProvider);
  final inside = session?.roomId == roomId ? session : null;
  final own = ref.watch(ownIdProvider(roomId));
  final members = callers.isEmpty && inside == null
      ? const <MemberInfo>[]
      : ref.watch(membersProvider(roomId)).value ?? const <MemberInfo>[];
  final known = {for (final c in callers) c.userId: c.name};
  // Die eigene Sitzung weiß es schneller als die Liste des Raums.
  final users = inside == null ? known.keys : {?own, ...inside.others};
  return [
    for (final id in users)
      VoicePerson(
        userId: id,
        name: known[id] ?? callName(members, id),
        own: id == own,
        audio: inside == null
            ? const CallPerson()
            : CallPerson(
                muted: id == own
                    ? inside.silent
                    : inside.people[id]?.muted ?? false,
                speaking: inside.people[id]?.speaking ?? false,
              ),
        deafened: id == own && (inside?.deafened ?? false),
        camera: inside?.videos.any((v) => v.userId == id && !v.screen) ?? false,
        sharing: inside?.videos.any((v) => v.userId == id && v.screen) ?? false,
      ),
  ];
}

/// Die Zeilen unter einem Sprachkanal: wer gerade darin sitzt.
class VoicePeople extends ConsumerWidget {
  const VoicePeople({super.key, required this.roomId, required this.callers});

  final String roomId;
  final List<CallerInfo> callers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = watchVoicePeople(ref, roomId, callers);
    if (people.isEmpty) return const SizedBox.shrink();
    final inside = ref.watch(callProvider.select((s) => s?.roomId)) == roomId;
    return Padding(
      padding: const EdgeInsets.only(left: 30, bottom: 6),
      child: Column(
        children: [
          for (final person in people)
            _PersonRow(
              key: Key('voice-person-${person.userId}'),
              person: person,
              onOpen: person.own || !inside
                  ? null
                  : () => showPersonVolume(context, person.userId, person.name),
            ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.person, required this.onOpen});

  final VoicePerson person;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    Widget icon(IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Icon(icon, size: 15, color: skin.textMuted, semanticLabel: label),
    );
    final speaking = person.audio.speaking;
    return InkWell(
      borderRadius: BorderRadius.circular(skin.controlRadius),
      onTap: onOpen,
      onSecondaryTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          children: [
            SpeakingAvatar(person: person, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: EmojiText(
                person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: speaking ? skin.text : skin.textMuted,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (person.sharing)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: skin.danger,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'LIVE',
                  semanticsLabel: 'Teilt den Bildschirm',
                  style: TextStyle(
                    color: readableOn(skin.danger),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (person.camera) icon(Icons.videocam, 'Kamera an'),
            if (person.audio.muted) icon(Icons.mic_off, 'Mikrofon aus'),
            if (person.deafened) icon(Icons.headset_off, 'Hört nichts'),
          ],
        ),
      ),
    );
  }
}

/// Profilbild mit grünem Ring, solange jemand spricht.
class SpeakingAvatar extends StatelessWidget {
  const SpeakingAvatar({super.key, required this.person, required this.size});

  final VoicePerson person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final speaking = person.audio.speaking;
    final ring = size > 40 ? 4.0 : 2.0;
    return AnimatedContainer(
      key: speaking ? Key('voice-speaking-${person.userId}') : null,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 100),
      padding: EdgeInsets.all(ring),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(
          context.skin.roundAvatars ? size : size * 0.28 + ring,
        ),
        color: speaking ? voiceGreen : voiceGreen.withValues(alpha: 0),
      ),
      child: NameAvatar(name: person.name, size: size),
    );
  }
}

/// Stellt ein, wie laut jemand für einen selbst ist.
Future<void> showPersonVolume(
  BuildContext context,
  String userId,
  String name,
) => showDialog<void>(
  context: context,
  builder: (_) => _PersonVolumeDialog(userId: userId, name: name),
);

class _PersonVolumeDialog extends ConsumerWidget {
  const _PersonVolumeDialog({required this.userId, required this.name});

  final String userId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(
      settingsProvider.select((s) => s.personVolumes[userId] ?? 1.0),
    );
    final calls = ref.read(callProvider.notifier);
    return AlertDialog(
      title: EmojiText(name),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VolumeSlider(
              key: const Key('person-volume'),
              icon: volume == 0 ? Icons.volume_off : Icons.volume_up,
              label: 'Lautstärke',
              volume: volume,
              max: 2,
              onIcon: () => calls.setPersonVolume(userId, volume == 0 ? 1 : 0),
              onChanged: (value) => calls.setPersonVolume(userId, value),
            ),
            const SizedBox(height: 4),
            Text(
              'Gilt nur für dich, auch in späteren Gesprächen. Niemand sonst '
              'erfährt davon.',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        if (volume != 1)
          TextButton(
            key: const Key('person-volume-reset'),
            onPressed: () => calls.setPersonVolume(userId, 1),
            child: const Text('Zurücksetzen'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
