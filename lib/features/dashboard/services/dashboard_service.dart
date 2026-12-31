import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/odoo/odoo_user_groups.dart';
import '../../../core/services/access_rights_service.dart';
import '../../../core/services/odoo_metadata_service.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../manufacturing/services/manufacturing_service.dart';
import '../../picking/services/picking_service.dart';
import '../../replenishment/services/replenishment_service.dart';
import '../models/dashboard_stats.dart';
import '../models/recent_activity.dart';
import '../models/negative_quant.dart';
import '../models/today_activity.dart';
import '../models/replenishment_need.dart';

/// Reads the dashboard's figures and lists from Odoo.
///
/// Every call runs through [OdooSessionManager.callKwWithCompany], so it covers
/// the same companies as the list each card opens.
///
/// A model the user may not read is skipped rather than queried. The Dashboard
/// is the one tab every user has, and an access error would replace the whole
/// overview with an error screen.
class DashboardService {
  DashboardService({Future<bool> Function(String model)? canRead})
    : _canRead =
          canRead ??
          ((model) => AccessRightsService.instance.check(model, 'read'));

  /// Whether the user may read a model.
  ///
  /// Fails open: when Odoo gives no answer, the query runs and reports its own
  /// error.
  final Future<bool> Function(String model) _canRead;

  /// Limits quants to stock held in a warehouse or in transit.
  ///
  /// Virtual locations (vendors, customers, inventory adjustment, production,
  /// scrap) go negative by design. Odoo's own stock views use the same scope.
  static const List<dynamic> _storedStockDomain = [
    'location_id.usage',
    'in',
    ['internal', 'transit'],
  ];

  /// Fetches the overview counts and which cards the user may see.
  Future<DashboardStats> fetchDashboardStats() async {
    final readable = await Future.wait([
      _canRead('stock.warehouse'),
      _canRead('stock.location'),
      _canRead('stock.picking'),
      _canRead('stock.quant'),
    ]);
    final canReadWarehouses = readable[0];
    final canReadLocations = readable[1];
    final canReadPickings = readable[2];
    final canReadQuants = readable[3];

    // Odoo's Storage Locations setting. The card stays when it can't be read.
    final showLocations =
        canReadLocations &&
        (await OdooUserGroups.settingEnabled(OdooUserGroups.multiLocations) ??
            true);

    Future<int> none() => Future<int>.value(0);

    // Odoo's Inventory Overview counts PoS transfers on a card of their own,
    // and only each warehouse's own Internal Transfers type as internal.
    final typeLookups = await Future.wait<List<int>?>([
      canReadPickings
          ? PickingService.posPickingTypeIds()
          : Future.value(const <int>[]),
      canReadPickings
          ? PickingService.internalTransferTypeIds()
          : Future.value(null),
    ]);
    final posTypeIds = typeLookups[0]!;
    final internalTypeIds = typeLookups[1];

    final results = await Future.wait<Object?>([
      // An empty domain gives Odoo's Warehouses list: the active ones of the
      // allowed companies.
      canReadWarehouses ? _count('stock.warehouse', const []) : none(),
      showLocations
          ? _count('stock.location', const [
              ['usage', '=', 'internal'],
            ])
          : none(),
      // Odoo's "To Process": the domain the card's list opens with.
      canReadPickings
          ? _toProcessCount('outgoing', excludedPickingTypeIds: posTypeIds)
          : none(),
      canReadPickings ? _toProcessCount('incoming') : none(),
      canReadPickings
          ? _toProcessCount('internal', pickingTypeIds: internalTypeIds)
          : none(),
      canReadQuants
          ? _count('stock.quant', const [
              ['quantity', '<', 0],
              _storedStockDomain,
            ])
          : none(),
      _fetchManufacturingCounts(),
      posTypeIds.isNotEmpty
          ? _toProcessCount('outgoing', pickingTypeIds: posTypeIds)
          : none(),
    ]);

    final readyToDeliver = results[2] as int;
    final readyToReceive = results[3] as int;
    final readyToTransfer = results[4] as int;
    final manufacturing = results[6] as ({int toManufacture, int ready})?;

    return DashboardStats(
      totalWarehouses: results[0] as int,
      totalLocations: results[1] as int,
      deliveryOrders: readyToDeliver,
      readyToDeliver: readyToDeliver,
      receipts: readyToReceive,
      readyToReceive: readyToReceive,
      internalTransfers: readyToTransfer,
      readyToTransfer: readyToTransfer,
      manufacturingOrders: manufacturing?.toManufacture ?? 0,
      readyToProduce: manufacturing?.ready ?? 0,
      negativeQuants: results[5] as int,
      posOrders: results[7] as int,
      showWarehouses: canReadWarehouses,
      showLocations: showLocations,
      showPickings: canReadPickings,
      showManufacturing: manufacturing != null,
      showPosOrders: posTypeIds.isNotEmpty,
    );
  }

