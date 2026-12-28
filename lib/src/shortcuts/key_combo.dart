import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Was sich auf eine Taste legen lässt.
enum QuickAction {
  soundMixer('Ton-Mischer öffnen'),
  shareSound('Ton beim Teilen wählen'),
  gifs('GIFs und Sticker öffnen'),
  callQuieter('Anruf leiser', global: true, repeats: true),
  callLouder('Anruf lauter', global: true, repeats: true),
  appsQuieter('Spiel und andere Programme leiser', global: true, repeats: true),
  appsLouder('Spiel und andere Programme lauter', global: true, repeats: true),
  talk('Sprechen, solange gehalten', global: true),
  mute('Mikrofon aus und an', global: true),
  deafen('Ton und Mikrofon aus und an', global: true);

  const QuickAction(this.label, {this.global = false, this.repeats = false});

  final String label;

  /// Wirkt auch, während ein anderes Programm vorne ist.
  final bool global;

  /// Wirkt beim Gedrückthalten fortlaufend.
  final bool repeats;
}

/// Tasten fürs Sprechen. Sie gelten in jedem Anruf.
const voiceActions = [QuickAction.talk, QuickAction.mute, QuickAction.deafen];

/// Die Tasten für die Lautstärke sind anfangs frei: Sie gelten überall und
/// könnten sonst einem Spiel in die Quere kommen.
const defaultShortcuts = {
  QuickAction.soundMixer: KeyCombo('M', control: true),
  QuickAction.shareSound: KeyCombo('M', control: true, shift: true),
  QuickAction.gifs: KeyCombo('G', control: true),
};

/// Eine Taste mit Zusatztasten, zum Beispiel Strg+Alt+Pfeil hoch.
@immutable
class KeyCombo {
  const KeyCombo(
    this.key, {
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  });

  /// Schlüssel aus [_keys].
  final String key;
  final bool control;
  final bool alt;
  final bool shift;
  final bool meta;

  /// Liest, was [toString] schreibt. `null`, wenn es keine Taste ist.
  static KeyCombo? parse(Object? text) {
    if (text is! String) return null;
    final parts = text.split('+');
    final key = parts.removeLast();
    if (!_keys.containsKey(key) || parts.any((p) => !_modifiers.contains(p))) {
      return null;
    }
    final combo = KeyCombo(
      key,
      control: parts.contains('ctrl'),
      alt: parts.contains('alt'),
      shift: parts.contains('shift'),
      meta: parts.contains('meta'),
    );
    return combo.usable ? combo : null;
  }

  static const _modifiers = {'ctrl', 'alt', 'shift', 'meta'};

  /// Was gerade gedrückt ist, oder `null` bei einer Taste, die nicht geht.
  static KeyCombo? fromEvent(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final key = _keys.entries
        .where((e) => e.value.logical == event.logicalKey)
        .firstOrNull
        ?.key;
    if (key == null) return null;
    return KeyCombo(
      key,
      control: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
      meta: keyboard.isMetaPressed,
    );
  }

  /// Ob das Ereignis zur Haupttaste gehört, egal mit welchen Zusatztasten.
  bool isKeyOf(KeyEvent event) => _keys[key]!.logical == event.logicalKey;

  /// Eine einzelne Schreibtaste fiele sonst beim Tippen weg.
  bool get usable => control || alt || meta || RegExp(r'^F\d+$').hasMatch(key);

  /// Für die Anzeige.
  String get label => [
    if (control) 'Strg',
    if (alt) 'Alt',
    if (shift) 'Umschalt',
    if (meta) defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd' : 'Super',
    _keys[key]!.label ?? key,
  ].join('+');

  /// Für die Anmeldung beim Betriebssystem.
  Map<String, Object> toNative(String id) => {
    'id': id,
    'x11': _keys[key]!.x11 ?? key,
    'windows': _keys[key]!.windows,
    'control': control,
    'alt': alt,
    'shift': shift,
    'meta': meta,
  };

  @override
  String toString() => [
    if (control) 'ctrl',
    if (alt) 'alt',
    if (shift) 'shift',
    if (meta) 'meta',
    key,
  ].join('+');

  @override
  bool operator ==(Object other) =>
      other is KeyCombo && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;
}

class _Key {
  const _Key(this.logical, this.windows, {this.label, this.x11});

  final LogicalKeyboardKey logical;

  /// Virtual-Key-Code von Windows.
  final int windows;
  final String? label;

  /// Name in X11, falls er anders lautet.
  final String? x11;
}

final Map<String, _Key> _keys = {
  for (var i = 0; i < 26; i++)
    String.fromCharCode(0x41 + i): _Key(
      LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + i),
      0x41 + i,
      x11: String.fromCharCode(0x61 + i),
    ),
  for (var i = 0; i < 10; i++)
    '$i': _Key(
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i),
      0x30 + i,
    ),
  for (var i = 1; i <= 12; i++)
    'F$i': _Key(
      LogicalKeyboardKey(LogicalKeyboardKey.f1.keyId + i - 1),
      0x6F + i,
    ),
  'Up': const _Key(LogicalKeyboardKey.arrowUp, 0x26, label: 'Pfeil hoch'),
  'Down': const _Key(LogicalKeyboardKey.arrowDown, 0x28, label: 'Pfeil runter'),
  'Left': const _Key(LogicalKeyboardKey.arrowLeft, 0x25, label: 'Pfeil links'),
  'Right': const _Key(
    LogicalKeyboardKey.arrowRight,
    0x27,
    label: 'Pfeil rechts',
  ),
  'PageUp': const _Key(
    LogicalKeyboardKey.pageUp,
    0x21,
    label: 'Bild hoch',
    x11: 'Prior',
  ),
  'PageDown': const _Key(
    LogicalKeyboardKey.pageDown,
    0x22,
    label: 'Bild runter',
    x11: 'Next',
  ),
  'NumAdd': const _Key(
    LogicalKeyboardKey.numpadAdd,
    0x6B,
    label: 'Num +',
    x11: 'KP_Add',
  ),
  'NumSubtract': const _Key(
    LogicalKeyboardKey.numpadSubtract,
    0x6D,
    label: 'Num -',
    x11: 'KP_Subtract',
  ),
};
