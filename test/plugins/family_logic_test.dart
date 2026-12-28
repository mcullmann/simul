import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugins/family/aisles.dart';
import 'package:messenger/src/plugins/family/amount.dart';
import 'package:messenger/src/plugins/family/people.dart';

/// Kontrast zweier Farben nach WCAG.
double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
  return x > y ? x / y : y / x;
}

void main() {
  test('Personenfarben: weiße Buchstaben sind gut zu lesen', () {
    expect(personColors.toSet(), hasLength(personColors.length));
    for (final color in personColors) {
      expect(_contrast(color, Colors.white), greaterThanOrEqualTo(4.5));
      // Auch auf dunklem Grund ist der Punkt zu erkennen.
      expect(_contrast(color, const Color(0xFF1C1C1E)), greaterThan(3));
    }
  });

  test('Mengen werden vom Rest getrennt', () {
    expect(Amount.split('2 l Milch'), ('2 l', 'Milch'));
    expect(Amount.split('500g Hack'), ('500g', 'Hack'));
    expect(Amount.split('3 Äpfel'), ('3', 'Äpfel'));
    expect(Amount.split('3 große Eier'), ('3', 'große Eier'));
    expect(Amount.split('½ TL Salz'), ('½ TL', 'Salz'));
    expect(Amount.split('1/2 l Sahne'), ('1/2 l', 'Sahne'));
    expect(Amount.split('2 Pck. Hefe'), ('2 Pck.', 'Hefe'));
    expect(Amount.split('7up'), ('', '7up'));
    expect(Amount.split('7 Up'), ('', '7 Up'));
    expect(Amount.split('½ l Milch'), ('½ l', 'Milch'));
    expect(Amount.split('1½ l Milch'), ('1½ l', 'Milch'));
    expect(Amount.split('1 1/2 l Milch'), ('1 1/2 l', 'Milch'));
    expect(Amount.split('3-4 Zwiebeln'), ('3-4', 'Zwiebeln'));
    expect(Amount.split('ca. 500 g Hack'), ('ca. 500 g', 'Hack'));
    expect(Amount.split('Milch 2 l'), ('2 l', 'Milch'));
    expect(Amount.split('Bio-Vollmilch 3,5 %'), ('', 'Bio-Vollmilch 3,5 %'));
    expect(Amount.split('2 EL Öl'), ('2 EL', 'Öl'));
    expect(Amount.split('1 Becher Sahne'), ('1 Becher', 'Sahne'));
    expect(Amount.split('2 Gläser Senf'), ('2 Gläser', 'Senf'));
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
    expect(Amount.join('1/3 l', '1/3 l'), '2/3 l');
    expect(Amount.join('⅔ l', '⅔ l'), '1 1/3 l');
    expect(Amount.join('1½ l', '1 1/2 l'), '3 l');
    expect(Amount.join('3-4', '2'), '5-6');
    expect(Amount.join('ca. 500 g', '1 kg'), '1,5 kg');
  });

  test('Zutaten für mehr oder weniger Personen', () {
    expect(Amount.scale('500 g Mehl', 1.5), '750 g Mehl');
    expect(Amount.scale('800 g Mehl', 2), '1,6 kg Mehl');
    expect(Amount.scale('1 Ei', 0.5), '0,5 Ei');
    expect(Amount.scale('2 Dosen Mais', 0.5), '1 Dose Mais');
    expect(Amount.scale('200 g Reis', 1 / 3), '67 g Reis');
    expect(Amount.scale('Salz', 2), 'Salz');
    expect(Amount.scale('3-4 Zwiebeln', 2), '6-8 Zwiebeln');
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
      'Hähnchenbrust': Aisle.meat,
      'Schweinefilet': Aisle.meat,
      'Sonnenblumenkerne': Aisle.baking,
      'Joghurtdrink': Aisle.chilled,
      'Ohrstäbchen': Aisle.care,
      'Backofenspray': Aisle.household,
      'Hustensaft': Aisle.care,
      'saure Gurken': Aisle.pantry,
      'passierte Tomaten': Aisle.pantry,
      'Gurke': Aisle.produce,
      '': Aisle.other,
    };
    expect({for (final name in expected.keys) name: Aisle.of(name)}, expected);
  });
}
