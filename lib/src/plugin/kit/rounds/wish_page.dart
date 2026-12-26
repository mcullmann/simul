import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'area.dart';
import 'filter.dart';
import 'round.dart';
import 'store.dart';

/// Ein Gesuch aufgeben: Themen, Zeiten, Umkreis und was das Plugin ergänzt.
class EditWishPage extends StatefulWidget {
  const EditWishPage({
    super.key,
    required this.area,
    required this.store,
    this.entry,
    this.extra,
    this.textHint = '',
  });

  final RoundArea area;
  final RoundStore store;
  final Entry<Wish>? entry;
  final String textHint;

  /// Eigene Felder. Sie schreiben in [Wish.more].
  final List<Widget> Function(
    Map<String, dynamic> more,
    Set<String> topics,
    VoidCallback changed,
  )?
  extra;

  @override
  State<EditWishPage> createState() => _EditWishPageState();
}

class _EditWishPageState extends State<EditWishPage> {
  late final Wish? _old = widget.entry?.value;
  late final _topics = {...?_old?.topics};
  late final _times = {...?_old?.times};
  late final _more = {...?_old?.more.cast<String, dynamic>()};
  late final _text = TextEditingController(text: _old?.text);
  late PluginPlace? _place = _old?.place;
  late int _radius = _old?.radius ?? 25;
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _toggle<T>(Set<T> set, T value) => setState(() {
    if (!set.remove(value)) set.add(value);
  });

  Future<bool> _save(BuildContext context) async {
    final text = _text.text.trim();
    final written = [text, ...widget.area.openTexts(_more)].join('\n');
    if (!await checkPersonal(context, written) || !context.mounted) {
      return false;
    }
    final wish = Wish(
      topics: _topics.toList(),
      times: _times,
      text: text,
      place: _place,
      radius: _radius,
      until: widget.store.now.add(Wish.life),
      more: _more,
    );
    return attempt(
      context,
      () =>
          widget.store.seek(_board!, wish, text: widget.area.wishAsText(wish)),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.entry == null ? widget.area.wishLabel : 'Gesuch bearbeiten',
    action: widget.entry == null ? 'Veröffentlichen' : 'Speichern',
    missing: _topics.isEmpty ? 'Wähle mindestens ein Thema.' : null,
    onSave: _save,
    children: [
      if (widget.entry == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'Wo',
          onChanged: (id) => setState(() => _board = id),
        ),
      const Heading('Worauf hast du Lust?'),
      Choices(
        values: widget.area.topics.keys,
        selected: _topics.contains,
        label: widget.area.topicName,
        keyOf: (topic) => Key('wish-$topic'),
        onTap: (topic) => _toggle(_topics, topic),
      ),
      ...?widget.extra?.call(_more, _topics, () => setState(() {})),
      const Heading('Wann kannst du?', hint: 'Ohne Auswahl passt alles.'),
      Choices(
        values: DayPart.values,
        selected: _times.contains,
        label: (time) => time.label,
        keyOf: (time) => Key('wish-${time.name}'),
        onTap: (time) => _toggle(_times, time),
      ),
      const Heading('Umkreis'),
      PlaceField(
        host: widget.store.host,
        value: _place,
        onChanged: (place) => setState(() => _place = place),
      ),
      if (_place != null) ...[
        const SizedBox(height: 10),
        RadiusChoice(
          value: _radius,
          onChanged: (radius) => setState(() => _radius = radius),
        ),
      ],
      const Heading('Zu dir'),
      FormText(
        key: const Key('wish-text'),
        controller: _text,
        label: 'Ein, zwei Sätze (freiwillig)',
        hint: widget.textHint,
        lines: 4,
        maxLength: Wish.maxText,
      ),
      const SizedBox(height: 14),
      Text(
        'Dein Gesuch steht ${Wish.life.inDays} Tage. Wer etwas Passendes '
        'anbietet, kann dich einladen.',
        style: TextStyle(color: context.skin.textMuted, fontSize: 13),
      ),
    ],
  );
}