  /// Counts the transfers of [pickingTypeCode] that Odoo calls "To Process".
  ///
  /// Uses the domain of the list the card opens, so both show the same number.
  /// [pickingTypeIds] and [excludedPickingTypeIds] split the PoS operation
  /// types from the rest.
  Future<int> _toProcessCount(
    String pickingTypeCode, {
    List<int>? pickingTypeIds,
    List<int> excludedPickingTypeIds = const [],
  }) => _count(
    'stock.picking',
    PickingService.buildDomain(
      pickingTypeCode: pickingTypeCode,
      states: PickingService.toProcessStates,
      pickingTypeIds: pickingTypeIds,
      excludedPickingTypeIds: excludedPickingTypeIds,
    ),
  );

  /// Counts the confirmed manufacturing orders, and those with every component
  /// reserved.
  ///
  /// Null when manufacturing should not be shown: the user may not read the
  /// orders, the `mrp` module isn't installed, or the count failed. Never
  /// throws, so manufacturing can't take the rest of the dashboard down.
  Future<({int toManufacture, int ready})?> _fetchManufacturingCounts() async {
    try {
      if (!await _canRead('mrp.production')) return null;
      if (!await OdooMetadataService.hasModel('mrp.production')) return null;

      final domain = ManufacturingService.buildDomain(
        states: ManufacturingService.toManufactureStates,
      );
      final counts = await Future.wait([
        _count('mrp.production', domain),
        _count('mrp.production', [
          ...domain,
          ['reservation_state', '=', 'assigned'],
        ]),
      ]);
      return (toManufacture: counts[0], ready: counts[1]);
    } catch (_) {
      return null;
    }
  }

