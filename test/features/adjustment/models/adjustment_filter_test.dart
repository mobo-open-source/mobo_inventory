import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/adjustment/models/adjustment_filter.dart';

void main() {
  test('opens on stock in internal and transit locations', () {
    expect(const AdjustmentFilter().toDomain(), [
      [
        'location_id.usage',
        'in',
        ['internal', 'transit'],
      ],
    ]);
  });

  test('one product is matched by id, whatever the search says', () {
    final domain = const AdjustmentFilter(
      productId: 7,
      searchQuery: 'desk',
    ).toDomain();
    expect(domain, contains(equals(['product_id', '=', 7])));
    expect(domain.any((term) => term is List && term.contains('ilike')), false);
  });

  test('to apply means counted with a difference', () {
    final domain = const AdjustmentFilter(toApply: true).toDomain();
    expect(domain, contains(equals(['inventory_quantity_set', '=', true])));
    expect(domain, contains(equals(['inventory_diff_quantity', '!=', 0])));
  });

  test('my counts needs a user', () {
    const filter = AdjustmentFilter(mineOnly: true);
    expect(filter.toDomain(userId: 3), contains(equals(['user_id', '=', 3])));
    expect(filter.toDomain(), hasLength(1));
  });
}
