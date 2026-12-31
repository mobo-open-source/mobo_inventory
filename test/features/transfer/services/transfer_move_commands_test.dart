import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/transfer/models/transfer_model.dart';
import 'package:mobo_inv_app/features/transfer/services/transfer_service.dart';

void main() {
  final original = [
    TransferLine(id: 1, productId: 10, quantity: 2, unitPrice: 5),
    TransferLine(id: 2, productId: 11, quantity: 1),
    TransferLine(id: 3, productId: 12, quantity: 4),
  ];

  List<List<dynamic>> commands(List<Map<String, dynamic>> lines) =>
      TransferService.moveCommands(
        original: original,
        lines: lines,
        newMoveVals: (line) => {'product_id': line['product_id']},
      );

  test('untouched lines send nothing', () {
    expect(
      commands([
        {'id': 1, 'quantity': 2.0, 'unit_price': 5.0},
        {'id': 2, 'quantity': 1.0, 'unit_price': 0.0},
        {'id': 3, 'quantity': 4.0, 'unit_price': 0.0},
      ]),
      isEmpty,
    );
  });

  test('changed, new and removed lines each get their own command', () {
    expect(
      commands([
        {'id': 1, 'quantity': 3.0, 'unit_price': 5.0},
        {'id': 2, 'quantity': 1.0, 'unit_price': 0.0},
        {'product_id': 20, 'quantity': 1.0},
      ]),
      [
        [
          1,
          1,
          {'product_uom_qty': 3.0},
        ],
        [
          0,
          0,
          {'product_id': 20},
        ],
        [2, 3, 0],
      ],
    );
  });
}