  Future<int> _count(String model, List<dynamic> domain) async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return res as int;
  }

  /// Fetches the [limit] transfers changed last, cancelled ones excluded.
  Future<List<RecentActivity>> fetchRecentActivities({int limit = 10}) async {
    if (!await _canRead('stock.picking')) return [];
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'search_read',
      'args': [
        [
          [
            'state',
            'not in',
            ['cancel'],
          ],
        ],
      ],
      'kwargs': {
        'fields': [
          'id',
          'name',
          'picking_type_code',
          'state',
          'scheduled_date',
          'write_date',
        ],
        'order': 'write_date desc',
        'limit': limit,
      },
    });

    if (res is List) {
      return res
          .whereType<Map<String, dynamic>>()
          .map((e) => RecentActivity.fromPicking(e))
          .toList();
    }
    return [];
  }

  /// Fetches the [limit] most negative lines of Odoo's Physical Inventory.
  ///
  /// Odoo may split one line's stock over several quants (see
  /// [NegativeQuant.sumNegativeLines]). Every quant of the products and
  /// locations that are short is therefore read and summed, not just the
  /// negative ones.
  Future<List<NegativeQuant>> fetchNegativeQuants({int limit = 4}) async {
    if (!await _canRead('stock.quant')) return [];
    final short = await _searchReadQuants(
      [
        ['quantity', '<', 0],
        _storedStockDomain,
      ],
      const ['product_id', 'location_id'],
    );
    if (short.isEmpty) return [];

    List<int> idsOf(String field) => {
      for (final q in short)
        if (q[field] case [final int id, ...]) id,
    }.toList();

    final quants = await _searchReadQuants(
      [
        ['product_id', 'in', idsOf('product_id')],
        ['location_id', 'in', idsOf('location_id')],
        _storedStockDomain,
      ],
      const ['id', 'quantity', ...NegativeQuant.mergeKey],
    );
    return NegativeQuant.sumNegativeLines(quants).take(limit).toList();
  }

  /// Reads every quant matching [domain].
  Future<List<Map<String, dynamic>>> _searchReadQuants(
    List<dynamic> domain,
    List<String> fields,
  ) async {
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.quant',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {'fields': fields},
    });
    return res is List ? res.whereType<Map<String, dynamic>>().toList() : [];
  }

  /// Fetches the user's stock and manufacturing activities due today or
  /// overdue.
  Future<List<TodayActivity>> fetchTodayActivities({int limit = 4}) async {
    final session = await OdooSessionManager.getCurrentSession();
    final uid = session?.userId;
    if (uid == null) return [];

    final today = DateTime.now();
    final todayStr = today.toIso8601String().substring(0, 10);
    final domain = [
      ['user_id', '=', uid],
      [
        'res_model',
        'in',
        ['stock.picking', 'stock.move', 'stock.quant', 'mrp.production'],
      ],
      ['date_deadline', '<=', todayStr],
    ];

    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'mail.activity',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': [
          'id',
          'res_model',
          'res_id',
          'summary',
          'note',
          'date_deadline',
        ],
        'order': 'date_deadline asc, id desc',
        'limit': limit,
      },
    });

    if (res is List) {
      return res
          .whereType<Map<String, dynamic>>()
          .map((e) => TodayActivity.fromMap(e))
          .toList();
    }
    return [];
  }

  /// Counts the open receipts scheduled for today.
  Future<int> fetchIncomingTodayCount() async {
    return await _todayCount('incoming');
  }

  /// Counts the open deliveries scheduled for today.
  Future<int> fetchOutgoingTodayCount() async {
    return await _todayCount('outgoing');
  }

  /// Counts the open transfers of [pickingTypeCode] scheduled on the user's
  /// local day.
  ///
  /// Draft, done and cancelled ones are left out.
  Future<int> _todayCount(String pickingTypeCode) async {
    if (!await _canRead('stock.picking')) return 0;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day + 1);
    final res = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'search_count',
      'args': [
        [
          ['picking_type_code', '=', pickingTypeCode],
          [
            'state',
            'in',
            ['waiting', 'confirmed', 'assigned'],
          ],
          ['scheduled_date', '>=', formatOdooDateTime(start)],
          ['scheduled_date', '<', formatOdooDateTime(end)],
        ],
      ],
      'kwargs': {},
    });
    return res as int;
  }

  /// Fetches the rules Odoo's Replenishment screen lists by default, most to
  /// order first.
  ///
  /// Quantities must come from the orderpoint, which Odoo computes from the
  /// forecast at its own location. The product's company-wide stock would flag
  /// shortfalls that incoming receipts already cover.
  Future<List<ReplenishmentNeed>> fetchReplenishmentNeeds({
    int limit = 4,
  }) async {
    if (!await _canRead('stock.warehouse.orderpoint')) return [];
    final orderpoints = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.warehouse.orderpoint',
      'method': 'search_read',
      'args': [
        ReplenishmentService().buildDomain(toReorder: true, triggers: const {}),
      ],
      'kwargs': {
        'fields': [
          'id',
          'product_id',
          'location_id',
          'product_min_qty',
          'product_max_qty',
          'qty_on_hand',
          'qty_forecast',
          'qty_to_order',
        ],
        // `qty_to_order` isn't stored on every release, so the server can't
        // sort by it. The largest are picked out below.
        'limit': 200,
      },
    });

    if (orderpoints is! List) return [];

    final needs = orderpoints
        .whereType<Map<String, dynamic>>()
        .map(ReplenishmentNeed.fromOrderpoint)
        .whereType<ReplenishmentNeed>()
        .where((n) => n.toOrder > 0)
        .toList();

    needs.sort((a, b) => b.toOrder.compareTo(a.toOrder));
    return needs.length > limit ? needs.sublist(0, limit) : needs;
  }
}
