import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/router.dart';
import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../lock/app_lock.dart';
import '../settings/settings.dart';
import '../sound/sound_dialog.dart';
import '../sound/sound_mixer.dart';
import 'global_hotkeys.dart';
import 'key_combo.dart';

/// Um so viel ändert ein Tastendruck die Lautstärke.
const volumeStep = 0.1;

/// Welche Tasten schon ein anderes Programm belegt.
class BlockedKeys extends Notifier<Set<QuickAction>> {
  @override
  Set<QuickAction> build() => const {};

  void report(Set<QuickAction> actions) => state = actions;
}

final blockedKeysProvider = NotifierProvider<BlockedKeys, Set<QuickAction>>(
  BlockedKeys.new,
);

/// Führt aus, was auf den Tasten liegt, in Simul und in anderen Programmen.
class QuickActions extends ConsumerStatefulWidget {
  const QuickActions({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<QuickActions> createState() => _QuickActionsState();
}

class _QuickActionsState extends ConsumerState<QuickActions>
    with WidgetsBindingObserver {
  /// Was gerade gehalten wird.
  final _held = <QuickAction>{};

  late final ProviderSubscription<Map<QuickAction, KeyCombo>> _keys;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addObserver(this);
    _keys = ref.listenManual(activeShortcutsProvider, (_, keys) async {
      // Mit den alten Tasten ginge auch deren Loslassen verloren.
      _releaseAll();
      final blocked = await ref
          .read(globalHotkeysProvider)
          .set(
            {
              for (final MapEntry(:key, :value) in keys.entries)
                if (key.global) key: value,
            },
            _press,
            onReleased: _release,
          );
      if (mounted) ref.read(blockedKeysProvider.notifier).report(blocked);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    _keys.close();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) {
      for (final action in [..._held]) {
        if (_keys.read()[action]?.isKeyOf(event) ?? true) _release(action);
      }
      return false;
    }
    final combo = KeyCombo.fromEvent(event);
    final action = _keys
        .read()
        .entries
        .where((e) => e.value == combo)
        .firstOrNull
        ?.key;
    if (action == null) return false;
    // Ein neuer Druck zählt auch, wenn das letzte Loslassen verloren ging.
    if (event is KeyDownEvent) _held.remove(action);
    _press(action);
    return true;
  }

  /// Ohne Tasten, die überall wirken, kommt das Loslassen in einem anderen
  /// Fenster nicht mehr an. Das Mikrofon darf dann nicht offen bleiben.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        !ref.read(globalHotkeysProvider).available) {
      _releaseAll();
    }
  }

  void _press(QuickAction action) {
    if (_held.add(action) || action.repeats) _run(action);
  }

  void _release(QuickAction action) {
    if (!_held.remove(action) || !mounted) return;
    if (action == QuickAction.talk) {
      ref.read(callProvider.notifier).talk(false);
    }
  }

  void _releaseAll() => [..._held].forEach(_release);

  void _run(QuickAction action) {
    if (!mounted || ref.read(sessionProvider).value == null) return;
    // Gesperrt lässt sich nur die Lautstärke ändern.
    if (!action.global && ref.read(appLockProvider).locked) return;
    // Hier oben im Baum gibt es noch keinen Navigator für Dialoge.
    final context = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (context == null) return;
    switch (action) {
      case QuickAction.soundMixer:
        toggleSoundDialog(context);
      case QuickAction.shareSound:
        chooseSharedSound(context, ref);
      case QuickAction.gifs:
        ref.read(gifRequestProvider.notifier).ask();
      case QuickAction.callQuieter:
        _changeCall(-volumeStep);
      case QuickAction.callLouder:
        _changeCall(volumeStep);
      case QuickAction.appsQuieter:
        _changeApps(-volumeStep);
      case QuickAction.appsLouder:
        _changeApps(volumeStep);
      case QuickAction.talk:
        ref.read(callProvider.notifier).talk(true);
      case QuickAction.mute:
        ref.read(callProvider.notifier).toggleMute();
      case QuickAction.deafen:
        ref.read(callProvider.notifier).toggleDeafen();
    }
  }

  void _changeCall(double by) => ref
      .read(callProvider.notifier)
      .setVolume(ref.read(settingsProvider).callVolume + by);

  Future<void> _changeApps(double by) async {
    final mixer = ref.read(soundMixerProvider);
    for (final app in await mixer.apps()) {
      await mixer.setVolume(app.id, (app.volume + by).clamp(0, 1));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Zählt hoch, sobald die Taste für GIFs gedrückt wird. Der offene Chat hört
/// darauf.
class GifRequest extends Notifier<int> {
  @override
  int build() => 0;

  void ask() => state++;
}

final gifRequestProvider = NotifierProvider<GifRequest, int>(GifRequest.new);

/// Die belegten Tasten der eingeschalteten Funktionen.
final activeShortcutsProvider = Provider<Map<QuickAction, KeyCombo>>((ref) {
  // Beim Aufnehmen einer Taste soll die alte nicht dazwischenfunken.
  if (ref.watch(recordingKeyProvider)) return const {};
  final settings = ref.watch(settingsProvider);
  return {
    for (final MapEntry(:key, :value) in settings.shortcuts.entries)
      if (key.enabledIn(settings)) key: value,
  };
});

extension QuickActionFeature on QuickAction {
  /// Ob die Funktion hinter der Taste eingeschaltet ist.
  bool enabledIn(AppSettings settings) => switch (this) {
    QuickAction.shareSound => settings.chooseSharedSound,
    QuickAction.gifs => settings.gifs,
    QuickAction.talk => settings.pushToTalk,
    QuickAction.mute || QuickAction.deafen => true,
    _ => settings.soundMixer,
  };
}

/// Wahr, während in den Einstellungen eine Taste aufgenommen wird.
class RecordingKey extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final recordingKeyProvider = NotifierProvider<RecordingKey, bool>(
  RecordingKey.new,
);
