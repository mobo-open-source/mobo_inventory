import 'package:mobo_inv_app/core/services/odoo_session_manager.dart';
import '../models/replenishment_orderpoint.dart';
import '../../../core/odoo/odoo_compat.dart';
import '../../../core/odoo/odoo_read_group.dart';

/// One group of a server-side group-by.
///
/// [value] is the raw group-by value, a record id or `false` for none, and
/// [count] is the number of orderpoints in the group.
class ReplenishmentGroup {
  final String key;
  final String label;
  final dynamic value;
  final int count;

  const ReplenishmentGroup({
    required this.key,
    required this.label,
    required this.value,
    required this.count,
  });
}

/// Reads, orders and edits reordering rules (`stock.warehouse.orderpoint`).
class ReplenishmentService {
  /// Builds the domain for the filters of Odoo's Replenishment screen.
  ///
  /// * [triggers]: its Manual and Automatic filters; both together list either.
  /// * [panelTrigger]: its Trigger side panel; null is All.
  /// * [archived]: its Archived filter.
  ///
  /// The panel narrows the filters: Manual and Automatic with the panel on
  /// Manual list manual rules only.
  List<dynamic> buildDomain({
    String? searchQuery,
    bool notSnoozed = true,
    bool toReorder = false,
    Set<String> triggers = const {},
    String? panelTrigger,
    bool archived = false,
  }) {
    final domain = <dynamic>[];
    if (archived) domain.add(['active', '=', false]);
    if (notSnoozed) {
      domain.add('|');
      domain.add(['snoozed_until', '=', false]);
      domain.add(['snoozed_until', '<=', _odooDate(DateTime.now())]);
    }
    if (toReorder) {
      domain.add(['qty_to_order', '>', 0.0]);
    }
    if (triggers.length == 1) {
      domain.add(['trigger', '=', triggers.first]);
    } else if (triggers.isNotEmpty) {
      domain.add(['trigger', 'in', triggers.toList()..sort()]);
    }
    if (panelTrigger != null) domain.add(['trigger', '=', panelTrigger]);
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim();
      domain.add('|');
      domain.add('|');
      domain.add(['name', 'ilike', q]);
      domain.add(['product_id', 'ilike', q]);
      domain.add(['location_id', 'ilike', q]);
    }
    return domain;
  }

  /// Creates the manual orderpoints for products whose forecast is negative.
  ///
  /// Runs `action_open_orderpoints`, as opening Odoo's Replenishment menu does;
  /// it also removes the ones already refilled. Odoo creates these orderpoints
  /// only when asked, so a list read without this call misses recent shortages.
  /// The action it returns is meant for the web client and is ignored.
  Future<void> generateManualOrderpoints() async {
    await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'action_open_orderpoints',
      'args': [],
      'kwargs': {},
    });
  }

  /// Loads the orderpoints matching [domain], by product and location.
  ///
  /// A null [limit] loads every match.
  Future<List<ReplenishmentOrderpoint>> fetchOrderpoints({
    required List<dynamic> domain,
    int? limit = 80,
    int offset = 0,
  }) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'fields': [],
        if (limit != null) 'limit': limit,
        'offset': offset,
        'order': 'product_id, location_id, id',
        'domain': domain,
      },
    });
    final list = (result as List).cast<Map<String, dynamic>>();
    return list.map((e) => ReplenishmentOrderpoint.fromJson(e)).toList();
  }

  /// Counts the orderpoints matching [domain].
  Future<int> getCount({required List<dynamic> domain}) async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return (res as num).toInt();
  }

  /// Counts the orderpoints matching [domain] per value of [groupByField].
  ///
  /// Counting on the server covers every record, not just one page. When
  /// grouping on `product_category_id` fails, as it is not stored on Odoo 19,
  /// the category is grouped through the product instead.
  Future<List<ReplenishmentGroup>> fetchGroups({
    required List<dynamic> domain,
    required String groupByField,
  }) async {
    Future<dynamic> readGroup(String field) => OdooReadGroup.counts(
      model: 'stock.warehouse.orderpoint',
      domain: domain,
      groupBy: field,
    );

    String field = groupByField;
    dynamic result;
    try {
      result = await readGroup(field);
    } catch (_) {
      if (groupByField != 'product_category_id') rethrow;
      field = 'product_id.categ_id';
      result = await readGroup(field);
    }

    final groups = <ReplenishmentGroup>[];
    if (result is List) {
      for (final g in result) {
        if (g is! Map) continue;
        final raw = g[field];
        final value = raw is List && raw.isNotEmpty ? raw[0] : false;
        final label = raw is List && raw.length > 1
            ? raw[1].toString()
            : _undefinedLabel(groupByField);
        groups.add(
          ReplenishmentGroup(
            key: '$groupByField:$value',
            label: label,
            value: value,
            count: (g['__count'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }
    return groups;
  }

  /// The label of the group whose [field] is empty.
  static String _undefinedLabel(String field) {
    switch (field) {
      case 'warehouse_id':
        return 'No Warehouse';
      case 'location_id':
        return 'No Location';
      case 'product_category_id':
        return 'No Category';
      default:
        return 'No Product';
    }
  }

  /// Orders [ids], as Odoo's "Order" button does (`action_replenish`).
  ///
  /// Returns the name of the generated order, such as `P00012`, or null when
  /// Odoo reports none; it names the order only for a single record. A
  /// procurement failure arrives as a `RedirectWarning`; see
  /// `ReplenishmentError.from`.
  Future<String?> actionReplenish({required List<int> ids}) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'action_replenish',
      'args': [ids],
      'kwargs': {},
    });
    return _generatedOrderName(result);
  }

  /// Automates [ids], as Odoo's "Automate" button does
  /// (`action_replenish_auto`).
  ///
  /// Sets the trigger to `auto` and orders at once, in one transaction: when
  /// the order fails, the trigger does not change either.
  Future<String?> actionReplenishAuto({required List<int> ids}) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'action_replenish_auto',
      'args': [ids],
      'kwargs': {},
    });
    return _generatedOrderName(result);
  }

  /// The label of the first link in the notification Odoo answers with.
  static String? _generatedOrderName(dynamic result) {
    if (result is! Map) return null;
    final params = result['params'];
    if (params is! Map) return null;
    final links = params['links'];
    if (links is List && links.isNotEmpty && links.first is Map) {
      final label = (links.first as Map)['label']?.toString();
      if (label != null && label.isNotEmpty && label != 'false') return label;
    }
    return null;
  }

  /// Snoozes [ids] through Odoo's Snooze wizard (`stock.orderpoint.snooze`).
  ///
  /// `snoozed_until` must be sent along with `predefined_date`. The wizard
  /// fills it in an `@api.onchange`, which never runs for a call over RPC, and
  /// `action_snooze` with an empty date clears the snooze instead of setting
  /// it.
  ///
  /// Returns the date the orderpoints are snoozed until.
  Future<DateTime> snoozeOrderpoints({
    required List<int> ids,
    required String predefinedDate,
    DateTime? customDate,
  }) async {
    final until = snoozeDateFor(predefinedDate, customDate: customDate);
    final context = {
      'active_model': 'stock.warehouse.orderpoint',
      'active_ids': ids,
    };

    final created = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.orderpoint.snooze',
      'method': 'create',
      'args': [
        {
          'orderpoint_ids': [
            [6, 0, ids],
          ],
          'predefined_date': predefinedDate,
          'snoozed_until': _odooDate(until),
        },
      ],
      'kwargs': {'context': context},
    });
    final int wizardId = created is num
        ? created.toInt()
        : int.parse(created.toString());

    await OdooSessionManager.callKwWithCompany({
      'model': 'stock.orderpoint.snooze',
      'method': 'action_snooze',
      'args': [
        [wizardId],
      ],
      'kwargs': {'context': context},
    });
    return until;
  }

  /// The date Odoo's snooze wizard picks for [predefinedDate].
  ///
  /// Today plus one day, week or month, or [customDate] for `custom`. A month
  /// ends on its last day at the latest: 31 January gives 28 or 29 February.
  static DateTime snoozeDateFor(String predefinedDate, {DateTime? customDate}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (predefinedDate) {
      case 'day':
        return DateTime(today.year, today.month, today.day + 1);
      case 'week':
        return DateTime(today.year, today.month, today.day + 7);
      case 'month':
        final lastDayOfNextMonth = DateTime(today.year, today.month + 2, 0).day;
        final day = today.day > lastDayOfNextMonth
            ? lastDayOfNextMonth
            : today.day;
        return DateTime(today.year, today.month + 1, day);
      case 'custom':
        if (customDate == null) {
          throw ArgumentError('A custom snooze needs a date');
        }
        return DateTime(customDate.year, customDate.month, customDate.day);
      default:
        throw ArgumentError('Unknown snooze option: $predefinedDate');
    }
  }

  /// Formats [d] as Odoo's `yyyy-MM-dd` date.
  static String _odooDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Loads the internal locations an orderpoint of [companyId] can be moved to.
  ///
  /// Odoo rejects another company's location on save, so only the company's own
  /// and the shared ones are listed.
  Future<List<Map<String, dynamic>>> fetchLocations({int? companyId}) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.location',
      'method': 'search_read',
      'args': [
        [
          ['usage', '=', 'internal'],
          if (companyId != null)
            [
              'company_id',
              'in',
              [companyId, false],
            ],
        ],
      ],
      'kwargs': {
        'fields': ['id', 'complete_name'],
        'order': 'complete_name asc',
      },
    });
    return (result as List).cast<Map<String, dynamic>>();
  }

  /// Writes the given values on orderpoint [id], leaving out the null ones.
  ///
  /// [manualToOrderQty] overrides the quantity Odoo computes from the minimum
  /// and maximum until the rule is ordered, so pass it only when the user
  /// changed it. See [OdooCompat.orderpointManualQtyField].
  Future<void> updateOrderpointValues({
    required int id,
    double? minQty,
    double? maxQty,
    double? manualToOrderQty,
    int? locationId,
  }) async {
    final Map<String, dynamic> vals = {};
    if (locationId != null) vals['location_id'] = locationId;
    if (minQty != null) vals['product_min_qty'] = minQty;
    if (maxQty != null) vals['product_max_qty'] = maxQty;
    if (manualToOrderQty != null) {
      final compat = await OdooCompat.current();
      vals[compat.orderpointManualQtyField] = manualToOrderQty;
    }

    if (vals.isEmpty) return;

    await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'write',
      'args': [
        [id],
        vals,
      ],
      'kwargs': {},
    });
  }
}
