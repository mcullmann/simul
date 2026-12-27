import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Seite des Bildschirms, an der Simul hängen kann.
enum DockEdge { left, right }

/// Wie sich Simul am Rechner an den Bildschirmrand heftet.
@immutable
class DockSettings {
  const DockSettings({
    this.enabled = false,
    this.edge = DockEdge.right,
    this.reserve = true,
    this.snap = true,
    this.width = 320,
    this.chatWidth = 560,
  });

  static const minWidth = 300.0;
  static const maxWidth = 480.0;
  static const minChatWidth = 440.0;
  static const maxChatWidth = 1200.0;

  final bool enabled;
  final DockEdge edge;

  /// Andere Fenster machen Platz. Sonst liegt Simul über ihnen.
  final bool reserve;

  /// Ein schmales Fenster heftet sich an, wenn man es an den Rand zieht.
  final bool snap;

  /// Breite der Liste.
  final double width;

  /// Was daneben für den offenen Chat dazukommt.
  final double chatWidth;

  DockSettings copyWith({
    bool? enabled,
    DockEdge? edge,
    bool? reserve,
    bool? snap,
    double? width,
    double? chatWidth,
  }) => DockSettings(
    enabled: enabled ?? this.enabled,
    edge: edge ?? this.edge,
    reserve: reserve ?? this.reserve,
    snap: snap ?? this.snap,
    width: (width ?? this.width).clamp(minWidth, maxWidth),
    chatWidth: (chatWidth ?? this.chatWidth).clamp(minChatWidth, maxChatWidth),
  );

  static DockSettings fromJson(Object? json) {
    const fallback = DockSettings();
    if (json is! Map<String, dynamic>) return fallback;
    double? size(String key) => switch (json[key]) {
      final num value when value.isFinite => value.toDouble(),
      _ => null,
    };
    return fallback.copyWith(
      enabled: json['enabled'] == true,
      edge: DockEdge.values.asNameMap()[json['edge']],
      reserve: json['reserve'] != false,
      snap: json['snap'] != false,
      width: size('width'),
      chatWidth: size('chatWidth'),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'edge': edge.name,
    'reserve': reserve,
    'snap': snap,
    'width': width,
    'chatWidth': chatWidth,
  };

  @override
  bool operator ==(Object other) =>
      other is DockSettings &&
      other.enabled == enabled &&
      other.edge == edge &&
      other.reserve == reserve &&
      other.snap == snap &&
      other.width == width &&
      other.chatWidth == chatWidth;

  @override
  int get hashCode =>
      Object.hash(enabled, edge, reserve, snap, width, chatWidth);
}

/// Simul hängt gerade am Rand.
@immutable
class Docked {
  const Docked({
    required this.edge,
    required this.listWidth,
    required this.expanded,
    required this.framed,
  });

  final DockEdge edge;

  /// Breite der Liste ohne die Community-Leiste.
  final double listWidth;

  /// Neben der Liste steht ein Chat.
  final bool expanded;

  /// Das System zeichnet eine Titelleiste mit eigenem Knopf zum Schließen.
  final bool framed;

  @override
  bool operator ==(Object other) =>
      other is Docked &&
      other.edge == edge &&
      other.listWidth == listWidth &&
      other.expanded == expanded &&
      other.framed == framed;

  @override
  int get hashCode => Object.hash(edge, listWidth, expanded, framed);
}

class DockedState extends Notifier<Docked?> {
  @override
  Docked? build() => null;

  void set(Docked? value) => state = value;
}

/// Ob und wo Simul gerade am Rand hängt, sonst `null`. Das kann von den
/// Einstellungen abweichen, wenn das System nicht mitmacht.
final dockedProvider = NotifierProvider<DockedState, Docked?>(DockedState.new);
