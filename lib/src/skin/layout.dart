/// Seite, auf der die Chatliste im breiten Fenster steht.
enum ListSide { left, right }

/// Der Aufbau der Oberfläche: welche Variante eines Bausteins wo erscheint.
/// Wie die Farben eines Skins sind das reine Daten ohne Programmcode.
///
/// Bausteine werden über ihren Namen gewählt. Welche es gibt, steht im
/// Verzeichnis `UiModules` (`lib/src/ui/modules.dart`). Ein Name, den diese
/// Version der App nicht kennt, ist kein Fehler: dann gilt der Standard.
class SkinLayout {
  const SkinLayout({
    this.shell = 'split',
    this.listSide = ListSide.left,
    this.listWidth = 340,
    this.chatMaxWidth = 920,
    this.chatTile = 'standard',
    this.message = 'bubble',
    this.composer = 'pill',
    this.communityBar = 'column',
    this.channel = 'hash',
  });

  /// Rahmen: wie Chatliste und Chat zueinander stehen.
  final String shell;
  final ListSide listSide;

  /// Breite der Chatliste im breiten Fenster.
  final double listWidth;

  /// Breiter als das wird der Verlauf nicht, er steht dann in der Mitte.
  final double chatMaxWidth;

  /// Eintrag in der Chatliste.
  final String chatTile;

  /// Darstellung einer Nachricht.
  final String message;

  /// Eingabefeld.
  final String composer;

  /// Leiste zum Wechseln zwischen Chats und Communities.
  final String communityBar;

  /// Eintrag in der Kanalliste einer Community.
  final String channel;

  /// Die Bausteine, die sich über einen Namen wählen lassen.
  static const slots = [
    'shell',
    'chatTile',
    'message',
    'composer',
    'communityBar',
    'channel',
  ];

  /// Liest den Abschnitt `layout`. Fehlende Angaben kommen aus [base].
  factory SkinLayout.fromJson(
    Map<String, dynamic> json, {
    SkinLayout base = const SkinLayout(),
  }) {
    String module(String key, String fallback) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is String &&
          RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$').hasMatch(value)) {
        return value;
      }
      throw FormatException(
        '„layout.$key“ muss der Name eines Bausteins sein '
        '(Kleinbuchstaben, Ziffern, - und _).',
      );
    }

    double size(String key, double fallback, double min, double max) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is num && value >= min && value <= max) return value.toDouble();
      throw FormatException(
        '„layout.$key“ muss eine Zahl von ${min.round()} bis ${max.round()} '
        'sein.',
      );
    }

    final side = json['listSide'];
    if (side != null && !ListSide.values.asNameMap().containsKey(side)) {
      throw const FormatException(
        '„layout.listSide“ muss „left“ oder „right“ sein.',
      );
    }
    return SkinLayout(
      shell: module('shell', base.shell),
      listSide: ListSide.values.asNameMap()[side] ?? base.listSide,
      listWidth: size('listWidth', base.listWidth, 220, 520),
      chatMaxWidth: size('chatMaxWidth', base.chatMaxWidth, 360, 4000),
      chatTile: module('chatTile', base.chatTile),
      message: module('message', base.message),
      composer: module('composer', base.composer),
      communityBar: module('communityBar', base.communityBar),
      channel: module('channel', base.channel),
    );
  }

  Map<String, dynamic> toJson() => {
    'shell': shell,
    'listSide': listSide.name,
    'listWidth': listWidth,
    'chatMaxWidth': chatMaxWidth,
    'chatTile': chatTile,
    'message': message,
    'composer': composer,
    'communityBar': communityBar,
    'channel': channel,
  };

  /// Der gewählte Baustein für [slot] (einer aus [slots]).
  String moduleFor(String slot) => switch (slot) {
    'shell' => shell,
    'chatTile' => chatTile,
    'message' => message,
    'composer' => composer,
    'communityBar' => communityBar,
    'channel' => channel,
    _ => throw ArgumentError.value(slot, 'slot'),
  };
}
