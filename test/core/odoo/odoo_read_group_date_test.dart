import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/odoo/odoo_read_group.dart';

void main() {
  group('Date group-by', () {
    test('each filter-sheet chip becomes its own group-by spec', () {
      expect(
        OdooReadGroup.dateUnits.map(
          (unit) => OdooReadGroup.dateGroupBy('scheduled_date', unit),
        ),
        [
          'scheduled_date:year',
          'scheduled_date:quarter',
          'scheduled_date:month',
          'scheduled_date:week',
          'scheduled_date:day',
        ],
      );
      expect(
        OdooReadGroup.dateGroupBy('create_date', 'quarter'),
        'create_date:quarter',
      );
    });

    test('no chip or an unknown one falls back to Day, as the sheet does', () {
      expect(OdooReadGroup.dateGroupBy('create_date', null), 'create_date:day');
      expect(
        OdooReadGroup.dateGroupBy('create_date', 'decade'),
        'create_date:day',
      );
    });

    test('reads the unit back to reselect the chip', () {
      expect(
        OdooReadGroup.dateUnitOf('scheduled_date:quarter', 'scheduled_date'),
        'quarter',
      );
      expect(
        OdooReadGroup.dateUnitOf('create_date:year', 'create_date'),
        'year',
      );
      // A bare date field is what Odoo groups by month.
      expect(OdooReadGroup.dateUnitOf('create_date', 'create_date'), 'month');
    });

    test('anything not on that field has no unit', () {
      expect(OdooReadGroup.dateUnitOf('state', 'create_date'), isNull);
      expect(OdooReadGroup.dateUnitOf('priority', 'scheduled_date'), isNull);
      expect(
        OdooReadGroup.dateUnitOf('create_date:week', 'scheduled_date'),
        isNull,
      );
      expect(OdooReadGroup.dateUnitOf(null, 'create_date'), isNull);
    });
  });
}
