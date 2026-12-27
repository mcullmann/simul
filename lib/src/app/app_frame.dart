import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_widgets.dart';
import '../chat/chat_providers.dart';
import '../dock/dock_frame.dart';
import '../dock/dock_state.dart';
import '../home/phone_apps.dart';
import '../plugin/api.dart' show SimulPlugin;
import '../plugin/area_color.dart';
import '../plugin/areas.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';

const startLocation = '/home';

/// Ab dieser Breite steht die Leiste am Rand statt unten.
const _wideFrame = 760.0;

/// Ein Ziel der Leiste.
class _Place {
  const _Place({
    required this.id,
    required this.label,
    required this.icon,
    required this.root,
    this.color,
    this.unread = 0,
  });

  final String id;
  final String label;
  final IconData icon;

  /// Die erste Seite dieses Ziels.
  final String root;
  final Color? color;
  final int unread;
}

/// Wo man in jedem Ziel zuletzt war. Beim Wechseln geht es dort weiter.
final _lastPlacesProvider = Provider<Map<String, String>>((ref) => {});

/// Rahmen um alle Seiten nach der Anmeldung: der laufende Anruf und die Leiste
/// zum Wechseln zwischen Start, Chats und Bereichen. Ohne eingeschalteten
/// Bereich und ohne Startseite gibt es keine Leiste.
class AppFrame extends ConsumerStatefulWidget {
  const AppFrame({super.key, required this.location, required this.child});

  final Uri location;
  final Widget child;

  @override
  ConsumerState<AppFrame> createState() => _AppFrameState();
}

