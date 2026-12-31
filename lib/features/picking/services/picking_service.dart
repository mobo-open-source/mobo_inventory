import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/odoo/odoo_read_group.dart';
import '../../../core/services/list_cache.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/picking_model.dart';

/// Reads `stock.picking` lists, counts and groups from Odoo, and keeps an
/// offline copy of them.
class PickingService {
  PickingService({this.posOrders = false, this.internalTransfers = false});

  /// Whether to list only Point of Sale's pickings, which an outgoing list
  /// otherwise leaves out.
  final bool posOrders;

  /// Whether to list only the types in [internalTransferTypeIds].
  final bool internalTransfers;

  /// Returns the pickings stored by [cachePickings], or an empty list.
  Future<List<Picking>> loadCachedPickings(String cacheName) async {
    final rows = await ListCache.read('pickings/$cacheName');
    if (rows is! List) return [];
    return rows
        .map((row) => Picking.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Stores [pickings] on the device under [cacheName].
  Future<void> cachePickings(String cacheName, List<Picking> pickings) =>
      ListCache.write(
        'pickings/$cacheName',
        pickings.map((p) => p.toJson()).toList(),
      );

  /// Returns the group counts stored by [cacheGroupSummary], or an empty map.
  Future<Map<String, int>> loadCachedGroupSummary(
    String cacheName,
    String groupBy,
  ) async {
    final counts = await ListCache.read('picking_groups/$cacheName/$groupBy');
    return counts is Map ? Map<String, int>.from(counts) : {};
  }

  /// Stores the number of pickings in each group of [groupBy].
  Future<void> cacheGroupSummary(
    String cacheName,
    String groupBy,
    Map<String, int> summary,
  ) => ListCache.write('picking_groups/$cacheName/$groupBy', summary);

  /// The states Odoo's Inventory Overview counts as "To Process"
  /// (`stock.picking.type.count_picking_ready`): only Ready pickings.
  ///
  /// The dashboard's cards and the lists they open both filter by these, so a
  /// card's number is always the total of its list.
  static const List<String> toProcessStates = ['assigned'];

  /// Looks up the Point of Sale operation types, each warehouse's
  /// `pos_type_id`.
  ///
  /// The field comes from Odoo's `pos_stock` module (`point_of_sale` before
  /// Odoo 20). These pickings are outgoing too, but Odoo counts them on a PoS
  /// Orders card of their own and not under Delivery Orders.
  ///
  /// Empty without Point of Sale, or when warehouses cannot be read.
  static Future<List<int>> posPickingTypeIds() async {
    try {
      final fields = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.warehouse',
        'method': 'fields_get',
        'args': [
          ['pos_type_id'],
        ],
        'kwargs': {
          'attributes': ['type'],
        },
      });
      if (fields is! Map || !fields.containsKey('pos_type_id')) return const [];

      final rows = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.warehouse',
        'method': 'search_read',
        'args': [
          [
            ['pos_type_id', '!=', false],
          ],
        ],
        'kwargs': {
          'fields': ['pos_type_id'],
        },
      });
      if (rows is! List) return const [];
      return {
        for (final row in rows)
          if (row is Map && row['pos_type_id'] is List)
            (row['pos_type_id'] as List).first as int,
      }.toList();
    } catch (_) {
      return const [];
    }
  }

  /// Looks up the operation types Odoo shows as "Internal Transfers": each
  /// warehouse's own internal type (`int_type_id`).
  ///
  /// Other internal types (Resupply Subcontractor, and Pick, Pack and Storage
  /// in multi-step routes) have cards of their own in Odoo and are left out, as
  /// are archived types.
  ///
  /// Null when they cannot be read, so the list falls back to every internal
  /// type.
  static Future<List<int>?> internalTransferTypeIds() async {
    try {
      final rows = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.warehouse',
        'method': 'search_read',
        'args': [
          [
            ['int_type_id', '!=', false],
          ],
        ],
        'kwargs': {
          'fields': ['int_type_id'],
        },
      });
      if (rows is! List) return null;
      final ids = {
        for (final row in rows)
          if (row is Map && row['int_type_id'] is List)
            (row['int_type_id'] as List).first as int,
      }.toList();
      if (ids.isEmpty) return const [];

      final active = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.picking.type',
        'method': 'search',
        'args': [
          [
            ['id', 'in', ids],
          ],
        ],
        'kwargs': {},
      });
      if (active is! List) return null;
      return active.whereType<int>().toList();
    } catch (_) {
      return null;
    }
  }

  /// [posPickingTypeIds], looked up once per service (one per list).
  Future<List<int>>? _posTypeIds;

  /// [internalTransferTypeIds], looked up once per service (one per list).
  Future<List<int>?>? _internalTypeIds;

  /// Returns the operation types a list of [pickingTypeCode] leaves out: the
  /// Point of Sale ones for an outgoing list.
  Future<List<int>> _excludedTypeIds(String pickingTypeCode) {
    if (posOrders || pickingTypeCode != 'outgoing') {
      return Future.value(const []);
    }
    return _posTypeIds ??= posPickingTypeIds();
  }

  /// Returns the operation types a PoS Orders or Internal Transfers list is
  /// limited to, or null for a list without such a limit.
  Future<List<int>?> _onlyTypeIds() async {
    if (posOrders) return _posTypeIds ??= posPickingTypeIds();
    if (internalTransfers) {
      return _internalTypeIds ??= internalTransferTypeIds();
    }
    return null;
  }

  /// Builds the `stock.picking` domain for one operation type and the list
  /// filters. The lists and the dashboard's counts share it.
  ///
  /// [pickingTypeIds] limits it to those operation types, and
  /// [excludedPickingTypeIds] leaves those out.
  static List<dynamic> buildDomain({
    required String pickingTypeCode,
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? pickingTypeIds,
    List<int> excludedPickingTypeIds = const [],
  }) {
    final domain = <dynamic>[];

    domain.add(['picking_type_code', '=', pickingTypeCode]);
    if (pickingTypeIds != null) {
      domain.add(['picking_type_id', 'in', pickingTypeIds]);
    }
    if (excludedPickingTypeIds.isNotEmpty) {
      domain.add(['picking_type_id', 'not in', excludedPickingTypeIds]);
    }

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
      odooDayRangeDomain('scheduled_date', start: startDate, end: endDate),
    );

    if (searchQuery != null && searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add('|');
      domain.add(['origin', 'ilike', searchQuery]);
      domain.add(['partner_id', 'ilike', searchQuery]);
    }

    return domain;
  }

  /// Fetches one page of the pickings that match the filters.
  ///
  /// A [domainOverride], such as a group's domain from [fetchGroupSummary],
  /// replaces them all. Returns an empty list when there is no usable client.
  Future<List<Picking>> fetchPickings({
    required String pickingTypeCode,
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
          pickingTypeCode: pickingTypeCode,
          searchQuery: searchQuery,
          states: states,
          startDate: startDate,
          endDate: endDate,
          pickingTypeIds: await _onlyTypeIds(),
          excludedPickingTypeIds: await _excludedTypeIds(pickingTypeCode),
        );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': [
          'id',
          'name',
          'state',
          'origin',
          'partner_id',
          'picking_type_id',
          'picking_type_code',
          'scheduled_date',
        ],
        'limit': limit,
        'offset': offset,
        'order': 'scheduled_date desc',
      },
    });

    final list = (result as List).cast<Map<String, dynamic>>();
    return list.map((e) => Picking.fromJson(e)).toList();
  }

  /// Counts the pickings that match the filters, or returns 0 when there is no
  /// usable client.
  Future<int> getPickingCount({
    required String pickingTypeCode,
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final domain = buildDomain(
      pickingTypeCode: pickingTypeCode,
      searchQuery: searchQuery,
      states: states,
      startDate: startDate,
      endDate: endDate,
      pickingTypeIds: await _onlyTypeIds(),
      excludedPickingTypeIds: await _excludedTypeIds(pickingTypeCode),
    );

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  /// Counts the matching pickings per group of [groupByField], by group label.
  ///
  /// [domainsOut] is filled with each group's Odoo domain, under the same
  /// labels. Returns an empty map when the request fails.
  Future<Map<String, int>> fetchGroupSummary({
    required String pickingTypeCode,
    required String groupByField,
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    Map<String, List<dynamic>>? domainsOut,
  }) async {
    final domain = buildDomain(
      pickingTypeCode: pickingTypeCode,
      searchQuery: searchQuery,
      states: states,
      startDate: startDate,
      endDate: endDate,
      pickingTypeIds: await _onlyTypeIds(),
      excludedPickingTypeIds: await _excludedTypeIds(pickingTypeCode),
    );

    final result = await OdooReadGroup.counts(
      model: 'stock.picking',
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

  /// Returns the name a group is shown under.
  ///
  /// Odoo returns selection fields as their raw key (priority `'1'`, state
  /// `'assigned'`), so those are translated here.
  String _extractGroupKey(Map group, String groupByField) {
    final value = group[groupByField];
    if (value == null || value == false) {
      if (groupByField == 'priority') return 'Normal';
      if (groupByField.contains('date')) return 'No Date';
      return 'Not Set';
    }
    if (value is List && value.length > 1) return value[1].toString();
    switch (groupByField) {
      case 'priority':
        return value.toString() == '1' ? 'Urgent' : 'Normal';
      case 'state':
        return _stateLabels[value.toString()] ?? value.toString();
    }
    return value.toString();
  }

  static const Map<String, String> _stateLabels = {
    'draft': 'Draft',
    'waiting': 'Waiting Another Operation',
    'confirmed': 'Waiting',
    'assigned': 'Ready',
    'done': 'Done',
    'cancel': 'Cancelled',
  };
}
