/// Eine Menge wie „500 g“ oder „2 Dosen“. Was sich nicht als Zahl lesen lässt,
/// bleibt Text.
class Amount {
  const Amount(this.number, this.unit, {this.low});

  final double number;

  /// Bei „3-4“ die kleinere Zahl.
  final double? low;

  /// So geschrieben, wie sie angezeigt wird. Leer: Stück.
  final String unit;

  /// Schreibweisen, die dasselbe meinen. Die erste wird angezeigt, die zweite
  /// bei genau einem.
  static const _units = [
    ['kg', 'kg', 'kilo'],
    ['g', 'g', 'gr', 'gramm'],
    ['l', 'l', 'liter'],
    ['ml', 'ml'],
    ['cl', 'cl'],
    ['EL', 'EL'],
    ['TL', 'TL'],
    ['x', 'x', 'mal'],
    ['Stück', 'Stück', 'stk', 'st'],
    ['Packungen', 'Packung', 'pck', 'pkg'],
    ['Päckchen', 'Päckchen'],
    ['Dosen', 'Dose'],
    ['Flaschen', 'Flasche'],
    ['Gläser', 'Glas'],
    ['Becher', 'Becher'],
    ['Beutel', 'Beutel'],
    ['Tüten', 'Tüte'],
    ['Tuben', 'Tube'],
    ['Tafeln', 'Tafel'],
    ['Rollen', 'Rolle'],
    ['Netze', 'Netz'],
    ['Kisten', 'Kiste', 'kasten', 'kästen'],
    ['Bund', 'Bund'],
    ['Köpfe', 'Kopf'],
    ['Zehen', 'Zehe'],
    ['Scheiben', 'Scheibe'],
    ['Würfel', 'Würfel'],
    ['Prisen', 'Prise'],
  ];

  static final _names = {
    for (final unit in _units)
      for (final name in unit) name.toLowerCase(): unit.first,
  };

  static const _fractions = {
    '½': 0.5,
    '¼': 0.25,
    '¾': 0.75,
    '⅓': 1 / 3,
    '⅔': 2 / 3,
    '⅛': 0.125,
  };

  static const _sign = '[½¼¾⅓⅔⅛]';

  /// „2“, „1,5“, „1/2“, „1 1/2“, „1½“ und „½“.
  static const _single =
      '\\d+\\s+\\d/[1-9]\\d?|\\d+\\s*$_sign|'
      '\\d+(?:[.,]\\d+|\\s*/\\s*[1-9]\\d*)?|$_sign';

  /// Dazu „3-4“ und „ca. 500“.
  static const _number =
      '(?:(?:ca\\.?|etwa)\\s*)?(?:$_single)(?:\\s*[-–]\\s*(?:$_single))?';

  /// Namen, die mit einer Zahl beginnen.
  static const _brands = {'7 up'};

  /// Mit Einheit darf die Menge auch hinten stehen: „Milch 2 l“.
  static final _behind = RegExp(
    '^(\\S.*?),?\\s+((?:$_number)\\s*'
    '(?:${(_names.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})'
    '\\.?)\$',
    caseSensitive: false,
    unicode: true,
  );

