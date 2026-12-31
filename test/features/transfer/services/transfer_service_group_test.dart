import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/transfer/services/transfer_service.dart';

void main() {
  group('TransferService.groupField', () {
    test('a date grouping reads the scheduled date at the chosen unit', () {
      expect(TransferService.groupField('date:year'), 'scheduled_date:year');
      expect(
        TransferService.groupField('date:quarter'),
        'scheduled_date:quarter',
      );
      expect(TransferService.groupField('date:month'), 'scheduled_date:month');
      expect(TransferService.groupField('date:week'), 'scheduled_date:week');
      expect(TransferService.groupField('date:day'), 'scheduled_date:day');
    });

    test('a date grouping with no (or an unknown) unit falls back to day', () {
      expect(TransferService.groupField('date'), 'scheduled_date:day');
      expect(TransferService.groupField('date:'), 'scheduled_date:day');
      expect(
        TransferService.groupField('date:fortnight'),
        'scheduled_date:day',
      );
    });

    test('other groupings are passed through untouched', () {
      expect(TransferService.groupField('state'), 'state');
      expect(TransferService.groupField('priority'), 'priority');
    });
  });

  group('TransferService.dateUnitOf', () {
    test('reads the unit off a date group-by key', () {
      expect(TransferService.dateUnitOf('date:week'), 'week');
      expect(TransferService.dateUnitOf('date:null'), 'day');
    });
  });
}
