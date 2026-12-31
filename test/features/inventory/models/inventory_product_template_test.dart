import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/inventory/models/inventory_product.dart';
import 'package:mobo_inv_app/features/inventory/services/inventory_product_service.dart';

void main() {
  Map<String, dynamic> template({
    int id = 7,
    Object variant = const [70, 'Acoustic Bloc Screens (White, XS)'],
    int variantCount = 5,
  }) => {
    'id': id,
    'name': 'Acoustic Bloc Screens',
    'display_name': 'Acoustic Bloc Screens',
    'default_code': false,
    'barcode': false,
    'qty_available': -4.0,
    'virtual_available': -4.0,
    'incoming_qty': 0.0,
    'outgoing_qty': 0.0,
    'standard_price': 0.0,
    'list_price': 295.0,
    'uom_id': [1, 'Units'],
    'categ_id': [3, 'All / Saleable'],
    'image_128': false,
    'product_variant_id': variant,
    'product_variant_count': variantCount,
  };

  group('Products-list rows are templates', () {
    test('a template row opens its first variant and keeps its own id', () {
      final row = InventoryProduct.fromTemplateJson(template(), freeQty: 3);

      expect(row.templateId, 7);
      expect(row.id, 70);
      expect(row.listId, 7);
      expect(row.variantCount, 5);
      expect(row.listPrice, 295);
      expect(row.freeQty, 3);
      expect(row.qtyOnHand, -4);
      // Five variants: the user picks one.
      expect(row.hasSingleVariant, isFalse);
    });

    test('a one-variant template goes straight to that variant', () {
      final row = InventoryProduct.fromTemplateJson(
        template(variant: [71, 'Desk Pad'], variantCount: 1),
      );

      expect(row.hasSingleVariant, isTrue);
      expect(row.id, 71);
    });

    test('an archived template has no active variant to open', () {
      final rows = [
        InventoryProduct.fromTemplateJson(
          template(id: 8, variant: false, variantCount: 0),
        ),
        InventoryProduct.fromTemplateJson(
          template(id: 9, variant: false, variantCount: 0),
        ),
      ];

      expect(rows.map((r) => r.id), [0, 0]);
      expect(rows.every((r) => !r.hasSingleVariant), isTrue);
      // Still told apart, for widget keys and the cache.
      expect(rows.map((r) => r.listId), [8, 9]);
    });

    test('a variant read on its own needs no picking', () {
      final variant = InventoryProduct.fromJson({
        'id': 70,
        'name': 'Acoustic Bloc Screens',
        'display_name': 'Acoustic Bloc Screens (White, XS)',
        'qty_available': -10.0,
      });

      expect(variant.templateId, isNull);
      expect(variant.hasSingleVariant, isTrue);
      expect(variant.listId, 70);
    });
  });

  group('Products-list search', () {
    test('also finds a template by a variant\'s internal reference', () {
      expect(InventoryProductService.buildDomain(searchQuery: 'FURN_6666'), [
        '|',
        '|',
        '|',
        ['name', 'ilike', 'FURN_6666'],
        ['default_code', 'ilike', 'FURN_6666'],
        ['product_variant_ids.default_code', 'ilike', 'FURN_6666'],
        ['barcode', 'ilike', 'FURN_6666'],
      ]);
    });

    test('the backend\'s filters come first and the search narrows them', () {
      expect(
        InventoryProductService.buildDomain(
          searchQuery: 'desk',
          filterDomain: [
            '|',
            ['type', '=', 'consu'],
            ['type', '=', 'service'],
          ],
        ),
        [
          '|',
          ['type', '=', 'consu'],
          ['type', '=', 'service'],
          '|',
          '|',
          '|',
          ['name', 'ilike', 'desk'],
          ['default_code', 'ilike', 'desk'],
          ['product_variant_ids.default_code', 'ilike', 'desk'],
          ['barcode', 'ilike', 'desk'],
        ],
      );
    });

    test('no filter adds no term: Odoo itself hides archived products', () {
      expect(InventoryProductService.buildDomain(), isEmpty);
    });
  });
}
