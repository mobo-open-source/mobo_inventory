import '../../../core/odoo/odoo_compat.dart';
import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/odoo/odoo_read_group.dart';
import '../../../core/services/list_cache.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/manufacturing_transfer_model.dart';

/// Loads manufacturing orders (`mrp.production`) and caches the default list.
class ManufacturingService {
  /// The states behind the "To Manufacture" list of Odoo's Inventory Overview.
  ///
  /// The dashboard's count and the list it opens both use these, so that their
  /// totals match.
  static const List<String> toManufactureStates = ['confirmed'];

  /// Limits orders to active operation types, as Odoo's Inventory Overview
  /// does.
  ///
  /// Subcontracting orders (`WH/SBC/…`) use an operation type that Odoo creates
  /// archived, so they are never listed.
  static const List<dynamic> overviewTypeDomain = [
    ['picking_type_id.active', '=', true],
  ];

  /// Returns the cached default list, or an empty list when there is none.
  Future<List<ManufacturingTransfer>> loadCachedManufacturing() async {
    final rows = await ListCache.read('manufacturing');
    if (rows is! List) return [];
    return rows
        .map(
          (row) => ManufacturingTransfer.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList();
  }

  /// Stores [items] as the cached default list.
  Future<void> cacheManufacturing(List<ManufacturingTransfer> items) =>
      ListCache.write('manufacturing', items.map((p) => p.toJson()).toList());

  /// Returns the cached order count of each group for [groupBy].
  Future<Map<String, int>> loadCachedGroupSummary(String groupBy) async {
    final counts = await ListCache.read('manufacturing_groups/$groupBy');
    return counts is Map ? Map<String, int>.from(counts) : {};
  }

  /// Stores the order count of each group for [groupBy].
  Future<void> cacheGroupSummary(String groupBy, Map<String, int> summary) =>
      ListCache.write('manufacturing_groups/$groupBy', summary);

  /// Builds the `mrp.production` domain for the list filters.
  ///
  /// Shared by the list and the dashboard's counts. The dates filter on
  /// `create_date`; the search matches the reference, the origin and the
  /// product.
  static List<dynamic> buildDomain({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final domain = <dynamic>[...overviewTypeDomain];

    if (states != null && states.isNotEmpty) {
      if (states.length == 1) {
        domain.add(['state', '=', states.first]);
      } else {
        for (int i = 0; i < states.length - 1; i++) {
          domain.add('|');
        }
        for (final s in states) {
          domain.add(['state', '=', s]);
        }
      }
    }

    domain.addAll(
      odooDayRangeDomain('create_date', start: startDate, end: endDate),
    );

    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add('|');
      domain.add(['origin', 'ilike', searchQuery]);
      domain.add(['product_id', 'ilike', searchQuery]);
    }

    return domain;
  }

  /// Loads one page of orders, the latest created first.
  ///
  /// [domainOverride], a group's own domain, replaces every other filter.
  Future<List<ManufacturingTransfer>> fetchProductions({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 20,
    int offset = 0,
    List<dynamic>? domainOverride,
  }) async {
    final domain =
        domainOverride ??
        buildDomain(
          searchQuery: searchQuery,
          states: states,
          startDate: startDate,
          endDate: endDate,
        );

    final compat = await OdooCompat.current();
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'mrp.production',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': [
          'id',
          'name',
          'state',
          'origin',
          'product_id',
          'product_qty',
          compat.mrpProductionUomField,
          'date_start',
          'date_finished',
          'create_date',
        ],
        'limit': limit,
        'offset': offset,

        'order': 'create_date desc',
      },
    });

    final list = (result as List).cast<Map<String, dynamic>>();
    return list.map((e) => ManufacturingTransfer.fromJson(e)).toList();
  }

  /// Counts the orders matching the filters.
  Future<int> getProductionsCount({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      states: states,
      startDate: startDate,
      endDate: endDate,
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'mrp.production',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  /// Counts the orders of each group, keyed by the group's label.
  ///
  /// [domainsOut] receives each group's Odoo domain under the same key, for
  /// [fetchProductions]'s `domainOverride`.
  Future<Map<String, int>> fetchGroupSummary({
    required String groupByField,
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    Map<String, List<dynamic>>? domainsOut,
  }) async {
    final domain = buildDomain(
      searchQuery: searchQuery,
      states: states,
      startDate: startDate,
      endDate: endDate,
    );

    final result = await OdooReadGroup.counts(
      model: 'mrp.production',
      domain: domain,
      groupBy: groupByField,
    );

    final map = <String, int>{};
    for (final group in result) {
      final key = _extractGroupKey(group, groupByField);
      final count = (group['__count'] ?? 0) as int;
      map[key] = count;
      final rawDomain = group['__domain'];
      domainsOut?[key] = rawDomain is List
          ? List<dynamic>.from(rawDomain)
          : [
              ...domain,
              [groupByField, '=', group[groupByField] ?? false],
            ];
    }
    return map;
  }

  /// The label of a group row, or `Undefined` for an empty value.
  String _extractGroupKey(Map group, String groupByField) {
    final value = group[groupByField];
    if (value == null || value == false) return 'Undefined';
    if (value is List && value.length > 1) return value[1].toString();
    return value.toString();
  }
}
