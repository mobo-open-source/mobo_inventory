import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/utils/decimal_input.dart';

void main() {
  test('reads a point or a comma as the decimal separator', () {
    expect(parseDecimalInput('1.5'), 1.5);
    expect(parseDecimalInput('1,5'), 1.5);
    expect(parseDecimalInput('1.250,5'), 1250.5);
    expect(parseDecimalInput('1,250.5'), 1250.5);
    expect(parseDecimalInput(' 7 '), 7);
  });

  test('anything else is null', () {
    for (final text in ['', 'abc', '1..5', 'NaN', 'Infinity']) {
      expect(parseDecimalInput(text), isNull, reason: '"$text"');
    }
  });

  test('a quantity keeps its decimals and loses trailing zeros', () {
    expect(formatDecimalInput(5), '5');
    expect(formatDecimalInput(0.125), '0.125');
    expect(formatDecimalInput(100), '100');
    expect(formatDecimalInput(-0.0000001), '0');
  });

  test('a price shows two decimals, or as many as it has', () {
    expect(formatDecimalInput(0.2, minDecimals: 2), '0.20');
    expect(formatDecimalInput(15, minDecimals: 2), '15.00');
    expect(formatDecimalInput(0.125, minDecimals: 2), '0.125');
  });
}
