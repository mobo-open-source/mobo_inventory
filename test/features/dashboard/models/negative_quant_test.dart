import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/dashboard/models/negative_quant.dart';

void main() {
  group('NegativeQuant.sumNegativeLines', () {
    const stock = [8, 'WH/Stock'];
    const input = [12, 'WH/Input/Order Processing'];
    const xs = [40, 'Acoustic Bloc Screens (White, XS)'];
    const desk = [41, '[FURN_0001] Desk Organizer'];

    Map<String, dynamic> quant(
      int id,
      List<Object> product,
      List<Object> location,
      double quantity, {
      Object lot = false,
      Object package = false,
      Object owner = false,
    }) => {
      'id': id,
      'product_id': product,
      'location_id': location,
      'lot_id': lot,
      'package_id': package,
      'owner_id': owner,
      'quantity': quantity,
    };

    test('sums quants Odoo has not merged yet, as Physical Inventory '
        'shows them', () {
      final lines = NegativeQuant.sumNegativeLines([
        quant(7, xs, stock, -10),
        quant(31, desk, stock, -2),
        quant(52, xs, stock, -1),
      ]);

      expect(lines.map((l) => l.quantity), [-11, -2]);
      expect(lines.first.id, 7);
      expect(lines.first.productName, 'Acoustic Bloc Screens (White, XS)');
      expect(lines.first.locationName, 'WH/Stock');
    });

    test('a positive quant on the same line offsets the shortage', () {
      final lines = NegativeQuant.sumNegativeLines([
        quant(7, xs, stock, -3),
        quant(8, xs, stock, 5),
        quant(9, desk, stock, -1),
        quant(10, desk, stock, 1),
      ]);

      expect(lines, isEmpty);
    });

    test('keeps locations, lots, packages and owners apart', () {
      final lines = NegativeQuant.sumNegativeLines([
        quant(1, xs, stock, -4),
        quant(2, xs, input, -2),
        quant(3, xs, stock, -1, lot: [5, 'LOT-1']),
        quant(4, xs, stock, -1, package: [6, 'PACK-1']),
        quant(5, xs, stock, -1, owner: [7, 'Azure Interior']),
        quant(6, xs, stock, 3, lot: [8, 'LOT-2']),
      ]);

      expect(lines.map((l) => l.id), [1, 2, 3, 4, 5]);
      expect(lines.map((l) => l.quantity), [-4, -2, -1, -1, -1]);
    });

    test('float noise neither leaves a zero line nor a ragged total', () {
      final lines = NegativeQuant.sumNegativeLines([
        quant(1, xs, stock, -0.3),
        quant(2, xs, stock, 0.1),
        quant(3, xs, stock, 0.2),
        quant(4, desk, stock, -0.1),
        quant(5, desk, stock, -0.2),
      ]);

      expect(lines, hasLength(1));
      expect(lines.single.quantity, -0.3);
    });
  });
}
