import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/manufacturing/providers/manufacturing_provider.dart';
import 'package:mobo_inv_app/features/move_history/providers/move_history_provider.dart';
import 'package:mobo_inv_app/features/picking/providers/picking_provider.dart';
import 'package:mobo_inv_app/features/picking/services/picking_service.dart';
import 'package:mobo_inv_app/features/replenishment/providers/replenishment_provider.dart';

/// Pull-to-refresh after Clear All brings a list's default filter back, as
/// reloading the page in Odoo does; filters the user chose stay.
void main() {
  test('Receipts, Delivery Orders and the other Ready lists', () {
    final provider = PickingProvider(
      pickingTypeCode: 'outgoing',
      initialStates: PickingService.toProcessStates,
    );
    provider.clearFilters();
    expect(provider.states, isEmpty);

    expect(provider.restoreDefaultFilters(), isTrue);
    expect(provider.states, ['assigned']);
    expect(provider.restoreDefaultFilters(), isFalse);
  });

  test('a picking list without a default stays unfiltered', () {
    final provider = PickingProvider(pickingTypeCode: 'internal');
    expect(provider.restoreDefaultFilters(), isFalse);
    expect(provider.states, isEmpty);
  });

  test('Manufacturing Orders', () {
    final provider = ManufacturingProvider();
    provider.clearFilters();

    expect(provider.restoreDefaultFilters(), isTrue);
    expect(provider.states, ['confirmed']);
  });

  test('Replenishment', () {
    final provider = ReplenishmentProvider();
    provider.clearFilters();
    expect(provider.activeFilterCount, 0);

    expect(provider.panelTrigger, isNull);

    expect(provider.restoreDefaultFilters(), isTrue);
    expect(provider.toReorder, isTrue);
    expect(provider.notSnoozed, isTrue);
    expect(provider.panelTrigger, 'manual');
  });

  test('Moves History', () {
    final provider = MoveHistoryProvider();
    provider.clearFilters();
    expect(provider.status, isNull);

    expect(provider.restoreDefaultFilters(), isTrue);
    expect(provider.status, MoveHistoryProvider.defaultStatus);
    expect(provider.restoreDefaultFilters(), isFalse);
  });
}
