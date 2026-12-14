import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/services/quantity_decimal.dart';

void main() {
  test('virgule et point acceptés', () {
    expect(DecimalQuantity.parse('1,75'), 1.75);
    expect(DecimalQuantity.parse('2.125'), 2.125);
  });
  test('zéro et quantité entière', () {
    expect(DecimalQuantity.parse(''), 0);
    expect(DecimalQuantity.parse('3'), 3);
  });
  test('rejet des données invalides et de la précision excessive', () {
    for (final raw in ['-1', '1.1234', '1,2.3', 'abc', 'NaN', '1e2']) {
      expect(() => DecimalQuantity.parse(raw), throwsFormatException);
    }
  });
  test('affichage du stock sans troncature', () {
    expect(DecimalQuantity.display(8.25), '8.25');
    expect(DecimalQuantity.display(7.875), '7.875');
    expect(DecimalQuantity.display(10), '10');
    expect(DecimalQuantity.display(0), '0');
  });
}
