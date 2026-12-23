/// `1234567` Cent werden zu `12.345,67 €`.
String euros(int cents) {
  final whole = (cents.abs() ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
  final rest = (cents.abs() % 100).toString().padLeft(2, '0');
  return '${cents < 0 ? '−' : ''}$grouped,$rest €';
}

/// Liest einen eingetippten Betrag und liefert Cent, oder `null`, wenn er
/// nicht eindeutig ist. Komma und Punkt trennen Cent ab, wenn genau ein oder
/// zwei Ziffern folgen; Punkte vor drei Ziffern gliedern Tausender.
int? parseEuros(String text) {
  final value = text.replaceAll('€', '').replaceAll(RegExp(r'\s'), '');
  final match = RegExp(r'^(\d{1,7}|\d{1,3}(?:\.\d{3})+)(?:[,.](\d{1,2}))?$')
      .firstMatch(value);
  if (match == null) return null;
  final whole = int.parse(match[1]!.replaceAll('.', ''));
  final cents = whole * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  return cents > 0 && cents <= 100000000 ? cents : null;
}
