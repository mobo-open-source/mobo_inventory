import 'package:flutter/foundation.dart';
import '../../core/services/odoo_session_manager.dart';

/// Searches Odoo products by name, internal reference or barcode.
class ProductSearchService {
  /// Returns one page of `product.product` records, ordered by name.
  ///
  /// [searchQuery] matches the name, internal reference or barcode; without it
  /// every product is returned. [storableOnly] leaves out services. It accepts
  /// both the `product` and `consu` types, because Odoo 18 and later have no
  /// `product` type.
  Future<List<Map<String, dynamic>>> fetchProducts({
    String? searchQuery,
    int limit = 20,
    int offset = 0,
    bool storableOnly = true,
  }) async {
    List<dynamic> domain = [];

    if (storableOnly) {
      domain.add('|');
      domain.add(['type', '=', 'product']);
      domain.add(['type', '=', 'consu']);
    }

    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add('|');
      domain.add(['default_code', 'ilike', searchQuery]);
      domain.add(['barcode', 'ilike', searchQuery]);
    }

    if (kDebugMode) {}

    final result = await OdooSessionManager.safeCallKw({
      'model': 'product.product',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': [
          'id',
          'name',
          'display_name',
          'default_code',
          'barcode',
          'uom_id',
          'qty_available',
          'virtual_available',
          'type',
          'list_price',
          'standard_price',
          'categ_id',
          'image_128',
        ],
        'limit': limit,
        'offset': offset,
        'order': 'name asc',
      },
    });

    final products = (result as List).cast<Map<String, dynamic>>();

    if (kDebugMode) {}

    return products;
  }

  /// Counts the products [fetchProducts] would find with the same filters.
  ///
  /// Returns 0 when the request fails, so 0 does not always mean no products.
  Future<int> getProductCount({
    String? searchQuery,
    bool storableOnly = true,
  }) async {
    try {
      List<dynamic> domain = [];

      if (storableOnly) {
        domain.add('|');
        domain.add(['type', '=', 'product']);
        domain.add(['type', '=', 'consu']);
      }

      if (searchQuery != null && searchQuery.isNotEmpty) {
        domain.add('|');
        domain.add(['name', 'ilike', searchQuery]);
        domain.add('|');
        domain.add(['default_code', 'ilike', searchQuery]);
        domain.add(['barcode', 'ilike', searchQuery]);
      }

      final result = await OdooSessionManager.safeCallKw({
        'model': 'product.product',
        'method': 'search_count',
        'args': [domain],
        'kwargs': {},
      });

      return result as int;
    } catch (e) {
      return 0;
    }
  }
}
