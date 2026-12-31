import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/manufacturing/providers/manufacturing_provider.dart';
import 'package:mobo_inv_app/features/manufacturing/services/manufacturing_service.dart';
import 'package:mobo_inv_app/features/picking/services/picking_service.dart';

/// The dashboard's counts are built from the same domain builders and states
/// as the lists its cards open, so each card's number is its list's total.
void main() {
  group('Dashboard count domains', () {
    test(
      'Delivery Orders, Receipts and Internal Transfers count Ready only',
      () {
        for (final code in ['outgoing', 'incoming', 'internal']) {
          expect(
            PickingService.buildDomain(
              pickingTypeCode: code,
              states: PickingService.toProcessStates,
            ),
            [
              ['picking_type_code', '=', code],
              ['state', '=', 'assigned'],
            ],
          );
        }
      },
    );

    test('Internal Transfers count only the warehouses\' own internal types, '
        'as Odoo\'s card does', () {
      // e.g. WH's "Internal Transfers"; Resupply Subcontractor is left out.
      const internalTypes = [5];
      expect(
        PickingService.buildDomain(
          pickingTypeCode: 'internal',
          states: PickingService.toProcessStates,
          pickingTypeIds: internalTypes,
        ),
        [
          ['picking_type_code', '=', 'internal'],
          ['picking_type_id', 'in', internalTypes],
          ['state', '=', 'assigned'],
        ],
      );
    });

    test('PoS orders are counted apart from Delivery Orders, as in Odoo', () {
      const posTypes = [12, 15];
      expect(
        PickingService.buildDomain(
          pickingTypeCode: 'outgoing',
          states: PickingService.toProcessStates,
          excludedPickingTypeIds: posTypes,
        ),
        [
          ['picking_type_code', '=', 'outgoing'],
          ['picking_type_id', 'not in', posTypes],
          ['state', '=', 'assigned'],
        ],
      );
      expect(
        PickingService.buildDomain(
          pickingTypeCode: 'outgoing',
          states: PickingService.toProcessStates,
          pickingTypeIds: posTypes,
        ),
        [
          ['picking_type_code', '=', 'outgoing'],
          ['picking_type_id', 'in', posTypes],
          ['state', '=', 'assigned'],
        ],
      );
    });

    test('Manufacturing Orders count Odoo\'s "Confirmed" orders', () {
      expect(ManufacturingService.toManufactureStates, ['confirmed']);
      expect(
        ManufacturingService.buildDomain(
          states: ManufacturingService.toManufactureStates,
        ),
        [
          ['picking_type_id.active', '=', true],
          ['state', '=', 'confirmed'],
        ],
      );
    });

    test('Manufacturing Orders leave out archived operation types, like '
        'subcontracting', () {
      expect(ManufacturingService.buildDomain(), [
        ['picking_type_id.active', '=', true],
      ]);
      expect(ManufacturingService.buildDomain(states: ['draft', 'done']), [
        ['picking_type_id.active', '=', true],
        '|',
        ['state', '=', 'draft'],
        ['state', '=', 'done'],
      ]);
    });

    test('the Manufacturing Orders list opens on "Confirmed"', () {
      final provider = ManufacturingProvider();
      expect(provider.states, ['confirmed']);
      provider.clearFilters();
      expect(provider.states, isEmpty);
    });
  });
}
