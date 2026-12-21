import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_tiles.dart';
import 'composers.dart';
import 'message_frames.dart';
import 'parts.dart';
import 'shells.dart';

/// Eine Variante eines Bausteins.
class UiModule<T> {
  const UiModule({required this.label, required this.build});

  /// Name in den Einstellungen.
  final String label;
  final Widget Function(BuildContext context, T data) build;
}

/// Verzeichnis aller Bausteine der Oberfläche.
///
/// Seiten bauen kein eigenes Aussehen, sie schlagen hier nach, welche
/// Variante der Skin (oder der Nutzer) gewählt hat. Eine neue Variante ist
/// eine neue Datei und ein Eintrag in [standard]. Wer die App einbettet oder
/// erweitert, überschreibt [uiModulesProvider] mit einem eigenen Verzeichnis.
class UiModules {
  const UiModules({
    required this.shells,
    required this.chatTiles,
    required this.messageFrames,
    required this.composers,
  });

  final Map<String, UiModule<ShellData>> shells;
  final Map<String, UiModule<ChatTileData>> chatTiles;
  final Map<String, UiModule<MessageFrameData>> messageFrames;
  final Map<String, UiModule<ComposerData>> composers;

  /// Der erste Eintrag jedes Platzes ist der Standard. Er gilt auch, wenn
  /// ein Skin einen Namen nennt, den es hier nicht gibt.
  static const standard = UiModules(
    shells: {
      'split': UiModule(label: 'Nebeneinander', build: buildSplitShell),
      'focus': UiModule(label: 'Eine Seite', build: buildFocusShell),
    },
    chatTiles: {
      'standard': UiModule(label: 'Standard', build: buildStandardChatTile),
      'compact': UiModule(label: 'Kompakt', build: buildCompactChatTile),
      'card': UiModule(label: 'Karten', build: buildCardChatTile),
    },
    messageFrames: {
      'bubble': UiModule(label: 'Sprechblasen', build: buildBubbleFrame),
      'flat': UiModule(label: 'Flach', build: buildFlatFrame),
    },
    composers: {
      'pill': UiModule(label: 'Schwebend', build: buildPillComposer),
      'bar': UiModule(label: 'Leiste', build: buildBarComposer),
    },
  );

  UiModule<ShellData> shell(String id) => shells[id] ?? shells.values.first;
  UiModule<ChatTileData> chatTile(String id) =>
      chatTiles[id] ?? chatTiles.values.first;
  UiModule<MessageFrameData> messageFrame(String id) =>
      messageFrames[id] ?? messageFrames.values.first;
  UiModule<ComposerData> composer(String id) =>
      composers[id] ?? composers.values.first;

  /// Namen und Beschriftungen der Varianten eines Platzes, wie er im Skin
  /// unter `layout` heißt.
  Map<String, String> labels(String slot) {
    final Map<String, UiModule<Object?>> modules = switch (slot) {
      'shell' => shells,
      'chatTile' => chatTiles,
      'message' => messageFrames,
      'composer' => composers,
      _ => throw ArgumentError.value(slot, 'slot'),
    };
    return {for (final e in modules.entries) e.key: e.value.label};
  }

  /// Dasselbe Verzeichnis mit zusätzlichen oder ersetzten Varianten.
  UiModules copyWith({
    Map<String, UiModule<ShellData>> shells = const {},
    Map<String, UiModule<ChatTileData>> chatTiles = const {},
    Map<String, UiModule<MessageFrameData>> messageFrames = const {},
    Map<String, UiModule<ComposerData>> composers = const {},
  }) => UiModules(
    shells: {...this.shells, ...shells},
    chatTiles: {...this.chatTiles, ...chatTiles},
    messageFrames: {...this.messageFrames, ...messageFrames},
    composers: {...this.composers, ...composers},
  );
}

/// Das Verzeichnis, aus dem die Seiten ihre Bausteine holen.
final uiModulesProvider = Provider<UiModules>((ref) => UiModules.standard);
