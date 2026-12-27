import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../call/call_media.dart';
import '../call/call_stage.dart';
import '../community/community_providers.dart';
import '../core/messenger_core.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'voice_people.dart';

/// Über dem Chat eines Sprachkanals. Füllt die Ansicht gerade das ganze
/// Fenster, bleibt der Platz hier leer.
class InRoomVoiceStage extends ConsumerWidget {
  const InRoomVoiceStage({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(stageExpandedProvider)
      ? const ColoredBox(color: Colors.black)
      : VoiceStage(roomId: roomId);
}

/// Ein Sprachkanal von innen: für jeden eine Kachel mit Bild oder Profilbild.
/// Wer noch draußen ist, sieht, wer darin sitzt, und kann dazukommen.
class VoiceStage extends ConsumerWidget {
  const VoiceStage({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(callProvider);
    if (session == null || session.roomId != roomId) {
      return _Outside(roomId: roomId);
    }
    final people = watchVoicePeople(ref, roomId, const []);
    final names = {for (final p in people) p.userId: p.own ? 'Du' : p.name};
    return CallStage(
      videos: [
        ...session.videos.where((v) => v.screen),
        for (final person in people)
          session.videos
                  .where((v) => v.userId == person.userId && !v.screen)
                  .firstOrNull ??
              _AvatarTile(person),
      ],
      nameOf: (video) => names[video.userId] ?? video.userId,
      people: {for (final p in people) p.userId: p.audio},
      hands: session.hands,
      expanded: ref.watch(stageExpandedProvider),
      onToggleExpanded: ref.read(stageExpandedProvider.notifier).toggle,
      grid: true,
      onPerson: (video) => showPersonVolume(
        context,
        video.userId,
        names[video.userId] ?? video.userId,
      ),
    );
  }
}

/// Eine Kachel ohne Kamera: das Profilbild.
class _AvatarTile implements CallVideo {
  const _AvatarTile(this.person);

  final VoicePerson person;

  @override
  String get id => 'avatar-${person.userId}';
  @override
  String get userId => person.userId;
  @override
  bool get own => person.own;
  @override
  bool get screen => false;

  @override
  Widget view() => LayoutBuilder(
    builder: (context, box) => Center(
      // Den grünen Rahmen hat schon die Kachel.
      child: NameAvatar(
        name: person.name,
        size: (box.biggest.shortestSide * 0.45).clamp(20, 120),
      ),
    ),
  );
}

class _Outside extends ConsumerWidget {
  const _Outside({required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final people = watchVoicePeople(
      ref,
      roomId,
      ref.watch(voiceCallersProvider(roomId)),
    );
    final blocked = ref.watch(callProvider.select((s) => s?.voice == false));
    final names = people.map((p) => p.name).join(', ');
    return Material(
      key: const Key('voice-outside'),
      color: skin.surfaceRaised,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (people.isEmpty)
                Icon(Icons.volume_up_outlined, size: 40, color: skin.textMuted)
              else
                Wrap(
                  spacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final person in people.take(8))
                      SpeakingAvatar(person: person, size: 44),
                  ],
                ),
              const SizedBox(height: 10),
              Text(
                switch (people.length) {
                  0 => 'Gerade ist niemand hier',
                  1 => '$names ist hier',
                  _ => '$names sind hier',
                },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: skin.text, fontSize: 15),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('voice-join'),
                style: FilledButton.styleFrom(
                  backgroundColor: voiceGreen,
                  foregroundColor: readableOn(voiceGreen),
                ),
                onPressed: blocked
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await ref
                              .read(callProvider.notifier)
                              .start(roomId, voice: true);
                        } on CallException catch (e) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(e.message)),
                          );
                        }
                      },
                icon: const Icon(Icons.volume_up),
                label: const Text('Dazukommen'),
              ),
              if (blocked) ...[
                const SizedBox(height: 8),
                Text(
                  'Du bist gerade in einem Anruf.',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Wer in einem Sprachkanal sitzt, nach der Liste seiner Community.
final voiceCallersProvider = Provider.autoDispose
    .family<List<CallerInfo>, String>((ref, roomId) {
      final all = ref.watch(communitiesProvider).value ?? const [];
      final id = all.where((c) => c.rooms.contains(roomId)).firstOrNull?.id;
      if (id == null) return const [];
      final groups = ref.watch(channelsProvider(id)).value ?? const [];
      return groups
              .expand((g) => g.channels)
              .where((c) => c.id == roomId)
              .firstOrNull
              ?.callers ??
          const [];
    });