  static final _split = () {
    // Lange Namen zuerst, sonst gewinnt „g“ gegen „gramm“.
    final names = _names.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      '^((?:$_number)\\s*(?:(?:${names.join('|')})\\.?)?)\\s+(\\S.*)\$',
      caseSensitive: false,
      unicode: true,
    );
  }();

  static final _whole = RegExp(
    '^($_number)\\s*([a-zäöüß]*)\\.?\$',
    caseSensitive: false,
    unicode: true,
  );

  /// Trennt eine Menge vom Rest: „2 kg Mehl“, „3x Milch“, „500g Hack“.
  static (String, String) split(String text) {
    final whole = text.trim();
    if (_brands.contains(whole.toLowerCase())) return ('', whole);
    if (_split.firstMatch(whole) case final match?) {
      return (match[1]!.trim(), match[2]!);
    }
    final match = _behind.firstMatch(whole);
    return match == null ? ('', whole) : (match[2]!.trim(), match[1]!);
  }

  static Amount? parse(String text) {
    final match = _whole.firstMatch(text.trim());
    if (match == null) return null;
    final unit = match[2]!.toLowerCase();
    if (unit.isNotEmpty && !_names.containsKey(unit)) return null;
    final range = match[1]!
        .replaceFirst(RegExp(r'^(?:ca\.?|etwa)\s*', caseSensitive: false), '')
        .split(RegExp('[-–]'));
    final (low, number) = (_read(range.first), _read(range.last));
    if (low == null || number == null) return null;
    return Amount(number, _names[unit] ?? '', low: low < number ? low : null);
  }

  static double? _read(String text) {
    final trimmed = text.trim();
    for (final MapEntry(:key, :value) in _fractions.entries) {
      if (!trimmed.endsWith(key)) continue;
      final whole = trimmed.substring(0, trimmed.length - 1).trim();
      return value + (whole.isEmpty ? 0 : double.parse(whole));
    }
    final match = RegExp(r'^(?:(\d+)\s+)?(\d+)\s*/\s*(\d+)$')
        .firstMatch(trimmed);
    if (match == null) return double.tryParse(trimmed.replaceAll(',', '.'));
    final bottom = double.parse(match[3]!);
    return bottom == 0
        ? null
        : double.parse(match[1] ?? '0') + double.parse(match[2]!) / bottom;
  }

  /// Gewicht in Gramm und Rauminhalt in Millilitern lassen sich umrechnen.
  static const _base = {
    'kg': ('g', 1000),
    'g': ('g', 1),
    'l': ('ml', 1000),
    'cl': ('ml', 10),
    'ml': ('ml', 1),
    'x': ('', 1),
    'Stück': ('', 1),
  };

  Amount get _inBase => switch (_base[unit]) {
    (final base, final factor) => Amount(
      number * factor,
      base,
      low: low == null ? null : low! * factor,
    ),
    null => this,
  };

  /// `null`: Das lässt sich nicht zusammenzählen.
  Amount? plus(Amount other) {
    final (mine, theirs) = unit == other.unit
        ? (this, other)
        : (_inBase, other._inBase);
    if (mine.unit != theirs.unit) return null;
    return Amount(
      mine.number + theirs.number,
      mine.unit,
      low: mine.low == null && theirs.low == null
          ? null
          : (mine.low ?? mine.number) + (theirs.low ?? theirs.number),
    );
  }

  Amount times(double factor) =>
      Amount(number * factor, unit, low: low == null ? null : low! * factor);

  /// Zwei Angaben zusammen: „500 g“ und „1 kg“ ergeben „1,5 kg“, „2 Dosen“ und
  /// „300 g“ bleiben nebeneinander stehen.
  static String join(String a, String b) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    final sum = switch ((parse(a), parse(b))) {
      (final a?, final b?) => a.plus(b),
      _ => null,
    };
    return sum?.toString() ?? '$a + $b';
  }

  /// Rechnet die Menge vor einer Zutat um. Ohne Zahl bleibt sie, wie sie ist.
  static String scale(String thing, double factor) {
    if (factor == 1) return thing;
    final (amount, rest) = split(thing);
    final scaled = parse(amount)?.times(factor);
    return scaled == null ? thing : '$scaled $rest';
  }

  @override
  String toString() {
    final (scale, name) = switch (unit) {
      'g' when number >= 1000 => (1000, 'kg'),
      'ml' when number >= 1000 => (1000, 'l'),
      _ => (1, unit),
    };
    final value = number / scale;
    final text = [
      if (low case final low?) _show(low / scale, name),
      _show(value, name),
    ].join('-');
    if (name.isEmpty) return text;
    final forms = _units.firstWhere((u) => u.first == name);
    return '$text${name == 'x' ? '' : ' '}'
        '${value <= 1 && low == null ? forms[1] : name}';
  }

  static String _show(double value, String unit) {
    final weighed = const {'g', 'ml'}.contains(unit);
    if (!weighed) {
      final whole = value.floor();
      for (final (part, text) in const [(1 / 3, '1/3'), (2 / 3, '2/3')]) {
        if ((value - whole - part).abs() < 0.0005) {
          return whole == 0 ? text : '$whole $text';
        }
      }
    }
    // Gramm und Milliliter genau nach Rezept abzuwiegen lohnt nicht.
    final text = value.toStringAsFixed(weighed && value >= 10 ? 0 : 2);
    return text.contains('.')
        ? text.replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',')
        : text;
  }
}
