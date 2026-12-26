import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/data.dart' show newKey;
import '../../plugin/kit/guard.dart';
import '../../plugin/kit/picker.dart';
import '../../plugin/kit/ui.dart';
import 'categories.dart';
import 'days.dart';
import 'listing.dart';
import 'money.dart';
import 'parts.dart';
import 'search.dart';
import 'store.dart';

/// Eine Anzeige aufgeben oder ändern. Gefragt wird nur, was zur Art passt.
class EditPage extends StatefulWidget {
  const EditPage({
    super.key,
    required this.host,
    this.ad,
    this.type,
    this.title,
    this.draft,
  });

  final PluginHost host;

  /// Fehlt bei einer neuen Anzeige.
  final Ad? ad;
  final ListingType? type;
  final String? title;

  /// Ein Entwurf, der weitergeschrieben wird.
  final Listing? draft;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late final _store = MarketStore.of(widget.host);

  /// Womit die Felder beginnen: die Anzeige oder ein Entwurf.
  late final Listing? _start = widget.ad?.listing ?? widget.draft;
  late final String _key = _start?.key ?? newKey();

  late ListingType _type = _start?.type ?? widget.type ?? ListingType.sell;
  late String? _category = _start?.category;
  late String? _part = _start?.part;
  late PriceKind _priceKind = _start?.priceKind ?? PriceKind.fixed;
  late PriceUnit? _unit = _start?.unit;
  late Condition? _condition = _start?.condition;
  late bool _pickup = _start?.pickup ?? true;
  late bool _shipping = _start?.shipping ?? false;
  late bool _trader = _start?.isTrader ?? false;
  late bool _rough = _start?.place?.postcode.isEmpty ?? false;
  late PluginPlace? _place = _start?.place ?? _store.home;
  late final _attributes = <String, Object>{...?_start?.attributes};
  late List<CardImage> _images = [...?widget.ad?.card.images];
  late String? _board = _store.boards.firstOrNull?.id;

  late final _title = TextEditingController(
    text: _start == null || _start.title == untitled
        ? widget.title ?? ''
        : _start.title,
  );
  late final _text = TextEditingController(text: _start?.text);
  late final _price = _money(_start?.cents);
  late final _deposit = _money(_start?.deposit);
  late final _postage = _money(_start?.shippingCents);
  late final _imprint = TextEditingController(text: _start?.imprint ?? '');
  late final _swapFor = TextEditingController(text: _start?.swapFor);
  bool _busy = false;
  bool _tried = false;
  bool _published = false;

  bool get _isNew => widget.ad == null;

  /// Was beim Öffnen schon lag.
  late final List<Listing> _drafts = [
    for (final draft in _store.drafts) ?Listing.parse(draft),
  ];

  static TextEditingController _money(int? cents) => TextEditingController(
    text: cents == null ? '' : euros(cents).replaceAll(' €', ''),
  );

