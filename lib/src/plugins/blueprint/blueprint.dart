import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';

/// So beginnt jede id aus einer Datei. Mitgelieferte Bereiche heißen nie so.
const blueprintPrefix = 'x-';

/// Symbole, die eine Datei nennen darf.
const blueprintIcons = <String, IconData>{
  'animal': Icons.pets_outlined,
  'art': Icons.palette_outlined,
  'baby': Icons.child_friendly_outlined,
  'bicycle': Icons.pedal_bike_outlined,
  'board': Icons.dashboard_outlined,
  'book': Icons.menu_book_outlined,
  'camera': Icons.photo_camera_outlined,
  'car': Icons.directions_car_outlined,
  'clothes': Icons.checkroom_outlined,
  'computer': Icons.computer_outlined,
  'event': Icons.event_outlined,
  'food': Icons.restaurant_outlined,
  'game': Icons.sports_esports_outlined,
  'garden': Icons.yard_outlined,
  'gift': Icons.card_giftcard_outlined,
  'health': Icons.medical_services_outlined,
  'heart': Icons.favorite_border,
  'help': Icons.volunteer_activism_outlined,
  'hiking': Icons.hiking_outlined,
  'home': Icons.home_outlined,
  'idea': Icons.lightbulb_outline,
  'key': Icons.key_outlined,
  'label': Icons.label_outline,
  'map': Icons.map_outlined,
  'money': Icons.payments_outlined,
  'music': Icons.music_note_outlined,
  'people': Icons.people_outline,
  'plant': Icons.local_florist_outlined,
  'school': Icons.school_outlined,
  'search': Icons.search,
  'sport': Icons.sports_soccer_outlined,
  'swap': Icons.swap_horiz,
  'theatre': Icons.theater_comedy_outlined,
  'tool': Icons.handyman_outlined,
  'travel': Icons.luggage_outlined,
  'work': Icons.work_outline,
};

enum FieldType { text, long, number, choice, choices, yesno, date, place }

/// Eine Angabe in einem Formular.
class BlueprintField {
  const BlueprintField({
    required this.id,
    required this.label,
    required this.type,
    this.hint = '',
    this.required = false,
    this.filter = false,
    this.options = const [],
    this.unit = '',
    this.min,
    this.max,
    this.showIf,
  });

  final String id;
  final String label;
  final FieldType type;
  final String hint;
  final bool required;

  /// Danach lässt sich die Liste eingrenzen.
  final bool filter;
  final List<String> options;
  final String unit;
  final num? min;
  final num? max;

  /// Nur zeigen, wenn die Angabe in diesem Feld eine davon ist.
  final (String, List<Object>)? showIf;

  int get maxLength => max?.toInt() ?? (type == FieldType.long ? 1500 : 80);
}

/// Ein Vorschlag im Gespräch, den der andere annimmt oder ablehnt.
class BlueprintProposal {
  const BlueprintProposal({
    required this.id,
    required this.label,
    required this.icon,
    required this.fields,
    required this.accept,
    required this.decline,
  });

  final String id;
  final String label;
  final IconData icon;
  final List<BlueprintField> fields;
  final String accept;
  final String decline;
}

/// Ein Bereich, wie ihn eine Datei beschreibt. Das sind nur Angaben, kein
/// Programm: Was damit geschieht, bestimmt allein Simul.
class Blueprint {
  const Blueprint({
    required this.id,
    required this.name,
    required this.tagline,
    required this.icon,
    required this.color,
    required this.group,
    required this.author,
    required this.discreet,
    required this.calls,
    required this.boardOne,
    required this.boardMany,
    required this.access,
    required this.entryOne,
    required this.entryMany,
    required this.newEntry,
    required this.days,
    required this.images,
    required this.fields,
    required this.title,
    required this.facts,
    required this.status,
    required this.contact,
    required this.contactHint,
    required this.proposals,
  });

  final String id;
  final String name;
  final String tagline;
  final IconData icon;
  final Color color;
  final PluginGroup group;
  final String author;
  final bool discreet;
  final bool calls;

