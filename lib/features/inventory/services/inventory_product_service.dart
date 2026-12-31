import '../../../core/services/odoo_session_manager.dart';
import '../models/inventory_product.dart';

/// Reads and archives products in Odoo.
class InventoryProductService {
  /// Fields read for a variant, as [InventoryProduct.fromJson] expects them.
  ///
  /// Product reads need an explicit list. Without one Odoo returns every image
  /// size as base64, which can get the connection dropped on a slow link.
  static const List<String> listFields = [
    'id',
    'name',
    'display_name',
    'default_code',
    'barcode',
    'qty_available',
    'virtual_available',
    'incoming_qty',
    'outgoing_qty',
    'free_qty',
    'standard_price',
    'lst_price',
    'uom_id',
    'categ_id',
    'image_128',
  ];

  /// Fields read for a template row: [listFields] as `product.template` names
  /// them, plus the variant the row opens.
  ///
  /// A template has `list_price` instead of `lst_price`, and no `free_qty`.
  static const List<String> templateFields = [
    'id',
    'name',
    'display_name',
    'default_code',
    'barcode',
    'qty_available',
    'virtual_available',
    'incoming_qty',
    'outgoing_qty',
    'standard_price',
    'list_price',
    'uom_id',
    'categ_id',
    'image_128',
    'product_variant_id',
    'product_variant_count',
  ];

  /// Builds the product list's search domain, for `product.template`.
  ///
  /// The list holds templates, as Odoo's Inventory › Products menu does, so its
  /// counts match Odoo's. The grouped view uses the same domain.
  ///
  /// [filterDomain] holds the filters chosen from Odoo's own Products search
  /// (see `OdooSearchFilters.domainFor`). Odoo leaves out archived products by
  /// itself, so no `active` term is added. [isStorable] needs the `is_storable`
  /// field, which exists from Odoo 18 on.
  static List<dynamic> buildDomain({
    String? searchQuery,
    List<dynamic> filterDomain = const [],
    bool? isStorable,
    bool? hasActivityException,
    bool? hasNegativeStock,
  }) {
    List<dynamic> domain = [...filterDomain];

    if (isStorable == true) {
      domain.add(['is_storable', '=', true]);
    }

    if (hasActivityException == true) {
      domain.add(['activity_exception_decoration', '!=', false]);
    }

    if (hasNegativeStock == true) {
      domain.add('|');
      domain.add(['qty_available', '>', 0]);
      domain.add(['virtual_available', '<', 0]);
    }

    // A variant's own reference must find its template too. A template's
    // barcode already searches its variants'.
    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.addAll([
        '|',
        '|',
        '|',
        ['name', 'ilike', searchQuery],
        ['default_code', 'ilike', searchQuery],
        ['product_variant_ids.default_code', 'ilike', searchQuery],
        ['barcode', 'ilike', searchQuery],
      ]);
    }

