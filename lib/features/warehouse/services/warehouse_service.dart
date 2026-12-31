import '../../../core/services/list_cache.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/warehouse_model.dart';

/// Loads, creates and caches warehouses (`stock.warehouse`).
class WarehouseService {
  /// Returns the cached warehouse list, or an empty list.
  Future<List<Warehouse>> loadCachedWarehouses() async {
    final rows = await ListCache.read('warehouses');
    if (rows is! List) return [];
    return rows
        .map((row) => Warehouse.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Stores [warehouses] as the cached list.
  Future<void> cacheWarehouses(List<Warehouse> warehouses) =>
      ListCache.write('warehouses', warehouses.map((w) => w.toJson()).toList());

  /// Builds the domain for the warehouse filters.
  ///
  /// Shared by [fetchWarehouses] and [getWarehouseCount], so that the total
  /// always matches the rows. Companies are not filtered here: Odoo's record
  /// rule applies the allowed companies that `callKwWithCompany` sends in the
  /// context.
  List<dynamic> _buildDomain({
    String? searchQuery,
    bool? hasStockLocation,
    bool? hasCode,
  }) {
    final List<dynamic> domain = [];

    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add(['code', 'ilike', searchQuery]);
    }

    if (hasStockLocation == true) {
      domain.add(['lot_stock_id', '!=', false]);
    }

    if (hasCode == true) {
      domain.add(['code', '!=', '']);
    }

    return domain;
  }

  /// Loads one page of warehouses, ordered by name.
  ///
  /// A null [limit] loads every match.
  Future<List<Warehouse>> fetchWarehouses({
    String? searchQuery,
    int? limit = 20,
    int offset = 0,
    bool? hasStockLocation,
    bool? hasCode,
  }) async {
    final domain = _buildDomain(
      searchQuery: searchQuery,
      hasStockLocation: hasStockLocation,
      hasCode: hasCode,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': ['id', 'name', 'code', 'company_id', 'lot_stock_id'],
        'limit': limit,
        'offset': offset,
        'order': 'name asc',
      },
    });

    final list = (result as List).cast<Map<String, dynamic>>();
    return list.map((json) => Warehouse.fromJson(json)).toList();
  }

  /// Counts the warehouses matching the filters.
  Future<int> getWarehouseCount({
    String? searchQuery,
    bool? hasStockLocation,
    bool? hasCode,
  }) async {
    final domain = _buildDomain(
      searchQuery: searchQuery,
      hasStockLocation: hasStockLocation,
      hasCode: hasCode,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });

    return result as int;
  }

  /// Creates a warehouse and returns its id.
  Future<int> createWarehouse({
    required String name,
    required String code,
    required int companyId,
    int? partnerId,
    bool active = true,
  }) async {
    final payload = <String, dynamic>{
      'name': name,
      'active': active,
      'code': code,
      'company_id': companyId,
    };
    if (partnerId != null) payload['partner_id'] = partnerId;

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse',
      'method': 'create',
      'args': [payload],
      'kwargs': {},
    });
    return (result as int);
  }

  /// Loads up to 100 companies, ordered by name.
  Future<List<Map<String, dynamic>>> fetchCompanies() async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'res.company',
      'method': 'search_read',
      'args': [[]],
      'kwargs': {
        'fields': ['id', 'name'],
        'order': 'name asc',
        'limit': 100,
      },
    });
    return (res as List).cast<Map<String, dynamic>>();
  }

  /// Loads a company's name and partner, or null when it is not found.
  Future<Map<String, dynamic>?> fetchCompanyDetail(int companyId) async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'res.company',
      'method': 'read',
      'args': [
        [companyId],
        ['name', 'partner_id'],
      ],
      'kwargs': {},
    });
    if (res is List && res.isNotEmpty) {
      return (res.first as Map<String, dynamic>);
    }
    return null;
  }

  Future<int> getWarehouseCountByCompany(int companyId) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse',
      'method': 'search_count',
      'args': [
        [
          ['company_id', '=', companyId],
        ],
      ],
      'kwargs': {},
    });
    return result as int;
  }

  /// Loads one warehouse, or null when it is not found.
  Future<Map<String, dynamic>?> fetchWarehouseDetail(int id) async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse',
      'method': 'read',
      'args': [
        [id],
        ['name', 'code', 'company_id', 'partner_id', 'display_name'],
      ],
      'kwargs': {},
    });
    if (res is List && res.isNotEmpty) {
      return (res.first as Map<String, dynamic>);
    }
    return null;
  }

  /// Stores the details of warehouse [id].
  Future<void> cacheWarehouseDetail(int id, Map<String, dynamic> detail) =>
      ListCache.write('warehouses/$id', detail);

  /// Returns the cached details of warehouse [id], or null.
  Future<Map<String, dynamic>?> loadCachedWarehouseDetail(int id) async {
    final detail = await ListCache.read('warehouses/$id');
    return detail is Map ? Map<String, dynamic>.from(detail) : null;
  }
}