  /// Wie eine Tafel hier heißt, etwa „Straße“ und „Straßen“.
  final String boardOne;
  final String boardMany;
  final List<BoardAccess> access;

  final String entryOne;
  final String entryMany;
  final String newEntry;

  /// So lange steht ein Eintrag.
  final int days;
  final int images;
  final List<BlueprintField> fields;

  /// Das Feld, das als Überschrift dient.
  final String title;

  /// Felder für die Zeile darunter.
  final List<String> facts;

  /// Stände, zwischen denen der Besitzer wechselt. Der erste gilt anfangs.
  final List<String> status;
  final String contact;
  final String contactHint;
  final List<BlueprintProposal> proposals;

  BlueprintField field(String id) => fields.firstWhere((f) => f.id == id);

  /// Liest den Inhalt einer Datei. Gründe stehen auf Deutsch in der
  /// [FormatException].
  factory Blueprint.fromJson(Map<String, dynamic> json) {
    final read = _Reader(json, '');
    final format = read.number('format', 1, 99);
    if (format == null) throw const FormatException('„format“ fehlt.');
    if (format != 1) {
      throw FormatException(
        'Format $format kennt diese Fassung von Simul nicht.',
      );
    }
    final id = read.text('id', 40, required: true);
    if (!RegExp(r'^x-[a-z0-9][a-z0-9-]*$').hasMatch(id)) {
      throw const FormatException(
        '„id“ beginnt mit „x-“ und besteht aus Kleinbuchstaben, Ziffern und '
        'Bindestrichen.',
      );
    }
    final entry = read.child('entry', required: true)!;
    final boards = read.child('boards');
    final contact = read.child('contact');
    final fields = _fields(entry, 'fields', 24);
    if (fields.isEmpty) throw const FormatException('„entry.fields“ ist leer.');
    final ids = {for (final f in fields) f.id: f};
    final title = entry.text('title', 40, required: true);
    if (ids[title]?.type != FieldType.text || !ids[title]!.required) {
      throw const FormatException(
        '„entry.title“ muss ein Feld der Art „text“ mit „required“ nennen.',
      );
    }
    if (ids[title]!.showIf != null) {
      throw const FormatException(
        'Das Feld für „title“ braucht kein „showIf“.',
      );
    }
    final facts = entry.texts('facts', 4, 40);
    for (final fact in facts) {
      if (!ids.containsKey(fact)) {
        throw FormatException(
          '„entry.facts“ nennt das unbekannte Feld „$fact“.',
        );
      }
    }
    final result = Blueprint(
      id: id,
      name: read.text('name', 24, required: true),
      tagline: read.text('tagline', 90, required: true),
      icon: read.icon('icon', Icons.dashboard_outlined),
      color: read.color('color', const Color(0xFF4A6470)),
      group: read.one('group', PluginGroup.values, PluginGroup.together),
      author: read.text('author', 60),
      discreet: read.flag('discreet'),
      calls: read.flag('calls'),
      boardOne: boards?.text('one', 24) ?? '',
      boardMany: boards?.text('many', 24) ?? '',
      access: boards?.many('access', BoardAccess.values) ?? const [],
      entryOne: entry.text('one', 24, required: true),
      entryMany: entry.text('many', 24, required: true),
      newEntry: entry.text('new', 32),
      days: entry.number('days', 1, 365)?.toInt() ?? 60,
      images: entry.number('images', 0, 10)?.toInt() ?? 0,
      fields: fields,
      title: title,
      facts: facts,
      status: entry.texts('status', 6, 24),
      contact: contact?.text('label', 24) ?? '',
      contactHint: contact?.text('hint', 120) ?? '',
      proposals: [
        for (final (index, one) in read.children('proposals', 5).indexed)
          _proposal(one, index),
      ],
    );
    final names = {for (final p in result.proposals) p.id};
    if (names.length != result.proposals.length) {
      throw const FormatException('Zwei Vorschläge haben dieselbe „id“.');
    }
    for (final part in [read, entry, ?boards, ?contact]) {
      part.close();
    }
    return result._withWords();
  }