  @override
  void dispose() {
    if (_isNew && !_published) _keepDraft();
    for (final controller in [
      _title,
      _text,
      _price,
      _deposit,
      _postage,
      _swapFor,
      _imprint,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Beim Verlassen bleibt der Text liegen. Bilder gehören nicht dazu.
  void _keepDraft() {
    final empty = _title.text.trim().isEmpty && _text.text.trim().isEmpty;
    final data = empty ? null : _listing(title: untitled).toData();
    // Erst nach dem Abbau der Seite, sonst baut sich die nächste mittendrin um.
    scheduleMicrotask(
      () => unawaited(
        data == null ? _store.removeDraft(_key) : _store.saveDraft(data),
      ),
    );
  }

  bool get _hasPrice =>
      _type != ListingType.give && _priceKind != PriceKind.onRequest;

  Listing _listing({String title = ''}) {
    final old = widget.ad?.listing;
    final category = categoryOf(_category);
    final cents = _hasPrice ? parseEuros(_price.text) : null;
    final before = old?.cents;
    return Listing(
      key: _key,
      type: _type,
      title: _title.text.trim().isEmpty ? title : _title.text.trim(),
      text: _text.text.trim(),
      category: category.id,
      part: _part,
      cents: cents,
      priceKind: _type == ListingType.give ? PriceKind.fixed : _priceKind,
      unit: _units.contains(_unit) ? _unit! : _units.first,
      // Nur eine echte Senkung zählt; wer erhöht, verliert den Hinweis.
      oldCents: cents == null || before == null || cents > before
          ? null
          : cents < before
          ? before
          : old?.oldCents,
      deposit: _type == ListingType.lend ? parseEuros(_deposit.text) : null,
      swapFor: _type == ListingType.swap ? _swapFor.text.trim() : '',
      condition: _hasCondition ? _condition : null,
      pickup: _pickup,
      shipping: _shipping,
      shippingCents: _shipping ? parseEuros(_postage.text) : null,
      place: _rough && _place != null ? roughPlace(_place!) : _place,
      attributes: {
        for (final attribute in category.attributes)
          attribute.id: ?_attributes[attribute.id],
      },
      state: old?.state ?? ListingState.open,
      booked: old?.booked ?? const [],
      isTrader: _trader,
      imprint: _trader ? _imprint.text.trim() : '',
      until:
          old?.until ??
          dayOf(DateTime.now()).add(const Duration(days: listingDays)),
    );
  }

  List<PriceUnit> get _units => switch (_type) {
    ListingType.lend => const [PriceUnit.day, PriceUnit.once],
    ListingType.help => const [PriceUnit.hour, PriceUnit.once, PriceUnit.month],
    _ when _category == 'flat' => const [PriceUnit.month, PriceUnit.once],
    _ when _category == 'jobs' => const [
      PriceUnit.hour,
      PriceUnit.month,
      PriceUnit.once,
    ],
    _ => const [PriceUnit.once],
  };

  bool get _hasCondition =>
      _type != ListingType.want &&
      _type != ListingType.help &&
      !const {'service', 'jobs', 'flat', 'tickets', 'pets'}.contains(_category);

  /// Was noch fehlt, in Worten. `null`: Es kann losgehen.
  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Gib der Anzeige einen Titel.';
    if (_category == null) return 'Wähle eine Kategorie.';
    if (_price.text.trim().isNotEmpty &&
        _hasPrice &&
        parseEuros(_price.text) == null) {
      return 'Der Preis ist kein gültiger Betrag.';
    }
    if (_type == ListingType.sell &&
        _hasPrice &&
        parseEuros(_price.text) == null) {
      return 'Nenne einen Preis oder wähle „Auf Anfrage“.';
    }
    if (_place == null) return 'Wähle einen Ort aus der Liste.';
    if (_trader && _imprint.text.trim().isEmpty) {
      return 'Gewerbliche Anbieter müssen Name, Anschrift und Kontakt nennen.';
    }
    if (_isNew && _board == null) return 'Tritt zuerst einem Markt bei.';
    return null;
  }

  Future<void> _addImages() async {
    try {
      final picked = await widget.host.pickImages();
      if (!mounted) return;
      final room = maxPictures - _images.length;
      setState(() => _images = [..._images, ...picked.take(room)]);
      if (picked.length > room) {
        showNote(context, 'Es passen höchstens $maxPictures Bilder');
      }
    } on PluginException catch (error) {
      if (mounted) showNote(context, error.message);
    }
  }

  Future<void> _submit() async {
    setState(() => _tried = true);
    final missing = _missing;
    if (missing != null) return showNote(context, missing);
    final listing = _listing();
    final personal = tooPersonal(
      [
        listing.title,
        listing.text,
        listing.swapFor,
        ...listing.attributes.values,
      ].join('\n'),
    );
    if (personal.isNotEmpty) {
      final sure = await confirm(
        context,
        title: 'Wirklich so veröffentlichen?',
        text:
            'In deiner Anzeige steht ${personal.join(' und ')}. Das kann jeder '
            'auf diesem Markt lesen und kopieren. Im Gespräch ist es besser '
            'aufgehoben.',
        action: 'Trotzdem',
      );
      if (!sure || !mounted) return;
    }
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final done = await attempt(
      context,
      () => _isNew
          ? _store.publishAd(_board!, listing, _images)
          : _store.update(widget.ad!, listing, _images),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) return;
    _published = true;
    if (_isNew) unawaited(_store.removeDraft(_key));
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _isNew ? 'Deine Anzeige ist veröffentlicht' : 'Anzeige geändert',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final category = _category == null ? null : categoryOf(_category);
    final matches = _title.text.trim().length < 3
        ? const <Ad>[]
        : counterparts(
            _listing(title: untitled),
            _store.visible,
            me: widget.host.me.id,
            max: 3,
          );
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Anzeige aufgeben' : 'Anzeige bearbeiten'),
      ),
      bottomNavigationBar: BottomActions(
        primary: FilledButton(
          key: const Key('market-publish'),
          onPressed: _busy ? null : _submit,
          child: Text(_isNew ? 'Veröffentlichen' : 'Speichern'),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            sideMargin(box.maxWidth, 680),
            8,
            sideMargin(box.maxWidth, 680),
            32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              if (widget.draft != null)
                const Notice(
                  text: 'Das ist dein Entwurf. Bilder musst du neu auswählen.',
                )
              else if (_isNew && _drafts.isNotEmpty)
                Notice(
                  text: _drafts.length == 1
                      ? 'Du hast einen Entwurf liegen.'
                      : 'Du hast ${_drafts.length} Entwürfe liegen, alle unter '
                            '„Meine“.',
                  actions: [
                    TextButton(
                      key: const Key('market-continue-draft'),
                      onPressed: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              EditPage(host: widget.host, draft: _drafts.first),
                        ),
                      ),
                      child: const Text('Entwurf weiterschreiben'),
                    ),
                  ],
                ),
              _choice(
                'Was möchtest du?',
                ListingType.values,
                _type,
                (t) => t.verb,
                (t) {
                  _type = t!;
                  // Beim Suchen gibt es keine Preisart zu wählen.
                  if (_type.isWanted) _priceKind = PriceKind.fixed;
                },
                name: 'type',
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('market-title'),
                controller: _title,
                maxLength: maxTitle,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: _type.isWanted ? 'Was suchst du?' : 'Titel',
                  errorText: _tried && _title.text.trim().isEmpty
                      ? 'Fehlt noch'
                      : null,
                ),
              ),
              if (matches.isNotEmpty) _matches(matches),
              if (_type != ListingType.want) ...[
                const Heading('Bilder'),
                _pictures(skin),
              ],
              const SizedBox(height: 18),
              if (category == null) ?_suggestion(),
              _choice('Kategorie', categories, category, (c) => c.label, (c) {
                _category = c!.id;
                _part = null;
                _attributes.clear();
              }, name: 'category'),
              if (category != null && category.parts.isNotEmpty) ...[
                const SizedBox(height: 12),
                _choice(
                  'Art',
                  category.parts.keys.toList(),
                  _part,
                  (p) => category.parts[p]!,
                  (p) => _part = p,
                  name: 'part',
                  none: 'Keine Angabe',
                ),
              ],
              if (_type != ListingType.give) ..._priceFields(),
              if (_type == ListingType.swap) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _swapFor,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Wogegen tauschst du?',
                  ),
                ),
              ],
              if (_hasCondition) ...[
                const SizedBox(height: 12),
                _choice(
                  'Zustand',
                  Condition.values,
                  _condition,
                  (c) => c.label,
                  (c) => _condition = c,
                  name: 'condition',
                  none: 'Keine Angabe',
                ),
              ],
              if (category != null && category.attributes.isNotEmpty) ...[
                const Heading('Einzelheiten'),
                for (final attribute in category.attributes)
                  Padding(
                    key: ValueKey('${category.id}-${attribute.id}'),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _attribute(attribute),
                  ),
              ],
              const Heading('Beschreibung'),
              TextField(
                key: const Key('market-text'),
                controller: _text,
                minLines: 4,
                maxLines: 14,
                maxLength: maxText,
                decoration: const InputDecoration(
                  hintText: 'Was sollte man wissen, bevor man schreibt?',
                ),
              ),
              const Heading('Ort und Übergabe'),
              PlaceField(
                host: widget.host,
                value: _place,
                onChanged: (place) => setState(() => _place = place),
              ),
              const SizedBox(height: 6),
              Text(
                _rough
                    ? 'Zu sehen ist nur der Name des Orts. Die Entfernung wird '
                          'für andere ungenauer.'
                    : 'Zu sehen ist nur das Postleitzahlgebiet, nie deine '
                          'Adresse.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
              SwitchListTile(
                key: const Key('market-rough'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Postleitzahl weglassen'),
                value: _rough,
                onChanged: (v) => setState(() {
                  _rough = v;
                  // Sie wurde nie gespeichert, also neu wählen.
                  if (!v && (_place?.postcode.isEmpty ?? false)) _place = null;
                }),
              ),
              if (_type != ListingType.help) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Abholung'),
                  value: _pickup,
                  onChanged: (v) => setState(() => _pickup = v),
                ),
                SwitchListTile(
                  key: const Key('market-shipping'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Versand'),
                  value: _shipping,
                  onChanged: (v) => setState(() => _shipping = v),
                ),
              ],
              if (_shipping && _type != ListingType.want)
                _amount(_postage, 'Versandkosten'),
              const Heading('Anbieter'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gewerblich'),
                subtitle: const Text(
                  'Wer regelmäßig mit Gewinn verkauft, muss das angeben.',
                ),
                value: _trader,
                onChanged: (v) => setState(() => _trader = v),
              ),
              if (_trader)
                TextField(
                  key: const Key('market-imprint'),
                  controller: _imprint,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: maxImprint,
                  decoration: const InputDecoration(
                    labelText: 'Name, Anschrift und Kontakt',
                    helperText:
                        'Für alle lesbar. Ob weitere Angaben nötig sind, etwa '
                        'zum Widerruf, hängt von deinem Geschäft ab.',
                    helperMaxLines: 3,
                  ),
                ),
              if (_isNew && _store.boards.length > 1) ...[
                const Heading('Markt'),
                _choice(
                  'Veröffentlichen auf',
                  _store.boards,
                  _store.boards.where((b) => b.id == _board).firstOrNull,
                  (b) => b.name,
                  (b) => _board = b!.id,
                  name: 'board',
                ),
              ],
              if (_store.boards.any(
                (b) => b.id == _board && b.access != BoardAccess.open,
              ))
                const Text(
                  'Auf diesem Markt lesen nur Mitglieder mit. Wer später '
                  'dazukommt, sieht deine Anzeige erst, wenn du sie neu '
                  'einstellst.',
                ),
              const SizedBox(height: 14),
              Text(
                _isNew
                    ? 'Deine Anzeige läuft $listingDays Tage. Neu einstellen '
                          'kannst du sie jederzeit, sonst löscht Simul sie '
                          'einige Zeit danach.'
                    : 'Zu sehen bis ${showDay(widget.ad!.until)}.',
                style: TextStyle(color: skin.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _priceFields() {
    final kinds = [
      for (final kind in PriceKind.values)
        if (_type != ListingType.want || kind != PriceKind.onRequest) kind,
    ];
    return [
      Heading(_type.isWanted ? 'Was darf es kosten?' : 'Preis'),
      if (!_type.isWanted) ...[
        _choice(
          'Preisart',
          kinds,
          _priceKind,
          (k) => k.label,
          (k) => _priceKind = k!,
          name: 'price-kind',
        ),
        const SizedBox(height: 12),
      ],
      if (_hasPrice)
        _amount(_price, switch (_type) {
          ListingType.want => 'Höchstpreis (freiwillig)',
          ListingType.lend || ListingType.help => 'Leer heißt kostenlos',
          ListingType.swap => 'Wert (freiwillig)',
          _ => 'Preis',
        }, key: 'market-price'),
      if (_hasPrice) ?_usual(),
      if (_hasPrice && _units.length > 1) ...[
        const SizedBox(height: 12),
        _choice(
          'Abrechnung',
          _units,
          _units.contains(_unit) ? _unit : _units.first,
          (u) => u.label,
          (u) => _unit = u!,
          name: 'unit',
        ),
      ],
      if (_type == ListingType.lend) ...[
        const SizedBox(height: 12),
        _amount(_deposit, 'Kaution (freiwillig)'),
      ],
    ];
  }

  Widget? _suggestion() {
    final found = suggestCategory(_title.text, _store.visible);
    if (found == null) return null;
    final (:category, :part) = found;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ActionChip(
          key: const Key('market-suggested'),
          avatar: Icon(category.icon, size: 18),
          label: Text(
            ['Vorschlag: ${category.label}', ?category.parts[part]].join(', '),
          ),
          onPressed: () => setState(() {
            _category = category.id;
            _part = part;
            _attributes.clear();
          }),
        ),
      ),
    );
  }

  Widget? _usual() {
    if (_category == null || _title.text.trim().length < 3) return null;
    final usual = usualPrice(_listing(title: untitled), _store.visible);
    if (usual == null) return null;
    final (:from, :to, :count) = usual;
    return Padding(
      key: const Key('market-usual'),
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        'Ähnliche Anzeigen: ${from == to ? euros(from) : '${euros(from)} bis '
                  '${euros(to)}'} ($count auf deinen Märkten)',
        style: TextStyle(color: context.skin.textMuted, fontSize: 13),
      ),
    );
  }

  Widget _amount(
    TextEditingController controller,
    String label, {
    String? key,
  }) => TextField(
    key: key == null ? null : Key(key),
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: label,
      suffixText: '€',
      errorText:
          controller.text.trim().isEmpty || parseEuros(controller.text) != null
          ? null
          : 'So nicht lesbar, zum Beispiel 12,50',
    ),
  );

  Widget _attribute(Attribute attribute) {
    final value = _attributes[attribute.id];
    if (attribute.isChoice) {
      return _choice(
        attribute.label,
        attribute.options,
        value,
        (o) => o,
        (o) => o == null
            ? _attributes.remove(attribute.id)
            : _attributes[attribute.id] = o,
        name: attribute.id,
        none: 'Keine Angabe',
      );
    }
    return TextFormField(
      key: Key('market-attribute-${attribute.id}'),
      initialValue: '${value ?? ''}'.replaceAll('.', ','),
      keyboardType: attribute.isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      onChanged: (text) {
        final Object? given = attribute.isNumber
            ? num.tryParse(text.trim().replaceAll(',', '.'))
            : text.trim();
        if (given == null || given == '') {
          _attributes.remove(attribute.id);
        } else {
          _attributes[attribute.id] = given;
        }
      },
      decoration: InputDecoration(
        labelText: attribute.label,
        suffixText: attribute.unit.isEmpty ? null : attribute.unit,
      ),
    );
  }

  Widget _choice<T extends Object>(
    String label,
    List<T> values,
    Object? chosen,
    String Function(T) show,
    void Function(T?) set, {
    required String name,
    String? none,
  }) => KeyedSubtree(
    key: Key('market-$name'),
    child: Picker<T>(
      label: label,
      values: values,
      value: chosen is T ? chosen : null,
      show: show,
      none: none,
      onChanged: (value) => setState(() => set(value)),
    ),
  );

  Widget _matches(List<Ad> matches) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _type.isWanted ? 'Passende Angebote:' : 'Passende Gesuche:',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      for (final match in matches)
        AdLine(host: widget.host, ad: match, note: match.card.sender.name),
    ],
  );

  Widget _pictures(SkinTokens skin) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, image) in _images.indexed)
            _Picture(
              host: widget.host,
              image: image,
              isFirst: i == 0,
              onDrop: (moved) => setState(() {
                final to = _images.indexOf(image);
                _images = [..._images]
                  ..remove(moved)
                  ..insert(to, moved);
              }),
              onFirst: () => setState(
                () => _images = [
                  image,
                  for (final other in _images)
                    if (other != image) other,
                ],
              ),
              onRemove: () => setState(
                () => _images = [
                  for (final other in _images)
                    if (other != image) other,
                ],
              ),
            ),
          if (_images.length < maxPictures)
            SizedBox.square(
              dimension: 104,
              child: OutlinedButton(
                key: const Key('market-add-picture'),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(skin.controlRadius),
                  ),
                ),
                onPressed: _addImages,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_a_photo_outlined),
                    SizedBox(height: 4),
                    Text('Bild'),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        'Aufnahmeort und Kameradaten entfernt Simul. Tippe ein Bild an, damit '
        'es vorn steht, oder halte und ziehe es an seinen Platz.',
        style: TextStyle(color: skin.textMuted, fontSize: 13),
      ),
    ],
  );
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.host,
    required this.image,
    required this.isFirst,
    required this.onFirst,
    required this.onDrop,
    required this.onRemove,
  });

  final PluginHost host;
  final CardImage image;
  final bool isFirst;
  final VoidCallback onFirst;

  /// Ein anderes Bild wurde hier abgelegt.
  final ValueChanged<CardImage> onDrop;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => DragTarget<CardImage>(
    onWillAcceptWithDetails: (details) => details.data != image,
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (context, over, _) => LongPressDraggable<CardImage>(
      data: image,
      feedback: Opacity(opacity: .85, child: _frame(context)),
      childWhenDragging: Opacity(opacity: .3, child: _frame(context)),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: over.isEmpty
              ? null
              : Border.all(color: context.skin.accent, width: 3),
          borderRadius: BorderRadius.circular(context.skin.controlRadius),
        ),
        child: _frame(context),
      ),
    ),
  );

  Widget _frame(BuildContext context) {
    final skin = context.skin;
    return SizedBox.square(
      dimension: 104,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(skin.controlRadius),
            child: InkWell(
              onTap: onFirst,
              child: switch (image) {
                PluginImage() && final sent => host.picture(sent),
                NewImage(:final bytes) => Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 312,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: skin.surfaceRaised,
                    child: const Icon(Icons.broken_image_outlined),
                  ),
                ),
              },
            ),
          ),
          if (isFirst)
            Positioned(
              left: 0,
              bottom: 0,
              child: Container(
                color: skin.accent,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  'Titelbild',
                  style: TextStyle(color: skin.onAccent, fontSize: 11),
                ),
              ),
            ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton.filledTonal(
              tooltip: 'Bild entfernen',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}
