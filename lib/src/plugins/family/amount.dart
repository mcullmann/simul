/// Eine Menge wie „500 g“ oder „2 Dosen“. Was sich nicht als Zahl lesen lässt,
/// bleibt Text.
class Amount {
  const Amount(this.number, this.unit);

  final double number;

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

  static const _fractions = {'½': 0.5, '¼': 0.25, '¾': 0.75};

  static const _number = r'\d+(?:[.,]\d+|\s*/\s*[1-9]\d*)?|[½¼¾]';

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
    final match = _split.firstMatch(text.trim());
    return match == null ? ('', text.trim()) : (match[1]!.trim(), match[2]!);
  }

  static Amount? parse(String text) {
    final match = _whole.firstMatch(text.trim());
    if (match == null) return null;
    final unit = match[2]!.toLowerCase();
    if (unit.isNotEmpty && !_names.containsKey(unit)) return null;
    final number = _read(match[1]!);
    return number == null ? null : Amount(number, _names[unit] ?? '');
  }

  static double? _read(String text) {
    if (_fractions[text] case final value?) return value;
    final parts = text.split('/');
    final top = double.tryParse(parts.first.trim().replaceAll(',', '.'));
    if (top == null || parts.length == 1) return top;
    final bottom = double.tryParse(parts.last.trim());
    return bottom == null || bottom == 0 ? null : top / bottom;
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

  (String, double) get _inBase => switch (_base[unit]) {
    (final base, final factor) => (base, number * factor),
    null => (unit, number),
  };

  /// `null`: Das lässt sich nicht zusammenzählen.
  Amount? plus(Amount other) {
    final ((unit, mine), (theirs, more)) = (_inBase, other._inBase);
    if (unit != theirs) return null;
    if (this.unit == other.unit) {
      return Amount(number + other.number, this.unit);
    }
    return Amount(mine + more, unit);
  }

  Amount times(double factor) => Amount(number * factor, unit);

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
    final (value, name) = switch (unit) {
      'g' when number >= 1000 => (number / 1000, 'kg'),
      'ml' when number >= 1000 => (number / 1000, 'l'),
      _ => (number, unit),
    };
    // Gramm und Milliliter genau nach Rezept abzuwiegen lohnt nicht.
    final digits = const {'g', 'ml'}.contains(name) && value >= 10 ? 0 : 2;
    var text = value.toStringAsFixed(digits);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',');
    }
    if (name.isEmpty) return text;
    final forms = _units.firstWhere((u) => u.first == name);
    return '$text${name == 'x' ? '' : ' '}${value == 1 ? forms[1] : name}';
  }
}