class _AppFrameState extends ConsumerState<AppFrame> {
  List<_Place> _places = const [];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Strg oder Cmd mit 1 bis 9 wechselt das Ziel.
  bool _onKey(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        !(keys.isControlPressed || keys.isMetaPressed) ||
        keys.isAltPressed ||
        keys.isShiftPressed) {
      return false;
    }
    final index = event.logicalKey.keyId - LogicalKeyboardKey.digit1.keyId;
    if (index < 0 || index > 8 || index >= _places.length) return false;
    // Über einem offenen Fenster wechselt nichts.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _open(_places[index]);
    return true;
  }

  String? get _roomId {
    final parts = widget.location.pathSegments;
    return parts.length == 2 && parts.first == 'room' ? parts.last : null;
  }

  String _current() {
    final parts = widget.location.pathSegments;
    if (widget.location.path == startLocation) return 'start';
    if (parts.length >= 2 && parts.first == 'area') return parts[1];
    if (_roomId case final id?) {
      return ref.read(roomProvider(id))?.area?.area ?? 'chats';
    }
    return 'chats';
  }

  void _open(_Place place) {
    final wide = MediaQuery.sizeOf(context).width >= _wideFrame;
    final last = ref.read(_lastPlacesProvider)[place.id];
    // Ein zweiter Druck führt an den Anfang. Schmale Fenster zeigen statt des
    // zuletzt offenen Chats die Liste, sonst fehlte dort die Leiste.
    final stay =
        last != null &&
        place.id != _current() &&
        (wide || !last.startsWith('/room/'));
    context.go(stay ? last : place.root);
  }

  @override
  Widget build(BuildContext context) {
    final plugins = ref.watch(enabledPluginsProvider);
    final settings = ref.watch(settingsProvider);
    final isPhoneHome = ref.watch(isPhoneHomeProvider).value ?? false;
    ref.listen(isPhoneHomeProvider, (before, now) {
      if (before?.value != false || now.value != true) return;
      ref
          .read(settingsProvider.notifier)
          .change(ref.read(settingsProvider).copyWith(opensOnStart: true));
    });
    ref.listen(homePressedProvider, (_, _) {
      Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      context.go(startLocation);
    });
    if (_roomId case final id?) {
      ref.watch(roomProvider(id).select((r) => r?.area?.area));
    }
    final current = _current();
    ref.read(_lastPlacesProvider)[current] = widget.location.toString();
    final atStart = current == 'start';
    final shown = [
      for (final plugin in plugins)
        // Wer drin ist, sieht auch einen ausgeblendeten Bereich.
        if (settings.area(plugin.id).inDock || plugin.id == current) plugin,
    ];
    final hasDock = plugins.isNotEmpty || settings.opensOnStart || atStart;
    _places = !hasDock
        ? const []
        : [
            const _Place(
              id: 'start',
              label: 'Start',
              icon: Icons.home_rounded,
              root: startLocation,
            ),
            _Place(
              id: 'chats',
              label: 'Chats',
              icon: Icons.chat_bubble_rounded,
              root: '/',
              unread: unreadIn(ref.watch(roomsProvider).value ?? const []),
            ),
            for (final plugin in shown) _placeOf(plugin),
          ];
    final wide = MediaQuery.sizeOf(context).width >= _wideFrame;
    // Im offenen Chat gehört ein schmales Fenster ganz dem Chat.
    final showDock = hasDock && (wide || _roomId == null);
    // Am Bildschirmrand bleibt die Leiste unten, sonst spränge die Liste beim
    // Aufklappen eines Chats zur Seite.
    final rail = wide && ref.watch(dockedProvider) == null;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom > 0;
    Widget body = widget.child;
    if (showDock && rail) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Dock(places: _places, current: current, onOpen: _open, rail: true),
          Expanded(child: body),
        ],
      );
    } else if (showDock && !keyboard) {
      body = Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: body,
            ),
          ),
          _Dock(places: _places, current: current, onOpen: _open),
        ],
      );
    }
    // Vom Startbildschirm führt nichts zurück, alles andere führt dorthin.
    return PopScope(
      canPop: !isPhoneHome,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !atStart) context.go(startLocation);
      },
      child: DockFrame(
        onCollapse: () =>
            context.go(current == 'chats' ? '/' : areaLocation(current)),
        child: CallHost(child: body),
      ),
    );
  }

  _Place _placeOf(SimulPlugin plugin) => _Place(
    id: plugin.id,
    label: plugin.name,
    icon: plugin.icon,
    color: areaColor(context, plugin.color),
    root: areaLocation(plugin.id),
    unread: ref.watch(areaUnreadProvider(plugin.id)),
  );
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.places,
    required this.current,
    required this.onOpen,
    this.rail = false,
  });

  final List<_Place> places;
  final String current;
  final void Function(_Place place) onOpen;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final line = BorderSide(color: skin.divider);
    final buttons = [
      for (final (index, place) in places.indexed)
        _InView(
          active: place.id == current,
          child: _DockButton(
            key: Key('place-${place.id}'),
            place: place,
            selected: place.id == current,
            rail: rail,
            hint: index < 9 ? 'Strg+${index + 1}' : null,
            onTap: () {
              HapticFeedback.selectionClick();
              onOpen(place);
            },
          ),
        ),
    ];
    if (rail) {
      return Material(
        key: const Key('dock'),
        color: skin.surface,
        shape: Border(right: line),
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: 76,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(children: buttons),
            ),
          ),
        ),
      );
    }
    return Material(
      key: const Key('dock'),
      color: skin.surface,
      shape: Border(top: line),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: LayoutBuilder(
            builder: (context, box) {
              // Mehr als fünf rollen seitlich, die sechste schaut dabei hervor.
              final width = max(
                box.maxWidth / places.length,
                min(box.maxWidth / 5.4, 96.0),
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final button in buttons)
                      SizedBox(width: width, child: button),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Rollt die Leiste so, dass das gewählte Ziel zu sehen ist.
class _InView extends StatefulWidget {
  const _InView({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_InView> createState() => _InViewState();
}

class _InViewState extends State<_InView> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _show();
  }

  @override
  void didUpdateWidget(_InView old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _show();
  }

  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
    );
  });

  @override
  Widget build(BuildContext context) => widget.child;
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.place,
    required this.selected,
    required this.rail,
    required this.hint,
    required this.onTap,
  });

  final _Place place;
  final bool selected;
  final bool rail;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final accent = place.color ?? skin.accent;
    final color = selected ? accent : skin.textMuted;
    final still = MediaQuery.disableAnimationsOf(context);
    return Tooltip(
      message: rail && hint != null ? '${place.label} ($hint)' : place.label,
      waitDuration: const Duration(milliseconds: 600),
      child: Semantics(
        selected: selected,
        button: true,
        child: InkResponse(
          onTap: onTap,
          radius: 40,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: rail ? 8 : 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: place.unread > 0,
                  backgroundColor: accent,
                  textColor: readableOn(accent),
                  label: Text(place.unread > 99 ? '99+' : '${place.unread}'),
                  child: AnimatedContainer(
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: EdgeInsets.symmetric(
                      horizontal: selected ? 16 : 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: selected ? 0.16 : 0),
                      borderRadius: BorderRadius.circular(skin.bevel ? 0 : 16),
                    ),
                    child: Icon(place.icon, size: 22, color: color),
                  ),
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      place.label,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
