import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../settings/settings.dart';

/// Einladungen in Communities und die betretenen. Wer nur chattet, hat hier
/// eine leere Liste und sieht von Communities nichts.
final communitiesProvider = StreamProvider<List<CommunityInfo>>((ref) {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return Stream.value(const []);
  return ref.watch(coreProvider).watchCommunities();
});

/// Die Kanäle einer Community nach Kategorien.
final channelsProvider = StreamProvider.autoDispose
    .family<List<ChannelGroupInfo>, String>(
      (ref, communityId) => ref.watch(coreProvider).watchChannels(communityId),
    );

/// Welche Community statt der Chatliste zu sehen ist; `null` heißt Chats.
class SelectedCommunity extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionProvider);
    return null;
  }

  void select(String? id) => state = id;

  /// Wechselt dorthin, wo der Raum in der Liste steht. Liefert `false`, wenn
  /// die ID eine Community ist; darin lässt sich nicht schreiben.
  bool showRoom(String id) {
    final all = ref.read(communitiesProvider).value ?? const [];
    final isCommunity = all.any((c) => c.id == id);
    state = isCommunity
        ? id
        : all.where((c) => c.rooms.contains(id)).firstOrNull?.id;
    return !isCommunity;
  }
}

final selectedCommunityProvider = NotifierProvider<SelectedCommunity, String?>(
  SelectedCommunity.new,
);

/// Die offene Community. Ist sie verlassen, gilt wieder die Chatliste.
final openCommunityProvider = Provider<CommunityInfo?>((ref) {
  final id = ref.watch(selectedCommunityProvider);
  if (id == null) return null;
  final all = ref.watch(communitiesProvider).value ?? const [];
  return all.where((c) => c.id == id).firstOrNull;
});

/// Räume, die nur in ihrer Community stehen und nicht in der Chatliste.
/// Direktchats und Einladungen bleiben immer in der Chatliste.
final communityRoomsProvider = Provider<Set<String>>((ref) {
  if (ref.watch(settingsProvider.select((s) => s.channelsInChats))) {
    return const {};
  }
  final all = ref.watch(communitiesProvider).value ?? const [];
  final rooms = ref.watch(roomsProvider).value ?? const [];
  final ids = {for (final c in all) ...c.rooms};
  return {
    for (final r in rooms)
      if (!r.isDirect && !r.isInvite && ids.contains(r.id)) r.id,
  };
});
