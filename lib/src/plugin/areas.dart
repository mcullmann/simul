import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/format.dart' show singleLine;
import '../core/messenger_core.dart';
import '../lock/app_lock.dart';
import '../notify/notifier.dart';
import '../settings/settings.dart';
import 'api.dart';
import 'area_accounts.dart';
import 'host.dart';
import 'registry.dart';

/// Die Seite jedes Bereichs, die Simul selbst anhängt.
const inboxSection = 'inbox';

/// So beginnt, was eine Meldung des Systems beim Antippen öffnet, wenn sie zu
/// einem Bereich und nicht zu einem Raum gehört.
const areaPayload = 'area:';

String areaLocation(String id, {String? section}) =>
    '/area/$id${section == null ? '' : '?section=$section'}';

/// Die eingeschalteten Plugins in der Reihenfolge des Nutzers.
final enabledPluginsProvider = Provider<List<SimulPlugin>>((ref) {
  final plugins = ref.watch(pluginsProvider);
  final areas = ref.watch(settingsProvider.select((s) => s.areas));
  return [
    for (final area in areas)
      if (area.enabled) ...plugins.where((p) => p.id == area.id),
  ];
});

/// Das Plugin eines Bereichs. Kommt ein anderes dazu, bleibt es dasselbe.
final pluginProvider = Provider.family<SimulPlugin, String>(
  (ref, id) => ref.watch(pluginsProvider).firstWhere((p) => p.id == id),
);

/// Alle Räume eines Bereichs.
final areaRoomsProvider = Provider.family<List<RoomInfo>, String>(
  (ref, id) => [
    for (final room in ref.watch(allRoomsProvider).value ?? const <RoomInfo>[])
      if (room.area?.area == id) room,
  ],
);

/// Welche Anfragen ein Plugin zeigen will, siehe [PluginHost.filterRequests].
class RequestFilter extends Notifier<bool Function(PluginChat request)?> {
  RequestFilter(this.area);

  final String area;

  @override
  bool Function(PluginChat request)? build() {
    // Bei einem anderen Konto beginnt das Plugin neu, die Regel auch.
    ref.watch(areaSessionProvider(area).select((s) => s.value?.userId));
    return null;
  }

  void set(bool Function(PluginChat request)? shows) => state = shows;
}

final requestFilterProvider =
    NotifierProvider.family<
      RequestFilter,
      bool Function(PluginChat request)?,
      String
    >(RequestFilter.new);

/// Ob die Anfrage [chat] in einem Bereich zu sehen ist.
bool showsRequest(bool Function(PluginChat)? filter, PluginChat chat) {
  try {
    return filter?.call(chat) ?? true;
  } catch (_) {
    // Ein Fehler im Plugin soll das Postfach nicht verschließen.
    return true;
  }
}

/// Was im Postfach eines Bereichs steht: Einladungen und Gespräche.
final areaInboxProvider = Provider.family<List<RoomInfo>, String>((ref, id) {
  final filter = ref.watch(requestFilterProvider(id));
  bool shown(RoomInfo room) => room.area!.access != null
      ? room.isInvite
      : !room.isInvite || showsRequest(filter, chatOf(room));
  return ref.watch(areaRoomsProvider(id)).where(shown).toList();
});

/// Wie ein Gespräch in seinem Bereich heißt.
final areaTitleProvider = StreamProvider.autoDispose.family<String?, String>((
  ref,
  roomId,
) {
  final room = ref.watch(roomProvider(roomId));
  final id = room?.area?.area;
  final plugin = ref
      .watch(enabledPluginsProvider)
      .where((p) => p.id == id)
      .firstOrNull;
  if (room == null || plugin == null || room.isInvite) {
    return Stream.value(null);
  }
  return plugin.chatTitle(
        ref.watch(pluginHostProvider(plugin.id)),
        chatOf(room),
      ) ??
      Stream.value(null);
});

/// Wie viel im Postfach eines Bereichs wartet.
final areaUnreadProvider = Provider.family<int, String>(
  (ref, id) => unreadIn(ref.watch(areaInboxProvider(id))),
);

int unreadIn(Iterable<RoomInfo> rooms) => rooms.fold(0, (sum, room) {
  if (room.notify == Notify.nothing && !room.isInvite) return sum;
  final unread = room.unread.toInt();
  return sum +
      (unread > 0
          ? unread
          : room.markedUnread || room.isInvite
          ? 1
          : 0);
});

