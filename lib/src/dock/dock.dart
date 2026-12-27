import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/router.dart';
import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../community/community_providers.dart';
import '../forum/forum_home_page.dart';
import '../settings/settings.dart';
import '../ui/modules.dart';
import 'dock_state.dart';
import 'dock_window.dart';

/// Ab dieser Breite stehen Liste und Chat nebeneinander.
const _splitWidth = 760.0;

/// Heftet Simul an den Bildschirmrand, solange die Einstellungen das wollen.
/// Dort steht schmal die Liste. Öffnet man einen Chat, wächst das Fenster zur
/// Bildschirmmitte hin und schrumpft danach wieder.
class DockController {
  DockController(this._ref) {
    final window = _ref.watch(dockWindowProvider);
    if (!window.supported) return;
    _window = window..onMoved(_moved);
    // Das Menü bietet das Anheften nur an, wenn die Antwort schon da ist.
    _ref.listen(dockAbilitiesProvider, (_, _) {});

    final delegate = _ref.watch(routerProvider).routerDelegate;
    void routed() {
      final path = delegate.currentConfiguration.uri.path;
      final open = path.startsWith('/room/') || path == forumHomeLocation;
      if (open == _chatOpen) return;
      _chatOpen = open;
      _apply();
    }

    delegate.addListener(routed);
    _ref
      ..onDispose(() => delegate.removeListener(routed))
      ..listen(settingsProvider.select((s) => s.dock), (_, _) => _apply())
      ..listen(sessionProvider, (_, _) => _apply())
      ..listen(_barWidthProvider, (_, _) => _apply())
      ..listen(
        callProvider.select((call) => call?.videos.isNotEmpty ?? false),
        (_, _) => _apply(),
      );
    unawaited(
      _ref.read(settingsProvider.notifier).loaded.then((_) => _apply()),
    );
  }

  final Ref _ref;
  DockWindow? _window;
  bool _chatOpen = false;
  bool _running = false;
  bool _again = false;

  DockSettings get _settings => _ref.read(settingsProvider).dock;

  void change(DockSettings value) {
    final settings = _ref.read(settingsProvider);
    if (value == settings.dock) return;
    unawaited(
      _ref
          .read(settingsProvider.notifier)
          .change(settings.copyWith(dock: value)),
    );
  }

  void _moved(DockEdge? edge, double width) {
    if (!_ref.mounted) return;
    final docked = _ref.read(dockedProvider);
    final settings = _settings;
    if (docked == null) {
      if (edge == null || !settings.snap) return;
      change(settings.copyWith(enabled: true, edge: edge, width: width));
      return;
    }
    if (edge == null) {
      change(settings.copyWith(enabled: false));
      return;
    }
    final rest = width - _ref.read(_barWidthProvider);
    change(
      docked.expanded
          ? settings.copyWith(edge: edge, chatWidth: rest - settings.width)
          : settings.copyWith(edge: edge, width: rest),
    );
    // Das Fenster kann schmaler oder breiter sein, als erlaubt ist.
    _apply();
  }

  /// Bringt das Fenster auf den gewünschten Stand. Immer nur eines auf einmal,
  /// was sich dabei ändert, kommt danach dran.
  Future<void> _apply() async {
    _again = true;
    if (_running) return;
    _running = true;
    try {
      while (_again && _ref.mounted) {
        _again = false;
        await _step(_window!);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _step(DockWindow window) async {
    final settings = _settings;
    final signedIn = _ref.read(sessionProvider).value != null;
    final state = _ref.read(dockedProvider.notifier);
    if (!settings.enabled || !signedIn) {
      if (_ref.read(dockedProvider) == null) return;
      await window.undock();
      if (_ref.mounted) state.set(null);
      return;
    }
    final expanded =
        _chatOpen || (_ref.read(callProvider)?.videos.isNotEmpty ?? false);
    final list = settings.width + _ref.read(_barWidthProvider);
    final abilities = await _ref.read(dockAbilitiesProvider.future);
    final done =
        abilities.dock &&
        await window.dock(
          edge: settings.edge,
          reserve: settings.reserve && abilities.reserve,
          listWidth: list,
          totalWidth: expanded
              ? max(list + settings.chatWidth, _splitWidth)
              : list,
        );
    if (!_ref.mounted) return;
    state.set(
      done
          ? Docked(
              edge: settings.edge,
              listWidth: settings.width,
              expanded: expanded,
              framed: abilities.framed,
            )
          : null,
    );
  }
}

/// Platz, den die Community-Leiste neben der Liste braucht.
final _barWidthProvider = Provider<double>((ref) {
  final any = ref.watch(
    communitiesProvider.select((c) => c.value?.isNotEmpty ?? false),
  );
  if (!any) return 0;
  final id = ref.watch(activeSkinProvider.select((s) => s.layout.communityBar));
  return ref.watch(uiModulesProvider).communityBar(id).width;
});

final dockProvider = Provider<DockController>(DockController.new);
