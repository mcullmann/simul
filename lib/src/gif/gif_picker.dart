import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/dialogs.dart';
import '../core/file_service.dart';
import '../skin/skin.dart';
import 'gif_key_dialog.dart';
import 'gif_service.dart';
import 'own_stickers.dart';

/// Was jemand in der Auswahl angetippt hat.
sealed class GifChoice {
  const GifChoice();
}

class HitChoice extends GifChoice {
  const HitChoice(this.kind, this.hit);

  final GifKind kind;
  final GifHit hit;
}

class OwnChoice extends GifChoice {
  const OwnChoice(this.sticker);

  final OwnSticker sticker;
}

/// Öffnet die Suche. `null`: nichts gewählt.
Future<GifChoice?> showGifPicker(BuildContext context) => showDialog<GifChoice>(
  context: context,
  barrierColor: Colors.black26,
  builder: (_) => Dialog(
    key: const Key('gif-picker'),
    alignment: Alignment.bottomCenter,
    insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 520),
      child: const _GifPicker(),
    ),
  ),
);

enum _Tab {
  gifs('GIFs', GifKind.gif),
  stickers('Sticker', GifKind.sticker),
  own('Eigene', null);

  const _Tab(this.label, this.kind);

  final String label;
  final GifKind? kind;
}

class _GifPicker extends ConsumerStatefulWidget {
  const _GifPicker();

  @override
  ConsumerState<_GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends ConsumerState<_GifPicker> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  Timer? _typing;

  _Tab _tab = _Tab.gifs;
  List<GifHit> _hits = const [];
  int _page = 0;
  bool _hasNext = false;
  bool _loading = false;
  GifException? _error;

  /// Zählt die Suchen, damit eine späte Antwort keine neuere verdrängt.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300) _more();
    });
    _restart();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _restart() {
    _run++;
    setState(() {
      _hits = const [];
      _page = 0;
      _hasNext = true;
      _loading = false;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _more();
  }

  Future<void> _more() async {
    final kind = _tab.kind;
    if (kind == null || _loading || !_hasNext || _error != null) return;
    final run = _run;
    setState(() => _loading = true);
    try {
      final page = await ref
          .read(gifServiceProvider)
          .search(kind, _query.text, page: _page + 1);
      if (!mounted || run != _run) return;
      setState(() {
        final known = {for (final hit in _hits) hit.id};
        _hits = [..._hits, ...page.hits.where((h) => known.add(h.id))];
        _page++;
        _hasNext = page.hasNext;
        _loading = false;
      });
    } on GifException catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: SegmentedButton<_Tab>(
            showSelectedIcon: false,
            segments: [
              for (final tab in _Tab.values)
                ButtonSegment(
                  value: tab,
                  label: Text(tab.label, key: Key('gif-tab-${tab.name}')),
                ),
            ],
            selected: {_tab},
            onSelectionChanged: (value) {
              _tab = value.single;
              _restart();
            },
          ),
        ),
        if (_tab != _Tab.own)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              key: const Key('gif-search'),
              controller: _query,
              autofocus: true,
              onChanged: (_) {
                _typing?.cancel();
                _typing = Timer(const Duration(milliseconds: 450), _restart);
              },
              decoration: const InputDecoration(
                // Diesen Wortlaut verlangt KLIPY.
                hintText: 'Search KLIPY',
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 20),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Expanded(child: _tab == _Tab.own ? const _OwnGrid() : _results(skin)),
        if (_tab != _Tab.own)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Powered by KLIPY',
              style: TextStyle(color: skin.textMuted, fontSize: 11),
            ),
          ),
      ],
    );
  }

  Widget _results(SkinTokens skin) {
    if (_error case final error?) {
      return _Hint(
        text: error.message,
        action: error.badKey ? 'Schlüssel eintragen' : 'Noch einmal',
        onAction: () async {
          if (error.badKey && !await showGifKeyDialog(context)) return;
          if (mounted) _restart();
        },
      );
    }
    if (_hits.isEmpty) {
      return _loading
          ? const Center(child: CircularProgressIndicator())
          : const _Hint(text: 'Nichts gefunden');
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemCount: _hits.length,
      itemBuilder: (context, i) => _HitTile(
        hit: _hits[i],
        sticker: _tab == _Tab.stickers,
        onTap: () => Navigator.pop(context, HitChoice(_tab.kind!, _hits[i])),
      ),
    );
  }
}

class _HitTile extends ConsumerWidget {
  const _HitTile({
    required this.hit,
    required this.sticker,
    required this.onTap,
  });

  final GifHit hit;
  final bool sticker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Tile(
    key: Key('gif-${hit.id}'),
    label: hit.title,
    onTap: onTap,
    child: switch (ref.watch(gifPreviewProvider(hit.preview))) {
      AsyncData(:final value) => Image.memory(
        value,
        fit: sticker ? BoxFit.contain : BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
      ),
      AsyncError() => const Icon(Icons.broken_image_outlined),
      _ => const SizedBox.shrink(),
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          color: skin.surfaceRaised,
          borderRadius: BorderRadius.circular(skin.controlRadius.clamp(0, 10)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            onSecondaryTap: onLongPress,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _OwnGrid extends ConsumerStatefulWidget {
  const _OwnGrid();

  @override
  ConsumerState<_OwnGrid> createState() => _OwnGridState();
}

class _OwnGridState extends ConsumerState<_OwnGrid> {
  bool _refused = false;

  Future<void> _add() async {
    final files = await ref.read(fileServiceProvider).pickFiles();
    if (files.isEmpty || !mounted) return;
    final refused = await ref.read(ownStickersProvider.notifier).add(files);
    if (mounted) setState(() => _refused = refused > 0);
  }

  Future<void> _remove(OwnSticker sticker) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Sticker löschen?',
      text:
          '„${sticker.name}“ verschwindet von diesem Gerät. Schon '
          'gesendete bleiben im Chat.',
      action: 'Löschen',
    );
    if (!confirmed || !mounted) return;
    await ref.read(ownStickersProvider.notifier).remove(sticker);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final own = ref.watch(ownStickersProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            _refused
                ? 'Es gehen nur PNG, GIF, WebP und JPEG bis 2 MB. Der Rest '
                      'fehlt.'
                : own.isEmpty
                ? 'Füge eigene Bilder als Sticker hinzu. Sie bleiben auf '
                      'diesem Gerät, bis du sie sendest.'
                : 'Zum Löschen lange drücken oder rechts klicken.',
            key: const Key('own-sticker-note'),
            style: TextStyle(
              color: _refused ? skin.danger : skin.textMuted,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          child: GridView.extent(
            maxCrossAxisExtent: 120,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              _Tile(
                key: const Key('own-sticker-add'),
                label: 'Bild als Sticker hinzufügen',
                onTap: _add,
                child: const Icon(Icons.add_photo_alternate_outlined, size: 32),
              ),
              for (final sticker in own)
                _Tile(
                  key: Key('own-sticker-${sticker.name}'),
                  label: sticker.name,
                  onTap: () => Navigator.pop(context, OwnChoice(sticker)),
                  onLongPress: () => _remove(sticker),
                  child: Image.file(sticker.file, fit: BoxFit.contain),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.skin.textMuted),
          ),
          if (action != null)
            TextButton(
              key: const Key('gif-retry'),
              onPressed: onAction,
              child: Text(action!),
            ),
        ],
      ),
    ),
  );
}