/// Was ein Plugin von Simul sieht. Bleibt dasselbe Objekt, solange jemand
/// angemeldet und der Bereich eingeschaltet ist.
final pluginHostProvider = Provider.family<PluginHost, String>((ref, id) {
  final session = ref.watch(areaSessionProvider(id).select((s) => s.value));
  final plugin = ref.watch(pluginProvider(id));
  return AppPluginHost(
    ref,
    plugin,
    session?.userId ?? '',
    onUnlisted: (address) =>
        ref.read(unlistedBoardProvider.notifier).set(address),
  );
});

/// Adresse der zuletzt angelegten Tafel, die der Server nicht im Verzeichnis
/// führt. Ohne diesen Hinweis wunderte man sich, dass niemand sie findet.
class UnlistedBoard extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? address) => state = address;
}

final unlistedBoardProvider = NotifierProvider<UnlistedBoard, String?>(
  UnlistedBoard.new,
);

final _runningProvider = Provider.autoDispose.family<void, String>((ref, id) {
  final plugin = ref.watch(pluginProvider(id));
  final host = ref.watch(pluginHostProvider(id));
  // Ein Fehler in einem Plugin soll Simul nicht aufhalten.
  try {
    plugin.start(host);
  } catch (_) {}
  ref.onDispose(() {
    try {
      plugin.stop(host);
    } catch (_) {}
  });
});

/// Hält die eingeschalteten Plugins am Laufen, solange jemand angemeldet ist.
final runningPluginsProvider = Provider<void>((ref) {
  if (ref.watch(sessionProvider.select((s) => s.value)) == null) return;
  for (final plugin in ref.watch(enabledPluginsProvider)) {
    // Mit eigenem Konto erst, wenn es läuft.
    if (ref.watch(
      areaSessionProvider(plugin.id).select((s) => s.value != null),
    )) {
      ref.watch(_runningProvider(plugin.id));
    }
  }
});

/// Ob ein Anruf aus diesem Raum klingelt: aus privaten Chats immer, aus einem
/// Bereich nur, wenn er eingeschaltet ist, Anrufe kennt und sich melden darf.
bool mayRing(WidgetRef ref, RoomInfo? room) {
  final area = room?.area;
  if (area == null) return true;
  final plugin = ref
      .read(enabledPluginsProvider)
      .where((p) => p.id == area.area)
      .firstOrNull;
  return plugin != null &&
      area.access == null &&
      plugin.needs.contains(PluginNeed.calls) &&
      areaNotify(ref.read(settingsProvider), plugin) != AreaNotify.off;
}

/// Meldungen der Bereiche über das System.
class AreaNotes {
  const AreaNotes(this._ref);

  final Ref _ref;

  /// Mit [from] stammt [text] von einer Person. Ihr Name steht davor, sonst sähe
  /// er aus wie eine Meldung des Bereichs.
  Future<void> show(
    String area, {
    required String payload,
    required String title,
    required String text,
    String? from,
    bool call = false,
  }) async {
    final settings = _ref.read(settingsProvider);
    final plugin = _ref
        .read(enabledPluginsProvider)
        .where((p) => p.id == area)
        .firstOrNull;
    // Was in einem ausgeschalteten Bereich ankommt, zeigt nur dessen Zähler.
    if (plugin == null || !settings.notifications) return;
    final notify = areaNotify(settings, plugin);
    if (notify == AreaNotify.off) return;
    // Hinter der App-Sperre ist jeder Bereich diskret.
    final discreet =
        notify == AreaNotify.discreet || _ref.read(appLockProvider).locked;
    await _ref
        .read(systemNotifierProvider)
        .show(
          roomId: payload,
          title: discreet ? 'Simul' : title,
          body: discreet
              ? 'Es gibt etwas Neues'
              : from == null
              ? '${plugin.name}: $text'
              : '${singleLine(from)} in ${plugin.name}: $text',
          call: call,
        );
  }
}

final areaNotesProvider = Provider<AreaNotes>(AreaNotes.new);

/// Wie sich ein Bereich meldet, auch wenn der Nutzer nichts gewählt hat.
AreaNotify areaNotify(AppSettings settings, SimulPlugin plugin) =>
    settings.area(plugin.id).notify ??
    (plugin.discreet ? AreaNotify.discreet : AreaNotify.full);
