import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'form.dart';
import 'home.dart';
import 'pictures.dart';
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
  late HomeType _type = _old?.type ?? widget.type ?? HomeType.flat;
  late PluginPlace? _place = _old?.place;
  late PluginPlace? _wishPlace = _old?.wish.place;
  late int _km = _old?.wish.km ?? 15;
  late DateTime? _from = _old?.from;
  late DateTime? _to = _old?.to;
  late Set<Feature> _features = _old?.features ?? const {};
  late Map<Habit, int> _habits = _old?.habits ?? const {};
  late bool _landlord = _old?.landlordKnows ?? false;
  late List<CardImage> _images = widget.entry?.card.images ?? const [];
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  late bool _heatingExtra = _old?.heatingExtra ?? false;
  late bool _wbs = _old?.wbs ?? false;
  late Giver? _giver = _old?.giver;
  late Set<Feature> _needs = _old?.wish.needs ?? const {};
  late EnergyProof? _proof = _old?.energy.proof;
  late String? _grade = _old?.energy.grade;
  late Heating? _heating = _old?.energy.heating;

  late final _title = TextEditingController(text: _old?.title);
  late final _text = TextEditingController(text: _old?.text);
  late final _cold = TextEditingController(text: moneyText(_old?.cold));
  late final _extra = TextEditingController(text: moneyText(_old?.extra));
  late final _deposit = TextEditingController(text: moneyText(_old?.deposit));
  late final _size = TextEditingController(text: '${_old?.size ?? ''}');
  late final _roomCount = TextEditingController(text: roomsText(_old?.rooms));
  late final _people = TextEditingController(text: '${_old?.people ?? ''}');
  late final _takeover = TextEditingController(text: moneyText(_old?.takeover));
  late final _floor = TextEditingController(text: '${_old?.floor ?? ''}');
  late final _energy = TextEditingController(
    text: '${_old?.energy.value ?? ''}',
  );
  late final _built = TextEditingController(
    text: '${_old?.energy.built ?? ''}',
  );
  late final _wishRent = TextEditingController(
    text: moneyText(_old?.wish.maxRent),
  );
  late final _wishRooms = TextEditingController(
    text: roomsText(_old?.wish.rooms),
  );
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
      _takeover,
      _floor,
      _energy,
      _built,
      _wishRent,
      _wishRooms,
      _wishSize,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  /// Ein Zimmer in einer Wohngemeinschaft gibt es selten mit
  /// Wohnberechtigungsschein.
  bool get _hasWbs =>
      _type == HomeType.flat || _type.isSeek || _type == HomeType.swap;
  bool get _hasGiver => _type == HomeType.flat || _type == HomeType.sublet;

  void _refresh([Object? _]) => setState(() {});

  static int? _once(String text) => readMoney(text, max: Home.maxOnce);
  static int? _readSize(String text) => readWhole(text, max: Home.maxSize);
  static int? _readPeople(String text) => readWhole(text, max: Home.maxPeople);
  static int? _readFloor(String text) =>
      readWhole(text, min: Home.minFloor, max: Home.maxFloor);
  static int? _readEnergy(String text) => readWhole(text, max: Energy.maxValue);
  static int? _readBuilt(String text) =>
      readWhole(text, min: Energy.minBuilt, max: Energy.maxBuilt);

  bool get _hasPeople => _type == HomeType.room || _type == HomeType.seekFlat;

  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Gib dem Eintrag eine Überschrift.';
    if (_type.hasHome) {
      if (_place == null) return 'Wähle den Ort der Wohnung aus der Liste.';
      if (isBad(_cold, readMoney) ||
          isBad(_extra, readMoney) ||
          isBad(_deposit, _once) ||
          isBad(_takeover, _once)) {
        return 'Prüfe die Beträge.';
      }
      if (readMoney(_cold.text) == null) return 'Nenne die Kaltmiete.';
      if (isBad(_size, _readSize) ||
          isBad(_roomCount, readRooms) ||
          isBad(_floor, _readFloor)) {
        return 'Prüfe Fläche, Zimmer und Stockwerk.';
      }
      if (isBad(_energy, _readEnergy) || isBad(_built, _readBuilt)) {
        return 'Prüfe Baujahr und Energiekennwert.';
      }
    }
    if (_type.hasWish) {
      if (_wishPlace == null) return 'Wähle, wo du suchst.';
      if (isBad(_wishRent, readMoney) ||
          isBad(_wishRooms, readRooms) ||
          isBad(_wishSize, _readSize)) {
        return 'Prüfe die Angaben zu dem, was du suchst.';
      }
    }
    if (_hasPeople && isBad(_people, _readPeople)) {
      return 'Prüfe die Zahl der Personen.';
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
      deposit: home(_once(_deposit.text)),
      size: home(_readSize(_size.text)),
      rooms: home(readRooms(_roomCount.text)),
      people: _hasPeople ? _readPeople(_people.text) : null,
      from: _from,
      to: _type == HomeType.swap ? null : _to,
      features: _type.hasHome ? _features : const {},
      habits: _type.shared ? _habits : const {},
      wish: _type.hasWish
          ? Wish(
              place: _wishPlace,
              km: _km,
              maxRent: readMoney(_wishRent.text),
              rooms: _type == HomeType.seek ? null : readRooms(_wishRooms.text),
              size: _readSize(_wishSize.text),
              needs: _needs,
            )
          : const Wish(),
      landlordKnows: _type == HomeType.swap && _landlord,
      heatingExtra: _type.hasHome && _heatingExtra,
      takeover: home(_once(_takeover.text)),
      floor: home(_readFloor(_floor.text)),
      wbs: _hasWbs && _wbs,
      giver: _hasGiver ? _giver : null,
      energy: _type.hasHome
          ? Energy(
              proof: _proof,
              value: _readEnergy(_energy.text),
              grade: _grade,
              heating: _heating,
              built: _readBuilt(_built.text),
            )
          : const Energy(),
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

  String get _currency => currencyOf(_place);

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

  /// Zugeklappt, weil die meisten es nicht zur Hand haben.
  Widget _energyFields() => ExpansionTile(
    key: const Key('home-energy'),
    tilePadding: EdgeInsets.zero,
    shape: const Border(),
    collapsedShape: const Border(),
    title: const Text('Energie und Baujahr'),
    subtitle: const Text(
      'Freiwillig. Vermietest du gewerblich, prüf, was du nennen musst.',
    ),
    children: [
      FormPair(
        _number('home-built', _built, 'Baujahr', ''),
        _number('home-energy-value', _energy, 'Kennwert', 'kWh/m²'),
      ),
      const SizedBox(height: 12),
      Picker(
        label: 'Heizung',
        values: Heating.values,
        value: _heating,
        show: (heating) => heating.label,
        none: 'Keine Angabe',
        onChanged: (value) => setState(() => _heating = value),
      ),
      const SizedBox(height: 12),
      Picker(
        label: 'Energieausweis',
        values: EnergyProof.values,
        value: _proof,
        show: (proof) => proof.label,
        none: 'Keine Angabe',
        onChanged: (value) => setState(() => _proof = value),
      ),
      const SizedBox(height: 12),
      Picker(
        label: 'Effizienzklasse',
        values: energyClasses,
        value: _grade,
        show: (grade) => grade,
        none: 'Keine Angabe',
        onChanged: (value) => setState(() => _grade = value),
      ),
      const SizedBox(height: 12),
    ],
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
          HomeType.flat => 'Zwei helle Zimmer mit Balkon',
          HomeType.seekFlat => 'Paar mit Kind sucht drei Zimmer',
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
        FormPair(
          _number('home-cold', _cold, 'Kaltmiete', _currency),
          _number('home-extra', _extra, 'Nebenkosten', _currency),
        ),
        SwitchListTile(
          key: const Key('home-heating-extra'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Heizung kommt noch dazu'),
          subtitle: const Text(
            'Dann steht da „ohne Heizung“ statt einer Warmmiete',
          ),
          value: _heatingExtra,
          onChanged: (value) => setState(() => _heatingExtra = value),
        ),
        FormPair(
          _number('home-deposit', _deposit, 'Kaution', _currency),
          _number(
            'home-size',
            _size,
            _type == HomeType.room ? 'Zimmergröße' : 'Fläche',
            'm²',
          ),
        ),
        if (_type == HomeType.room)
          FormPair(
            _number('home-rooms', _roomCount, 'Zimmer in der Wohnung', ''),
            _number('home-people', _people, 'Mitbewohner', ''),
          )
        else
          FormPair(
            _number('home-rooms', _roomCount, 'Zimmer', ''),
            FormText(
              key: const Key('home-floor'),
              controller: _floor,
              label: 'Stockwerk',
              helper: '0 ist das Erdgeschoss',
              maxLength: 3,
              onChanged: _refresh,
            ),
          ),
        if (_type != HomeType.room)
          _number(
            'home-takeover',
            _takeover,
            'Ablöse für Küche oder Möbel',
            _currency,
          ),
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
        PictureChoice(
          host: widget.store.host,
          images: _images,
          onChanged: (images) => setState(() => _images = images),
        ),
        const SizedBox(height: 8),
        _energyFields(),
      ],
      if (_type.hasWish) ...[
        const Heading('Was du suchst'),
        PlaceField(
          fieldKey: const Key('wish-place'),
          host: widget.store.host,
          value: _wishPlace,
          onChanged: (place) => setState(() => _wishPlace = place),
        ),
        KmSlider(value: _km, onChanged: (km) => setState(() => _km = km)),
        FormPair(
          _number(
            'wish-rent',
            _wishRent,
            'Warmmiete bis',
            currencyOf(_wishPlace),
          ),
          _number('wish-size', _wishSize, 'Fläche ab', 'm²'),
        ),
        if (_type != HomeType.seek)
          _number('wish-rooms', _wishRooms, 'Zimmer ab', ''),
        if (_type == HomeType.seekFlat)
          _number('home-people', _people, 'So viele ziehen ein', ''),
        const SizedBox(height: 14),
        Text('Muss sein', style: TextStyle(color: context.skin.textMuted)),
        const SizedBox(height: 6),
        Choices(
          values: Feature.values,
          selected: _needs.contains,
          label: (feature) => feature.label,
          keyOf: (feature) => Key('wish-${feature.name}'),
          onTap: (feature) => setState(
            () => _needs = _needs.contains(feature)
                ? ({..._needs}..remove(feature))
                : {..._needs, feature},
          ),
        ),
      ],
      if (_hasWbs)
        SwitchListTile(
          key: const Key('home-wbs'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            _type.isSeek
                ? 'Ich habe einen Wohnberechtigungsschein'
                : 'Nur mit Wohnberechtigungsschein',
          ),
          value: _wbs,
          onChanged: (value) => setState(() => _wbs = value),
        ),
      if (_hasGiver) ...[
        const Heading('Wer bietet an?'),
        Choices(
          values: Giver.values,
          selected: (giver) => giver == _giver,
          label: (giver) => giver.label,
          keyOf: (giver) => Key('giver-${giver.name}'),
          onTap: (giver) =>
              setState(() => _giver = _giver == giver ? null : giver),
        ),
      ],
      if (_type == HomeType.sublet)
        const Notice(
          icon: Icons.gavel_outlined,
          text:
              'Untervermieten geht nur, wenn dein Vermieter es erlaubt. Frag '
              'ihn, bevor du zusagst.',
        ),
      const Heading('Zeitraum'),
      DayRow(
        label: 'Ab',
        value: _from,
        now: widget.store.now,
        onChanged: (day) => setState(() => _from = day),
      ),
      if (_type != HomeType.swap)
        DayRow(
          label: 'Bis',
          value: _to,
          initial: _from,
          now: widget.store.now,
          onChanged: (day) => setState(() => _to = day),
        ),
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
        if (_old == null && _habits.isEmpty && widget.store.myHabits.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const Key('habits-again'),
              onPressed: () => setState(() => _habits = widget.store.myHabits),
              child: const Text('Aus meinem letzten Eintrag'),
            ),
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
            'Wähle Menschen danach aus, ob es passt, nicht nach Herkunft, '
            'Religion, Geschlecht, Alter, Behinderung oder sexueller '
            'Identität.',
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
