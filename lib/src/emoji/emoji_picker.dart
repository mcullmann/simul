import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import 'emoji_text.dart';
import 'emojis.dart';

/// Reaktionen zur schnellen Auswahl.
const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// So viele zuletzt benutzte Emojis merkt sich Simul.
const maxRecentEmojis = 27;

/// Öffnet die Auswahl aller Emojis. Mit [keepOpen] bleibt sie offen, bis man
/// daneben tippt, zum Schreiben mehrerer hintereinander.
Future<void> showEmojiPicker(
  BuildContext context, {
  required ValueChanged<String> onPick,
  bool keepOpen = false,
}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (context) => Dialog(
    key: const Key('emoji-picker'),
    alignment: keepOpen ? Alignment.bottomCenter : Alignment.center,
    insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400, maxHeight: 440),
      child: EmojiPicker(
        onPick: (emoji) {
          if (!keepOpen) Navigator.pop(context);
          onPick(emoji);
        },
      ),
    ),
  ),
);

/// Merkt sich [emoji] als zuletzt benutzt.
void rememberEmoji(WidgetRef ref, String emoji) {
  final settings = ref.read(settingsProvider);
  final recent = [
    emoji,
    ...settings.recentEmojis.where((e) => e != emoji),
  ].take(maxRecentEmojis).toList();
  ref
      .read(settingsProvider.notifier)
      .change(settings.copyWith(recentEmojis: recent));
}

class EmojiPicker extends ConsumerStatefulWidget {
  const EmojiPicker({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  @override
  ConsumerState<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends ConsumerState<EmojiPicker> {
  static const _headerHeight = 34.0;
  static const _minCell = 42.0;
  static const _icons = [
    Icons.emoji_emotions_outlined,
    Icons.back_hand_outlined,
    Icons.pets_outlined,
    Icons.restaurant_outlined,
    Icons.directions_car_outlined,
    Icons.sports_soccer_outlined,
    Icons.lightbulb_outline,
    Icons.favorite_border,
    Icons.flag_outlined,
  ];

  final _search = TextEditingController();
  final _scroll = ScrollController();

  /// Beim Öffnen festgehalten: Sonst rutschte beim Auswählen alles weiter.
  late final List<String> _recent = ref.read(settingsProvider).recentEmojis;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _pick(String emoji) {
    rememberEmoji(ref, emoji);
    widget.onPick(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final tone = ref.watch(settingsProvider.select((s) => s.emojiTone));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('emoji-search'),
                  controller: _search,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Emoji suchen',
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (value) {
                    final first = searchEmojis(value).firstOrNull;
                    if (first != null) _pick(first.withTone(tone));
                  },
                ),
              ),
              PopupMenuButton<int>(
                key: const Key('emoji-tone'),
                tooltip: 'Hautton',
                initialValue: tone,
                onSelected: (value) => ref
                    .read(settingsProvider.notifier)
                    .change(
                      ref.read(settingsProvider).copyWith(emojiTone: value),
                    ),
                itemBuilder: (_) => [
                  for (var i = 0; i <= 5; i++)
                    PopupMenuItem(
                      key: Key('emoji-tone-$i'),
                      value: i,
                      child: EmojiText(
                        _hand(i),
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: EmojiText(
                    _hand(tone),
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = (box.maxWidth - 16) ~/ _minCell;
              final query = _search.text.trim();
              return query.isEmpty
                  ? _groups(skin, tone, columns, (box.maxWidth - 16) / columns)
                  : _results(skin, tone, columns, searchEmojis(query));
            },
          ),
        ),
      ],
    );
  }

  static String _hand(int tone) =>
      tone == 0 ? '👋' : '👋${String.fromCharCode(0x1F3FA + tone)}';

  Widget _results(SkinTokens skin, int tone, int columns, List<Emoji> found) =>
      found.isEmpty
      ? Center(
          child: Text(
            'Nichts gefunden',
            style: TextStyle(color: skin.textMuted),
          ),
        )
      : GridView.count(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          crossAxisCount: columns,
          children: [for (final e in found) _cell(e.withTone(tone), e.name)],
        );

  Widget _groups(SkinTokens skin, int tone, int columns, double cell) {
    final sections = [
      if (_recent.isNotEmpty)
        ('Zuletzt benutzt', Icons.schedule, _recent.length),
      for (final (i, group) in emojiGroups.indexed)
        (group.name, _icons[i], group.emojis.length),
    ];
    final shift = _recent.isEmpty ? 0 : 1;

    void jump(int section) {
      var offset = 0.0;
      for (final (_, _, count) in sections.take(section)) {
        offset += _headerHeight + (count / columns).ceil() * cell;
      }
      _scroll.jumpTo(offset.clamp(0, _scroll.position.maxScrollExtent));
    }

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 8),
            for (final (i, (name, icon, _)) in sections.indexed)
              Expanded(
                child: IconButton(
                  key: Key('emoji-group-$name'),
                  tooltip: name,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  color: skin.textMuted,
                  onPressed: () => jump(i),
                  icon: Icon(icon),
                ),
              ),
            const SizedBox(width: 8),
          ],
        ),
        Expanded(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              for (final (i, (name, _, count)) in sections.indexed) ...[
                SliverToBoxAdapter(
                  child: Container(
                    height: _headerHeight,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Text(
                      name,
                      style: TextStyle(
                        color: skin.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                    ),
                    itemCount: count,
                    itemBuilder: (_, index) {
                      if (i < shift) return _cell(_recent[index], null);
                      final emoji = emojiGroups[i - shift].emojis[index];
                      return _cell(emoji.withTone(tone), emoji.name);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(String emoji, String? name) {
    final cell = InkWell(
      key: Key('emoji-$emoji'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => _pick(emoji),
      child: Center(
        child: EmojiText(emoji, style: const TextStyle(fontSize: 25)),
      ),
    );
    return name == null
        ? cell
        : Tooltip(
            message: name,
            waitDuration: const Duration(milliseconds: 500),
            child: cell,
          );
  }
}