  /// Ergänzt, was die Datei offen lässt.
  Blueprint _withWords() => Blueprint(
    id: id,
    name: name,
    tagline: tagline,
    icon: icon,
    color: color,
    group: group,
    author: author,
    discreet: discreet,
    calls: calls,
    boardOne: boardOne.isEmpty ? 'Tafel' : boardOne,
    boardMany: boardMany.isEmpty ? 'Tafeln' : boardMany,
    access: access.isEmpty
        ? const [BoardAccess.closed, BoardAccess.sealed]
        : access,
    entryOne: entryOne,
    entryMany: entryMany,
    newEntry: newEntry.isEmpty ? 'Eintrag anlegen' : newEntry,
    days: days,
    images: images,
    fields: fields,
    title: title,
    facts: facts,
    status: status,
    contact: contact.isEmpty ? 'Schreiben' : contact,
    contactHint: contactHint,
    proposals: proposals,
  );

  static BlueprintProposal _proposal(_Reader read, int index) {
    final result = BlueprintProposal(
      id: read.id('id'),
      label: read.text('label', 32, required: true),
      icon: read.icon('icon', Icons.event_outlined),
      fields: _fields(read, 'fields', 8),
      accept: read.text('accept', 24, fallback: 'Annehmen'),
      decline: read.text('decline', 24, fallback: 'Ablehnen'),
    );
    read.close();
    return result;
  }

  static List<BlueprintField> _fields(_Reader parent, String key, int max) {
    final result = <BlueprintField>[];
    for (final read in parent.children(key, max)) {
      final id = read.id('id');
      BlueprintField? earlier(String id) =>
          result.where((f) => f.id == id).firstOrNull;
      if (earlier(id) != null) {
        throw FormatException('Das Feld „$id“ gibt es zweimal.');
      }
      final type = read.one('type', FieldType.values, FieldType.text);
      final options = read.texts('options', 40, 40);
      final chooses = type == FieldType.choice || type == FieldType.choices;
      if (chooses && options.length < 2) {
        throw FormatException(
          'Das Feld „$id“ braucht mindestens zwei „options“.',
        );
      }
      if (!chooses && options.isNotEmpty) {
        throw FormatException('Zum Feld „$id“ passen keine „options“.');
      }
      (String, List<Object>)? showIf;
      if (read.child('showIf') case final rule?) {
        final other = rule.id('field');
        final field = earlier(other);
        if (field == null) {
          throw FormatException(
            '„showIf“ bei „$id“ muss ein Feld nennen, das davor steht.',
          );
        }
        final values = rule.values('is');
        final fits = switch (field.type) {
          FieldType.choice ||
          FieldType.choices => values.every(field.options.contains),
          FieldType.yesno => values.every((v) => v is bool),
          _ => false,
        };
        if (values.isEmpty || !fits) {
          throw FormatException(
            '„showIf“ bei „$id“ nennt etwas, das man bei „$other“ nicht wählen '
            'kann.',
          );
        }
        showIf = (other, values);
        rule.close();
      }
      final text = type == FieldType.text || type == FieldType.long;
      final limit = type == FieldType.long ? 4000 : 200;
      final field = BlueprintField(
        id: id,
        label: read.text('label', 60, required: true),
        type: type,
        hint: read.text('hint', 160),
        required: read.flag('required'),
        filter: read.flag('filter'),
        options: options,
        unit: read.text('unit', 12),
        min: text ? null : read.number('min', -1e9, 1e9),
        max: text
            ? read.number('max', 1, limit)
            : read.number('max', -1e9, 1e9),
        showIf: showIf,
      );
      if (field.filter && (text || type == FieldType.date)) {
        throw FormatException('Nach „$id“ lässt sich nicht filtern.');
      }
      read.close();
      result.add(field);
    }
    return result;
  }
}

/// Liest ein Objekt der Datei und merkt sich, was es darin kennt. [close] meldet
/// den Rest: Ein Tippfehler soll nicht still übergangen werden.
class _Reader {
  _Reader(this._json, this._where);

  final Map<String, dynamic> _json;

  /// Steht vor jedem Namen in Meldungen, etwa `entry.`.
  final String _where;
  final _known = <String>{};

