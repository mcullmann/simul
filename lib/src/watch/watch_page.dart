import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/format.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../plugin/host.dart' show localName;
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../together/program.dart' show Json;
import '../together/together.dart';
import 'watch.dart';
import 'watch_player.dart';

/// Ab dieser Abweichung springt der Spieler. Kleinere Sprünge stören mehr als
/// sie nützen.
const _maxDrift = Duration(milliseconds: 700);

/// Im Stand ist ein Sprung nicht zu hören. Ganz genau trifft kein Spieler.
const _stillDrift = Duration(milliseconds: 250);

/// Zeigt eine Vorführung und hält den eigenen Spieler an der Stelle der anderen.
class WatchPage extends ConsumerStatefulWidget {
  const WatchPage({
    super.key,
    required this.card,
    required this.title,
    required this.data,
  });

  final CardRef card;
  final String title;
  final Json data;

  @override
  ConsumerState<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends ConsumerState<WatchPage> {
  late final MessengerCore _core;
  late final Timer _tick;

  WatchPlayer? _player;

  /// Welches Stück im Spieler liegt oder gerade geladen wird.
  int? _item;

  /// Eigene Dateien je Stück.
  final _paths = <int, String>{};
  String? _error;
  bool _playing = false;
  bool _syncing = false;
  bool _wide = false;

  /// Das Stück, dessen Ende dieses Gerät schon gemeldet hat.
  int? _ended;

  /// Während jemand am Regler zieht.
  double? _dragged;

  @override
  void initState() {
    super.initState();
    _core = ref.read(coreProvider);
    unawaited(_tell({'here': true}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
      unawaited(_sync());
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    unawaited(_player?.dispose());
    // Über den Kern: Nach dem Schließen gibt es hier kein `ref` mehr.
    unawaited(
      _core
          .sendMove(widget.card.roomId, widget.card.eventId, '{"here":false}')
          .then<void>((_) {}, onError: (_) {}),
    );
    super.dispose();
  }

  WatchState _state() => WatchState.read(
    widget.data,
    programMoves(ref.read(movesProvider(widget.card)).value),
  );

  DateTime _now() => ref.read(serverClockProvider).now();

  /// Anwesenheit ist nicht wichtig genug für eine Fehlermeldung.
  Future<void> _tell(Json data) async {
    try {
      await sendMove(ref, widget.card, data);
    } on CoreException {
      // Ohne Netz schaut man eben allein.
    }
  }

  Future<void> _press({
    required int item,
    required bool play,
    required Duration at,
    int? from,
  }) => tryCore(
    context,
    () => sendMove(ref, widget.card, {
      'item': item,
      'play': play,
      'at': at.inMilliseconds,
      'from': ?from,
    }),
  );

  Future<void> _open(int item) async {
    final old = _player;
    setState(() {
      _item = item;
      _player = null;
      _playing = false;
      _error = null;
    });
    await old?.dispose();
    if (!mounted) return;
    final what = _state().items[item];
    final path = _paths[item];
    if (what.eventId == null && path == null) return;
    try {
      final player = await openWatchPlayer(
        ref,
        widget.card.roomId,
        what,
        path: path,
      );
      if (!mounted || _item != item) return await player.dispose();
      setState(() => _player = player);
      unawaited(_tell({'here': true, 'ready': item}));
      await _sync();
    } catch (error) {
      if (mounted && _item == item) {
        setState(() => _error = watchError(error, what));
      }
    }
  }

  /// Bringt den Spieler dahin, wo alle sind.
  Future<void> _sync() async {
    if (_syncing || !mounted) return;
    final state = _state();
    if (state.items.isEmpty) return;
    if (state.item != _item) return _open(state.item);
    final player = _player;
    if (player == null) return;
    _syncing = true;
    try {
      final duration = player.duration;
      final target = state.position(_now());
      final over = duration != null && target >= duration;
      if (state.playing && over) {
        if (_playing) {
          _playing = false;
          await player.pause();
        }
        if (_ended != state.item && state.item + 1 < state.items.length) {
          _ended = state.item;
          await _press(
            item: state.item + 1,
            play: true,
            at: Duration.zero,
            from: state.item,
          );
        }
        return;
      }
      _ended = null;
      final drift = await player.position() - target;
      if (!mounted) return;
      if (drift.abs() > (state.playing ? _maxDrift : _stillDrift)) {
        await player.seek(target);
      }
      if (state.playing != _playing) {
        _playing = state.playing;
        await (state.playing ? player.play() : player.pause());
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = watchError(error, state.items[state.item]));
      }
    } finally {
      _syncing = false;
    }
  }

  Future<void> _choose(int item) async {
    final picked = await ref.read(fileServiceProvider).pickFiles();
    if (picked.isEmpty || !mounted) return;
    _paths[item] = picked.first.path;
    await _open(item);
  }

  Future<void> _call() async {
    try {
      await ref.read(callProvider.notifier).start(widget.card.roomId);
    } on CallException catch (error) {
      if (mounted) showNote(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final moves = ref.watch(movesProvider(widget.card)).value;
    if (moves != null) ref.watch(serverClockProvider).onMoves(moves);
    ref.listen(movesProvider(widget.card), (_, _) => unawaited(_sync()));
    final state = _state();
    if (state.items.isEmpty) return const SizedBox.shrink();
    final item = state.items[state.item];
    if (_wide && _player?.picture != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: Center(child: _player!.picture)),
              Material(
                color: skin.surface,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _controls(state),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(title: EmojiText(widget.title)),
      body: PageList(
        width: 900,
        children: [
          _stage(state, item),
          const SizedBox(height: 12),
          EmojiText(
            item.name,
            style: TextStyle(
              color: skin.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          _controls(state),
          const SizedBox(height: 8),
          _people(state),
          if (state.items.length > 1) ...[
            const Heading('Reihenfolge'),
            for (final (i, entry) in state.items.indexed)
              Panel(
                key: Key('watch-item-$i'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                onTap: () => _press(item: i, play: true, at: Duration.zero),
                child: Row(
                  children: [
                    Icon(
                      i == state.item
                          ? Icons.equalizer
                          : entry.video
                          ? Icons.movie_outlined
                          : Icons.music_note_outlined,
                      size: 20,
                      color: i == state.item ? skin.accent : skin.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: EmojiText(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.text),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _stage(WatchState state, WatchItem item) {
    final skin = context.skin;
    final picture = _player?.picture;
    final missing = item.eventId == null && !_paths.containsKey(state.item);
    final Widget inside;
    if (_error != null || missing) {
      inside = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error ?? 'Öffne „${item.name}“ auf deinem Gerät',
              key: const Key('watch-message'),
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.text),
            ),
            if (item.eventId == null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('watch-choose'),
                onPressed: () => _choose(state.item),
                child: const Text('Datei wählen'),
              ),
            ],
          ],
        ),
      );
    } else if (_player == null) {
      inside = const CircularProgressIndicator();
    } else {
      inside =
          picture ??
          Icon(Icons.headphones_outlined, size: 48, color: skin.textMuted);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(skin.cardRadius),
      child: Container(
        constraints: const BoxConstraints(minHeight: 180, maxHeight: 460),
        color: picture == null ? skin.surface : Colors.black,
        alignment: Alignment.center,
        child: inside,
      ),
    );
  }

  Widget _controls(WatchState state) {
    final skin = context.skin;
    final duration = _player?.duration;
    final position = state.position(_now());
    final max = duration?.inMilliseconds.toDouble() ?? 0;
    final value = (_dragged ?? position.inMilliseconds.toDouble())
        .clamp(0, max)
        .toDouble();
    return Row(
      children: [
        IconButton(
          key: const Key('watch-play'),
          tooltip: state.playing ? 'Für alle anhalten' : 'Für alle abspielen',
          iconSize: 32,
          color: skin.accent,
          onPressed: _player == null
              ? null
              : () => _press(
                  item: state.item,
                  play: !state.playing,
                  at: duration != null && position >= duration
                      ? Duration.zero
                      : position,
                ),
          icon: Icon(
            state.playing
                ? Icons.pause_circle_outline
                : Icons.play_circle_outline,
          ),
        ),
        Expanded(
          child: Slider(
            key: const Key('watch-slider'),
            value: value,
            max: max,
            onChanged: max == 0 ? null : (v) => setState(() => _dragged = v),
            onChangeEnd: (v) {
              _dragged = null;
              unawaited(
                _press(
                  item: state.item,
                  play: state.playing,
                  at: Duration(milliseconds: v.round()),
                ),
              );
            },
          ),
        ),
        Text(
          duration == null
              ? length(position)
              : '${length(Duration(milliseconds: value.round()))} / '
                    '${length(duration)}',
          style: TextStyle(color: skin.textMuted, fontSize: 13),
        ),
        if (_player?.picture != null)
          IconButton(
            key: const Key('watch-wide'),
            tooltip: _wide ? 'Verkleinern' : 'Groß zeigen',
            color: skin.textMuted,
            onPressed: () => setState(() => _wide = !_wide),
            icon: Icon(_wide ? Icons.fullscreen_exit : Icons.fullscreen),
          ),
      ],
    );
  }

  Widget _people(WatchState state) {
    final skin = context.skin;
    final members = {
      for (final m
          in ref.watch(membersProvider(widget.card.roomId)).value ??
              const <MemberInfo>[])
        m.userId: m.name,
    };
    final talking = ref.watch(callProvider)?.roomId == widget.card.roomId;
    final running =
        ref.watch(roomProvider(widget.card.roomId))?.hasCall ?? false;
    return Panel(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  state.here.isEmpty
                      ? 'Gerade ist niemand da'
                      : 'Da: ${state.here.keys.map((u) => members[u] ?? localName(u)).join(', ')}',
                  key: const Key('watch-here'),
                  style: TextStyle(color: skin.text),
                ),
                Text(
                  state.ready == state.here.length
                      ? 'Alle sind so weit'
                      : '${state.ready} von ${state.here.length} sind so weit',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (talking)
            Text('Im Gespräch', style: TextStyle(color: skin.textMuted))
          else
            OutlinedButton.icon(
              key: const Key('watch-call'),
              onPressed: _call,
              icon: const Icon(Icons.call_outlined),
              label: Text(running ? 'Mitreden' : 'Dabei reden'),
            ),
        ],
      ),
    );
  }
}
