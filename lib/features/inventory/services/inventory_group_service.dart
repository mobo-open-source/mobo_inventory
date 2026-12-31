import '../models/inventory_product.dart';
import '../../../core/odoo/odoo_read_group.dart';
import 'inventory_product_service.dart';

/// Reads the product list grouped by a field.
///
/// Groups hold `product.template` records, like the flat list
/// ([InventoryProductService.buildDomain]).
class InventoryGroupService {
  /// Counts the products matching [domain] per value of [groupByField].
  ///
  /// [domainsOut] receives each group's own domain under the same key, for
  /// [fetchGroupProducts]. [typeLabels] names the `type` values as the server
  /// does (Odoo 18 calls `consu` "Goods").
  Future<Map<String, int>> fetchGroupSummary({
    required String groupByField,
    required List<dynamic> domain,
    Map<String, List<dynamic>>? domainsOut,
    Map<String, String> typeLabels = const {},
  }) async {
    final result = await OdooReadGroup.counts(
      model: 'product.template',
      domain: domain,
      groupBy: groupByField,
      context: {'bin_size': true, 'default_is_storable': true},
    );

    final groupSummary = <String, int>{};

    for (final group in result) {
      final groupKey = _getGroupKeyFromReadGroup(
        group,
        groupByField,
        typeLabels,
      );
      final count = (group['__count'] ?? 0) as int;
      groupSummary[groupKey] = count;
      final groupDomain = group['__domain'];
      domainsOut?[groupKey] = groupDomain is List
          ? List<dynamic>.from(groupDomain)
          : [
              ...domain,
              [groupByField, '=', _rawValue(group[groupByField])],
            ];
    }

    return groupSummary;
  }

  /// The value to search a group by: a many2one's id, or `false` when empty.
  static dynamic _rawValue(dynamic value) {
    if (value is List && value.isNotEmpty) return value.first;
    return value ?? false;
  }

  /// The title of a group: its category, product type or other value.
  String _getGroupKeyFromReadGroup(
    Map<dynamic, dynamic> group,
    String groupByField,
    Map<String, String> typeLabels,
  ) {
    try {
      final value = group[groupByField];

      if (groupByField == 'categ_id') {
        if (value is List && value.length >= 2) {
          return value[1].toString();
        }
        return 'Uncategorized';
      } else if (groupByField == 'type') {
        final label = typeLabels[value?.toString()];
        if (label != null) return label;
        if (value == 'product') return 'Storable Product';
        if (value == 'consu') return 'Consumable';
        if (value == 'service') return 'Service';
        return value?.toString() ?? 'Unknown';
      } else if (groupByField == 'pos_categ_ids') {
        if (value is List && value.length >= 2) {
          return value[1].toString();
        }
        return 'No POS Category';
      }

      return value?.toString() ?? 'Unknown';
    } catch (e) {
      return 'Unknown';
    }
  }

  /// Fetches the products of one group, given its [domain] from
  /// [fetchGroupSummary].
  Future<List<InventoryProduct>> fetchGroupProducts({
    required List<dynamic> domain,
    int limit = 80,
    int offset = 0,
  }) async {
    return InventoryProductService.readTemplates(
      domain: domain,
      limit: limit,
      offset: offset,
      // `bin_size` off, so image_128 comes back as base64 and not as a size.
      context: {'bin_size': false, 'default_is_storable': true},
    );
  }
}
