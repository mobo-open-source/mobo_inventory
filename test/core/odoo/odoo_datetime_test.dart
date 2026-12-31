import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/odoo/odoo_datetime.dart';

void main() {
  test('reads an Odoo datetime as UTC and gives local time', () {
    expect(
      parseOdooDateTime('2026-03-01 22:30:00'),
      DateTime.utc(2026, 3, 1, 22, 30).toLocal(),
    );
  });

  test('a date without a time stays that day', () {
    expect(parseOdooDateTime('2026-03-01'), DateTime(2026, 3, 1));
    expect(displayOdooDateTime('2026-03-01'), '2026-03-01');
  });

  test('empty and malformed values are null', () {
    for (final value in [null, false, '', '  ', 'soon', 5]) {
      expect(parseOdooDateTime(value), isNull, reason: '$value');
      expect(displayOdooDateTime(value), isNull, reason: '$value');
    }
  });

  test('formatting undoes parsing', () {
    const stored = '2026-12-31 23:59:58';
    expect(formatOdooDateTime(parseOdooDateTime(stored)!), stored);
  });

  test('a day range covers both days whole', () {
    final domain = odooDayRangeDomain(
      'date',
      start: DateTime(2026, 5, 3, 15),
      end: DateTime(2026, 5, 4, 9),
    );
    expect(domain, [
      ['date', '>=', formatOdooDateTime(DateTime(2026, 5, 3))],
      ['date', '<', formatOdooDateTime(DateTime(2026, 5, 5))],
    ]);
    expect(odooDayRangeDomain('date'), isEmpty);
  });
}