    return domain;
  }

  /// Reads the `product.template` rows matching [domain], each with its
  /// variants' free quantity summed.
  static Future<List<InventoryProduct>> readTemplates({
    required List<dynamic> domain,
    required Map<String, dynamic> context,
    int limit = 80,
    int offset = 0,
  }) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'product.template',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': templateFields,
        'limit': limit,
        'offset': offset,
        'context': context,
      },
    });
    final rows = (result as List).cast<Map<String, dynamic>>();
    final freeQty = await _freeQtyByTemplate([
      for (final row in rows)
        if (row['id'] is int) row['id'] as int,
    ]);
    return [
      for (final row in rows)
        InventoryProduct.fromTemplateJson(
          row,
          freeQty: freeQty[row['id']] ?? 0,
        ),
    ];
  }

  /// Sums the active variants' `free_qty` per template.
  ///
  /// Empty when it can't be read: Free to Use then shows 0 instead of the whole
  /// list failing.
  static Future<Map<int, double>> _freeQtyByTemplate(
    List<int> templateIds,
  ) async {
    if (templateIds.isEmpty) return {};
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_read',
        'args': [
          [
            ['product_tmpl_id', 'in', templateIds],
          ],
        ],
        'kwargs': {
          'fields': ['product_tmpl_id', 'free_qty'],
        },
      });
      final totals = <int, double>{};
      for (final row in (result as List).whereType<Map>()) {
        if (row['product_tmpl_id'] case [final int id, ...]) {
          final qty = row['free_qty'];
          totals[id] = (totals[id] ?? 0) + (qty is num ? qty.toDouble() : 0);
        }
      }
      return totals;
    } catch (_) {
      return {};
    }
  }

  /// Fetches the variants of [templateId] an action can apply to.
  ///
  /// These are the active ones, or all of them for an archived template.
  static Future<List<InventoryProduct>> fetchVariants(int templateId) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'product.product',
      'method': 'search_read',
      'args': [
        [
          ['product_tmpl_id', '=', templateId],
        ],
      ],
      'kwargs': {
        'fields': [...listFields, 'active'],
        'context': {'active_test': false, 'bin_size': false},
      },
    });
    final rows = (result as List).cast<Map<String, dynamic>>();
    final active = rows.where((r) => r['active'] == true).toList();
    return (active.isNotEmpty ? active : rows)
        .map(InventoryProduct.fromJson)
        .toList();
  }

  /// Archives or unarchives variant [variantId] and keeps its template in step.
  ///
  /// Uses `action_archive` and `action_unarchive`, which are public on Odoo 16
  /// to 20. Later releases deprecate `toggle_active`, and a plain `active`
  /// write skips Odoo's product overrides.
  ///
  /// Whether those overrides also move the template differs per release, so the
  /// template is checked afterwards and moved only if it disagrees. The variant
  /// must go first: unarchiving a template with no active variant makes Odoo
  /// create a new one.
  static Future<void> setVariantArchived(
    int variantId, {
    required bool archived,
  }) async {
    await OdooSessionManager.callKwWithCompany({
      'model': 'product.product',
      'method': archived ? 'action_archive' : 'action_unarchive',
      'args': [
        [variantId],
      ],
      'kwargs': {},
    });

    final variant = await OdooSessionManager.callKwWithCompany({
      'model': 'product.product',
      'method': 'read',
      'args': [
        [variantId],
        ['product_tmpl_id'],
      ],
      'kwargs': {},
    });
    final templateId = switch (variant) {
      [{'product_tmpl_id': [final int id, ...]}, ...] => id,
      _ => null,
    };
    if (templateId == null) return;

    final template = await OdooSessionManager.callKwWithCompany({
      'model': 'product.template',
      'method': 'read',
      'args': [
        [templateId],
        ['active'],
      ],
      'kwargs': {},
    });
    final templateActive =
        template is List &&
        template.isNotEmpty &&
        template.first['active'] == true;

    if (archived) {
      if (!templateActive) return;
      final activeVariants = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_count',
        'args': [
          [
            ['product_tmpl_id', '=', templateId],
            ['active', '=', true],
          ],
        ],
        'kwargs': {},
      });
      if (activeVariants is int && activeVariants > 0) return;
    } else if (templateActive) {
      return;
    }

    await OdooSessionManager.callKwWithCompany({
      'model': 'product.template',
      'method': archived ? 'action_archive' : 'action_unarchive',
      'args': [
        [templateId],
      ],
      'kwargs': {},
    });
  }

  /// Fetches one page of product rows.
  Future<List<InventoryProduct>> fetchProducts({
    String? searchQuery,
    List<dynamic> filterDomain = const [],
    bool? isStorable,
    bool? hasActivityException,
    bool? hasNegativeStock,
    int limit = 80,
    int offset = 0,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      filterDomain: filterDomain,
      isStorable: isStorable,
      hasActivityException: hasActivityException,
      hasNegativeStock: hasNegativeStock,
    );

    return readTemplates(
      domain: domain,
      limit: limit,
      offset: offset,
      context: {'bin_size': false, 'default_is_storable': true},
    );
  }

  /// Counts the products [fetchProducts] matches across all pages.
  Future<int> getProductCount({
    String? searchQuery,
    List<dynamic> filterDomain = const [],
    bool? isStorable,
    bool? hasActivityException,
    bool? hasNegativeStock,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      filterDomain: filterDomain,
      isStorable: isStorable,
      hasActivityException: hasActivityException,
      hasNegativeStock: hasNegativeStock,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'product.template',
      'method': 'search_count',
      'args': [
        [...domain],
      ],
      'kwargs': {
        'context': {'bin_size': true, 'default_is_storable': true},
      },
    });

    return result as int;
  }
}
