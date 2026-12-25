import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'store.dart';

/// Einen Eintrag anlegen oder ändern. Es steht nur da, was zur Art passt.
class EditHome extends StatefulWidget {
  const EditHome({super.key, required this.store, this.entry, this.type});

  final LivingStore store;
  final Entry<Home>? entry;
  final HomeType? type;

  @override
  State<EditHome> createState() => _EditHomeState();
}

class _EditHomeState extends State<EditHome> {
  late final Home? _old = widget.entry?.value;
  late HomeType _type = _old?.type ?? widget.type ?? HomeType.room;
  late PluginPlace? _place = _old?.place;
  late PluginPlace? _wishPlace = _old?.wish.place;
  late int _km = _old?.wish.km ?? 15;
  late DateTime? _from = _old?.from;
  late DateTime? _to = _old?.to;
  late Set<Feature> _features = _old?.features ?? const {};
  late Map<Habit, int> _habits = _old?.habits ?? widget.store.myHabits;
  late bool _landlord = _old?.landlordKnows ?? false;
  late List<CardImage> _images = widget.entry?.card.images ?? const [];
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  static String _money(int? cents) =>
      cents == null ? '' : showMoney(cents).replaceAll(' €', '');
  static String _rooms(int? halves) =>
      halves == null ? '' : showRooms(halves).replaceAll(' Zimmer', '');

  late final _title = TextEditingController(text: _old?.title);
  late final _text = TextEditingController(text: _old?.text);
  late final _cold = TextEditingController(text: _money(_old?.cold));
  late final _extra = TextEditingController(text: _money(_old?.extra));
  late final _deposit = TextEditingController(text: _money(_old?.deposit));
  late final _size = TextEditingController(text: '${_old?.size ?? ''}');
  late final _roomCount = TextEditingController(text: _rooms(_old?.rooms));
  late final _people = TextEditingController(text: '${_old?.people ?? ''}');
  late final _wishRent = TextEditingController(
    text: _money(_old?.wish.maxRent),
  );
  late final _wishRooms = TextEditingController(text: _rooms(_old?.wish.rooms));
  late final _wishSize = TextEditingController(
    text: '${_old?.wish.size ?? ''}',
  );

