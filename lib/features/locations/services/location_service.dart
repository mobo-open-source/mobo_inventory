import '../../../core/services/list_cache.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/location_model.dart';

/// Reads and creates `stock.location` records, and caches the last list on the
/// device.
class LocationService {
  /// The cache entry of the list under [parentId], or of the full list.
  static String _cacheName(int? parentId) => 'locations/${parentId ?? 'all'}';

  /// Reads the cached list; empty when there is none or it cannot be read.
  Future<List<StockLocation>> loadCachedLocations({int? parentId}) async {
    final rows = await ListCache.read(_cacheName(parentId));
    if (rows is! List) return [];
    return rows
        .map(
          (row) =>
              StockLocation.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  /// Caches [items] as the list under [parentId].
  Future<void> cacheLocations(List<StockLocation> items, {int? parentId}) =>
      ListCache.write(
        _cacheName(parentId),
        items.map((e) => e.toJson()).toList(),
      );

  /// The domain term for a usage filter, or null for no restriction.
  ///
  /// One usage is an exact match; several match any of them (Odoo's `in`).
  static List<dynamic>? usageTerm(List<String> usages) {
    if (usages.isEmpty) return null;
    return usages.length == 1
        ? ['usage', '=', usages.first]
        : ['usage', 'in', usages];
  }

  /// Builds the search domain for the active filters.
  ///
  /// The list and its count both use it, so the pager's total always matches
  /// the rows. Which companies' locations are visible depends on the company
  /// context every call carries, not on a term here.
  static List<dynamic> buildDomain({
    String? searchQuery,
    List<String> usages = const ['internal'],
    int? parentId,
  }) {
    final domain = <dynamic>[];

    final usageTerm = LocationService.usageTerm(usages);
    if (usageTerm != null) domain.add(usageTerm);

    if (parentId != null) {
      domain.add(['id', 'child_of', parentId]);
    }

    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add(['complete_name', 'ilike', searchQuery]);
    }
    return domain;
  }

  /// Fetches the locations matching the filters, ordered by full name.
  ///
  /// A null [limit] fetches every match.
  Future<List<StockLocation>> fetchLocations({
    String? searchQuery,
    List<String> usages = const ['internal'],
    int? parentId,
    int? limit = 30,
    int offset = 0,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      usages: usages,
      parentId: parentId,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.location',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': ['id', 'name', 'complete_name', 'usage', 'location_id'],
        'limit': limit,
        'offset': offset,
        'order': 'complete_name asc',
      },
    });

    final list = (result as List).cast<Map<String, dynamic>>();
    return list.map((json) => StockLocation.fromJson(json)).toList();
  }

  /// Counts the locations [fetchLocations] matches across all pages.
  Future<int> getLocationsCount({
    String? searchQuery,
    List<String> usages = const ['internal'],
    int? parentId,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      usages: usages,
      parentId: parentId,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.location',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  /// Creates a location, optionally under [parentId], and returns its id.
  Future<int> createLocation({
    required String name,
    String usage = 'internal',
    int? parentId,
  }) async {
    final payload = <String, dynamic>{'name': name, 'usage': usage};
    if (parentId != null) payload['location_id'] = parentId;

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.location',
      'method': 'create',
      'args': [payload],
      'kwargs': {},
    });
    return (result as int);
  }
}