  Object? _take(String key) {
    _known.add(key);
    return _json[key];
  }

  Never _wrong(String key, String expected) =>
      throw FormatException('„$_where$key“ muss $expected sein.');

  String text(
    String key,
    int max, {
    bool required = false,
    String fallback = '',
  }) {
    final value = _take(key);
    if (value == null) {
      if (required) throw FormatException('„$_where$key“ fehlt.');
      return fallback;
    }
    if (value is! String ||
        value.trim().isEmpty ||
        value.contains('\n') ||
        value.trim().length > max) {
      _wrong(key, 'ein Text mit höchstens $max Zeichen in einer Zeile');
    }
    return value.trim();
  }

  String id(String key) {
    final value = text(key, 24, required: true);
    if (!RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(value)) {
      _wrong(key, 'ein Wort aus Kleinbuchstaben, Ziffern und Strichen');
    }
    return value;
  }

  bool flag(String key) => switch (_take(key)) {
    null => false,
    final bool value => value,
    _ => _wrong(key, 'true oder false'),
  };

  num? number(String key, num min, num max) => switch (_take(key)) {
    null => null,
    final num value when value >= min && value <= max => value,
    _ => _wrong(key, 'eine Zahl von $min bis $max'),
  };

  T one<T extends Enum>(String key, List<T> values, T fallback) {
    final value = _take(key);
    if (value == null) return fallback;
    return values.where((v) => v.name == value).firstOrNull ??
        _wrong(key, 'eins davon: ${values.map((v) => v.name).join(', ')}');
  }

  List<T> many<T extends Enum>(String key, List<T> values) => [
    for (final name in texts(key, values.length, 40))
      values.where((v) => v.name == name).firstOrNull ??
          _wrong(key, 'eine Liste aus ${values.map((v) => v.name).join(', ')}'),
  ];

  List<Object> values(String key) => switch (_take(key)) {
    final List<dynamic> list
        when list.length <= 40 && list.every((v) => v is String || v is bool) =>
      list.cast<Object>(),
    _ => _wrong(key, 'eine Liste'),
  };

  List<String> texts(String key, int count, int max) {
    final value = _take(key);
    if (value == null) return const [];
    if (value is! List ||
        value.length > count ||
        !value.every(
          (v) => v is String && v.trim().isNotEmpty && v.length <= max,
        )) {
      _wrong(key, 'eine Liste mit höchstens $count kurzen Texten');
    }
    final result = [for (final v in value) (v as String).trim()];
    if (result.toSet().length != result.length) {
      throw FormatException('„$_where$key“ enthält etwas doppelt.');
    }
    return result;
  }

  IconData icon(String key, IconData fallback) {
    final name = text(key, 24);
    if (name.isEmpty) return fallback;
    return blueprintIcons[name] ??
        (throw FormatException(
          'Das Symbol „$name“ gibt es nicht. Möglich sind: '
          '${blueprintIcons.keys.join(', ')}.',
        ));
  }

  Color color(String key, Color fallback) {
    final value = text(key, 7);
    if (value.isEmpty) return fallback;
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
      _wrong(key, 'eine Farbe wie "#4A6470"');
    }
    return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
  }

  _Reader? child(String key, {bool required = false}) => switch (_take(key)) {
    null when !required => null,
    final Map<String, dynamic> value => _Reader(value, '$_where$key.'),
    _ => _wrong(key, 'ein Objekt in geschweiften Klammern'),
  };

  List<_Reader> children(String key, int max) {
    final value = _take(key);
    if (value == null) return const [];
    if (value is! List ||
        value.length > max ||
        !value.every((v) => v is Map<String, dynamic>)) {
      _wrong(key, 'eine Liste mit höchstens $max Objekten');
    }
    return [
      for (final (index, one) in value.indexed)
        _Reader(one as Map<String, dynamic>, '$_where$key[${index + 1}].'),
    ];
  }

  void close() {
    final unknown = _json.keys.where((k) => !_known.contains(k)).firstOrNull;
    if (unknown != null) {
      throw FormatException('„$_where$unknown“ kennt Simul nicht.');
    }
  }
}
