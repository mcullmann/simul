import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugins/family/aisles.dart';
import 'package:messenger/src/plugins/family/amount.dart';

void main() {
  test('Mengen werden vom Rest getrennt', () {
    expect(Amount.split('2 l Milch'), ('2 l', 'Milch'));
    expect(Amount.split('500g Hack'), ('500g', 'Hack'));
    expect(Amount.split('3 Äpfel'), ('3', 'Äpfel'));
    expect(Amount.split('3 große Eier'), ('3', 'große Eier'));
    expect(Amount.split('½ TL Salz'), ('½ TL', 'Salz'));
    expect(Amount.split('1/2 l Sahne'), ('1/2 l', 'Sahne'));
    expect(Amount.split('2 Pck. Hefe'), ('2 Pck.', 'Hefe'));
    expect(Amount.split('7up'), ('', '7up'));
    expect(Amount.split('Brot'), ('', 'Brot'));
  });

  test('Mengen werden zusammengezählt, wo es geht', () {
    expect(Amount.join('500 g', '1 kg'), '1,5 kg');
    expect(Amount.join('200 ml', '300ml'), '500 ml');
    expect(Amount.join('2', '3x'), '5');
    expect(Amount.join('1 Dose', '1 Dose'), '2 Dosen');
    expect(Amount.join('2 Dosen', '300 g'), '2 Dosen + 300 g');
    expect(Amount.join('', '3'), '3');
    expect(Amount.join('etwas', '3'), 'etwas + 3');
  });

  test('Zutaten für mehr oder weniger Personen', () {
    expect(Amount.scale('500 g Mehl', 1.5), '750 g Mehl');
    expect(Amount.scale('800 g Mehl', 2), '1,6 kg Mehl');
    expect(Amount.scale('1 Ei', 0.5), '0,5 Ei');
    expect(Amount.scale('2 Dosen Mais', 0.5), '1 Dose Mais');
    expect(Amount.scale('200 g Reis', 1 / 3), '67 g Reis');
    expect(Amount.scale('Salz', 2), 'Salz');
  });

  test('Abteilungen', () {
    final expected = {
      'Milch': Aisle.chilled,
      'Bio-Vollmilch 3,5 %': Aisle.chilled,
      'Milchreis': Aisle.pantry,
      'Kokosmilch': Aisle.pantry,
      'Reis': Aisle.pantry,
      'Eis': Aisle.frozen,
      'Vanilleeis': Aisle.frozen,
      'Eier': Aisle.chilled,
      'Apfel': Aisle.produce,
      'rote Äpfel': Aisle.produce,
      'Apfelsaft': Aisle.drinks,
      'Kamillentee': Aisle.drinks,
      'Rapsöl': Aisle.pantry,
      'Gehacktes vom Schwein': Aisle.meat,
      'Weißwein': Aisle.drinks,
      'Vollkornbrot': Aisle.bakery,
      'TK Spinat': Aisle.frozen,
      'Tomaten': Aisle.produce,
      'Zahnpasta': Aisle.care,
      'Babybrei': Aisle.baby,
      'Ei': Aisle.chilled,
      'Spülmittel': Aisle.household,
      'Schraubenzieher': Aisle.other,
      '': Aisle.other,
    };
    expect({for (final name in expected.keys) name: Aisle.of(name)}, expected);
  });
}