  @override
  void dispose() {
    for (final field in [
      _title,
      _text,
      _cold,
      _extra,
      _deposit,
      _size,
      _roomCount,
      _people,
      _wishRent,
      _wishRooms,
      _wishSize,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void _refresh([Object? _]) => setState(() {});

  /// Ein Feld, in dem etwas steht, das keine Zahl ist.
  bool _bad(TextEditingController field, int? Function(String) read) =>
      field.text.trim().isNotEmpty && read(field.text) == null;

  static int? _whole(String text) => int.tryParse(text.trim());

  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Gib dem Eintrag eine Überschrift.';
    if (_type.hasHome) {
      if (_place == null) return 'Wähle den Ort der Wohnung aus der Liste.';
      if (_bad(_cold, readMoney) ||
          _bad(_extra, readMoney) ||
          _bad(_deposit, readMoney)) {
        return 'Prüfe die Beträge.';
      }
      if (readMoney(_cold.text) == null) return 'Nenne die Kaltmiete.';
      if (_bad(_size, _whole) || _bad(_roomCount, readRooms)) {
        return 'Prüfe Fläche und Zimmer.';
      }
    }
    if (_type.hasWish) {
      if (_wishPlace == null) return 'Wähle, wo du suchst.';
      if (_bad(_wishRent, readMoney) ||
          _bad(_wishRooms, readRooms) ||
          _bad(_wishSize, _whole)) {
        return 'Prüfe die Angaben zu dem, was du suchst.';
      }
    }
    if (_type == HomeType.sublet && (_from == null || _to == null)) {
      return 'Zwischenmiete braucht Anfang und Ende.';
    }
    if (_from != null && _to != null && !_to!.isAfter(_from!)) {
      return 'Das Ende liegt vor dem Anfang.';
    }
    return null;
  }

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    if (!await checkPersonal(context, '$title\n$text') || !context.mounted) {
      return false;
    }
    int? home(int? value) => _type.hasHome ? value : null;
    final entry = widget.entry;
    final made = Home(
      type: _type,
      title: title,
      text: text,
      place: _type.hasHome ? _place : null,
      cold: home(readMoney(_cold.text)),
      extra: home(readMoney(_extra.text)),
      deposit: home(readMoney(_deposit.text)),
      size: home(_whole(_size.text)),
      rooms: home(readRooms(_roomCount.text)),
      people: _type == HomeType.room ? _whole(_people.text) : null,
      from: _from,
      to: _type == HomeType.swap ? null : _to,
      features: _type.hasHome ? _features : const {},
      habits: _type.shared ? _habits : const {},
      wish: _type.hasWish
          ? Wish(
              place: _wishPlace,
              km: _km,
              maxRent: readMoney(_wishRent.text),
              rooms: _type == HomeType.swap ? readRooms(_wishRooms.text) : null,
              size: _whole(_wishSize.text),
            )
          : const Wish(),
      landlordKnows: _type == HomeType.swap && _landlord,
      until:
          _old?.until ?? widget.store.now.add(const Duration(days: Home.days)),
      reserved: _old?.reserved ?? false,
    );
    final images = _type.hasHome ? _images : const <CardImage>[];
    return attempt(
      context,
      () => entry == null
          ? widget.store.add(_board!, made, images)
          : widget.store.update(entry, made, images),
    );
  }

  Future<void> _pickDay({required bool first}) async {
    final today = dayOf(widget.store.now);
    final start = first ? _from : _to ?? _from;
    final day = await pickDay(
      context,
      now: widget.store.now,
      initial: start == null || start.isBefore(today) ? today : start,
      first: today,
      last: DateTime(today.year + 3),
    );
    if (day == null || !mounted) return;
    setState(() => first ? _from = day : _to = day);
  }

  Widget _day(String label, DateTime? value, {required bool first}) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.event_outlined),
    title: Text(label),
    subtitle: Text(value == null ? 'Offen' : showDay(value)),
    trailing: value == null
        ? null
        : IconButton(
            tooltip: 'Entfernen',
            onPressed: () => setState(() => first ? _from = null : _to = null),
            icon: const Icon(Icons.close),
          ),
    onTap: () => _pickDay(first: first),
  );

  /// Zwei schmale Felder nebeneinander.
  Widget _pair(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: 12),
      Expanded(child: b),
    ],
  );

  Widget _number(
    String key,
    TextEditingController field,
    String label,
    String suffix,
  ) => FormText(
    key: Key(key),
    controller: field,
    label: label,
    suffix: suffix,
    number: true,
    maxLength: 10,
    onChanged: _refresh,
  );

  @override
  Widget build(BuildContext context) => FormPage(
    title: _old == null ? 'Neuer Eintrag' : 'Bearbeiten',
    action: _old == null ? 'Veröffentlichen' : 'Speichern',
    missing: _missing,
    onSave: _save,
    children: [
      if (_old == null) ...[
        Choices(
          values: HomeType.values,
          selected: (type) => type == _type,
          label: (type) => type.label,
          icon: (type) => type.icon,
          keyOf: (type) => Key('home-type-${type.name}'),
          onTap: (type) => setState(() => _type = type),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _type.hint,
            style: TextStyle(color: context.skin.textMuted),
          ),
        ),
      ],
      FormText(
        key: const Key('home-title'),
        controller: _title,
        label: 'Überschrift',
        hint: switch (_type) {
          HomeType.room => 'Helles Zimmer in Dreier-WG',
          HomeType.seek => 'Auszubildende sucht ruhiges Zimmer',
          HomeType.sublet => 'Zwei Zimmer von April bis Juli',
          HomeType.swap => 'Drei Zimmer Altstadt gegen etwas Kleineres',
        },
        maxLength: Home.maxTitle,
        onChanged: _refresh,
      ),
      FormText(
        controller: _text,
        label: 'Beschreibung',
        maxLength: Home.maxText,
        lines: 10,
      ),
      if (_type.hasHome) ...[
        Heading(_type == HomeType.swap ? 'Deine Wohnung' : 'Die Wohnung'),
        PlaceField(
          fieldKey: const Key('home-place'),
          host: widget.store.host,
          value: _place,
          onChanged: (place) => setState(() => _place = place),
        ),
        _pair(
          _number('home-cold', _cold, 'Kaltmiete', '€'),
          _number('home-extra', _extra, 'Nebenkosten', '€'),
        ),
        _pair(
          _number('home-deposit', _deposit, 'Kaution', '€'),
          _number(
            'home-size',
            _size,
            _type == HomeType.room ? 'Zimmergröße' : 'Fläche',
            'm²',
          ),
        ),
        if (_type == HomeType.room)
          _pair(
            _number('home-rooms', _roomCount, 'Zimmer in der Wohnung', ''),
            _number('home-people', _people, 'Mitbewohner', ''),
          )
        else
          _number('home-rooms', _roomCount, 'Zimmer', ''),
        const SizedBox(height: 14),
        Choices(
          values: Feature.values,
          selected: _features.contains,
          label: (feature) => feature.label,
          onTap: (feature) => setState(
            () => _features = _features.contains(feature)
                ? ({..._features}..remove(feature))
                : {..._features, feature},
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => attempt(context, () async {
                final picked = await widget.store.host.pickImages();
                if (picked.isNotEmpty && mounted) {
                  setState(
                    () => _images = [..._images, ...picked].take(15).toList(),
                  );
                }
              }),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(
                _images.isEmpty ? 'Bilder' : 'Bilder: ${_images.length}',
              ),
            ),
            if (_images.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _images = const []),
                child: const Text('Alle entfernen'),
              ),
          ],
        ),
      ],
      if (_type.hasWish) ...[
        const Heading('Was du suchst'),
        PlaceField(
          fieldKey: const Key('wish-place'),
          host: widget.store.host,
          value: _wishPlace,
          onChanged: (place) => setState(() => _wishPlace = place),
        ),
        const SizedBox(height: 12),
        Text('Im Umkreis von $_km km'),
        Slider(
          min: 1,
          max: 100,
          value: _km.toDouble().clamp(1, 100),
          onChanged: (km) => setState(() => _km = km.round()),
        ),
        _pair(
          _number('wish-rent', _wishRent, 'Höchste Warmmiete', '€'),
          _number('wish-size', _wishSize, 'Mindestens', 'm²'),
        ),
        if (_type == HomeType.swap)
          _number('wish-rooms', _wishRooms, 'Mindestens Zimmer', ''),
      ],
      const Heading('Zeitraum'),
      _day('Ab', _from, first: true),
      if (_type != HomeType.swap) _day('Bis', _to, first: false),
      if (_type == HomeType.swap)
        SwitchListTile(
          key: const Key('home-landlord'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Mein Vermieter weiß Bescheid'),
          subtitle: const Text('Ohne seine Zustimmung ist kein Tausch möglich'),
          value: _landlord,
          onChanged: (value) => setState(() => _landlord = value),
        ),
      if (_type.shared) ...[
        const Heading(
          'So wohnst du gern',
          hint:
              'Freiwillig. Andere sehen deine Antworten und können '
              'vergleichen.',
        ),
        for (final habit in Habit.values)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  habit.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Choices(
                  values: habit.answers.indexed,
                  selected: (answer) => _habits[habit] == answer.$1,
                  label: (answer) => answer.$2,
                  keyOf: (answer) => Key('habit-${habit.name}-${answer.$1}'),
                  onTap: (answer) => setState(
                    () => _habits = _habits[habit] == answer.$1
                        ? ({..._habits}..remove(habit))
                        : {..._habits, habit: answer.$1},
                  ),
                ),
              ],
            ),
          ),
      ],
      const SizedBox(height: 12),
      const Notice(
        text:
            'Wähle Menschen nach dem Zusammenleben aus, nicht nach Herkunft, '
            'Religion oder Behinderung.',
      ),
      if (_old == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'Auf welchem Wohnbrett?',
          onChanged: (id) => setState(() => _board = id),
        ),
    ],
  );
}
