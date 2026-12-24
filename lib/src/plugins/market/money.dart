/// Höchster Betrag, den eine Anzeige oder ein Angebot nennen kann, in Cent.
const maxCents = 9999999900;

/// `125050` wird zu `1.250,50 €`, volle Euro stehen ohne Nachkommastellen.
String euros(int cents) {
  final whole = '${cents ~/ 100}'.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
  final rest = cents % 100;
  return rest == 0 ? '$whole €' : '$whole,${'$rest'.padLeft(2, '0')} €';
}

/// Liest einen getippten Betrag wie `1.250,50`, `12.5` oder `80 €`. `null`: kein
/// gültiger Betrag.
int? parseEuros(String text) {
  var clean = text.replaceAll(RegExp(r'[\s€]'), '');
  if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d{1,2})?$').hasMatch(clean)) {
    clean = clean.replaceAll('.', '');
  }
  final match = RegExp(r'^(\d{1,8})(?:[.,](\d{1,2}))?$').firstMatch(clean);
  if (match == null) return null;
  final cents =
      int.parse(match[1]!) * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  return cents <= maxCents ? cents : null;
}
