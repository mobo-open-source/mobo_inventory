import 'package:flutter/material.dart';
import '../models/replenishment_orderpoint.dart';
import '../services/replenishment_service.dart';

/// Holds the replenishment list with its filters, paging and groups.
class ReplenishmentProvider with ChangeNotifier {
  final ReplenishmentService _service = ReplenishmentService();

  /// The Trigger panel choice Odoo's Replenishment screen opens with.
  static const String _defaultPanelTrigger = 'manual';

  /// Whether the To Reorder filter is on when the screen opens, as in Odoo.
  static const bool _defaultToReorder = true;

  /// Rows loaded for one expanded group; a larger group shows a note.
  static const int groupPageSize = 200;

  final int _pageSize = 80;
  int _currentPage = 0;
  bool _isLoading = false;
  String _searchQuery = '';
  bool _notSnoozed = true;
  bool _toReorder = _defaultToReorder;
  Set<String> _triggers = const {};
  String? _panelTrigger = _defaultPanelTrigger;
  bool _archived = false;
  int _totalCount = 0;
  String? _error;
  String? _selectedGroupBy;
  bool _hasLoadedOnce = false;

  /// Identifies the latest list load.
  ///
  /// A response that carries an earlier id is dropped, so that a slow request
  /// never replaces the rows of the one started after it.
  int _requestId = 0;

  List<ReplenishmentOrderpoint> _items = [];
  List<ReplenishmentGroup> _groups = [];
  final Map<String, List<ReplenishmentOrderpoint>> _groupItems = {};
  final Set<String> _loadingGroups = {};
  final Set<String> _failedGroups = {};

  List<ReplenishmentOrderpoint> get items => _items;

  List<ReplenishmentGroup> get groups => _groups;

  List<ReplenishmentOrderpoint>? itemsForGroup(String key) => _groupItems[key];

  bool isGroupLoading(String key) => _loadingGroups.contains(key);

  /// Whether the rows of group [key] failed to load.
  ///
  /// Such a group is not retried until the user asks.
  bool isGroupFailed(String key) => _failedGroups.contains(key);

  bool get isLoading => _isLoading;

  String? get error => _error;

  int get totalCount => _totalCount;

  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;

  bool get canGoToPreviousPage => _currentPage > 0;

  int get currentStartIndex => (_currentPage * _pageSize) + 1;

  int get currentEndIndex => (_currentPage + 1) * _pageSize > _totalCount
      ? _totalCount
      : (_currentPage + 1) * _pageSize;

  String? get selectedGroupBy => _selectedGroupBy;

  bool get isGrouped => _selectedGroupBy != null;

  bool get notSnoozed => _notSnoozed;

  bool get toReorder => _toReorder;

  /// Odoo's Manual and Automatic filters (`manual`, `auto`).
  ///
  /// Both together list either; an empty set sets no limit.
  Set<String> get triggers => _triggers;

  /// Odoo's Trigger side panel: `manual`, `auto`, or null for All.
  String? get panelTrigger => _panelTrigger;

  /// Odoo's Archived filter.
  bool get archived => _archived;

  String get searchQuery => _searchQuery;

  bool get hasLoadedOnce => _hasLoadedOnce;

  /// Whether nothing is loaded for the current mode, grouped or not.
  bool get isEmpty => isGrouped ? _groups.isEmpty : _items.isEmpty;

  /// How many filters are on, counted as Odoo counts its facets.
  ///
  /// Manual and Automatic together are one. The Trigger panel is not a facet in
  /// Odoo and is not counted.
  int get activeFilterCount {
    int count = 0;
    if (_triggers.isNotEmpty) count++;
    if (_toReorder) count++;
    if (_notSnoozed) count++;
    if (_archived) count++;
    return count;
  }

  List<dynamic> get _domain => _service.buildDomain(
    searchQuery: _searchQuery,
    notSnoozed: _notSnoozed,
    toReorder: _toReorder,
    triggers: _triggers,
    panelTrigger: _panelTrigger,
    archived: _archived,
  );

  /// The range on screen and the total, such as `1-80/214`.
  String getPaginationText() {
    if (_totalCount == 0 && _items.isEmpty) return '0 items';
    if (_totalCount == 0) return '${_items.length} items';
    return '$currentStartIndex-$currentEndIndex/$_totalCount';
  }

  /// The orderpoint generation in flight, shared by overlapping loads so that
  /// Odoo runs it once.
  Future<void>? _generating;

  /// Reloads the first page, or the groups when grouped.
  ///
  /// Arguments left null keep their current value. [syncShortages] first has
  /// Odoo create the orderpoints for recent shortages; see
  /// [ReplenishmentService.generateManualOrderpoints]. That scans every
  /// product, so it is meant for opening and refreshing the list, not for a
  /// search or a filter change.
  Future<void> fetch({
    String? searchQuery,
    bool? notSnoozed,
    bool? toReorder,
    Set<String>? triggers,
    bool forceRefresh = false,
    bool syncShortages = false,
  }) async {
    if (searchQuery != null) _searchQuery = searchQuery;
    if (notSnoozed != null) _notSnoozed = notSnoozed;
    if (toReorder != null) _toReorder = toReorder;
    if (triggers != null) _triggers = Set.unmodifiable(triggers);
    _currentPage = 0;
    if (syncShortages) await _generateManualOrderpoints();
    if (isGrouped) {
      await _loadGroups();
    } else {
      await _loadPage(withCount: true);
    }
  }

  /// Has Odoo create the orderpoints for recent shortages, ignoring a failure.
  ///
  /// A user without the rights Odoo asks for still sees the orderpoints that
  /// exist.
  Future<void> _generateManualOrderpoints() async {
    _isLoading = true;
    notifyListeners();
    _generating ??= _service.generateManualOrderpoints().whenComplete(
      () => _generating = null,
    );
    try {
      await _generating;
    } catch (_) {}
  }

  /// Loads the rows of [_currentPage], and the total when [withCount] is true.
  Future<void> _loadPage({bool withCount = false}) async {
    final requestId = ++_requestId;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final domain = _domain;
      final results = await Future.wait([
        _service.fetchOrderpoints(
          domain: domain,
          limit: _pageSize,
          offset: _currentPage * _pageSize,
        ),
        if (withCount) _service.getCount(domain: domain),
      ]);
      if (requestId != _requestId) return;
      _items = results[0] as List<ReplenishmentOrderpoint>;
      if (withCount) _totalCount = results[1] as int;
    } catch (e) {
      if (requestId != _requestId) return;
      _error = e.toString();
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }
  }

  /// Loads the group summary, then reloads every group that was open.
  Future<void> _loadGroups() async {
    final requestId = ++_requestId;
    final openKeys = _groupItems.keys.toSet();
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final groups = await _service.fetchGroups(
        domain: _domain,
        groupByField: _selectedGroupBy!,
      );
      if (requestId != _requestId) return;
      _groups = groups;
      _totalCount = groups.fold(0, (sum, g) => sum + g.count);
      _groupItems.clear();
      _loadingGroups.clear();
      _failedGroups.clear();
    } catch (e) {
      if (requestId != _requestId) return;
      _error = e.toString();
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }

    if (requestId != _requestId) return;
    for (final g in _groups) {
      if (openKeys.contains(g.key)) loadGroup(g.key);
    }
  }

  /// Loads up to [groupPageSize] rows of a group the first time it is expanded.
  ///
  /// [force] reloads a group that is already loaded.
  Future<void> loadGroup(String key, {bool force = false}) async {
    if (_loadingGroups.contains(key)) return;
    if (!force && _groupItems.containsKey(key)) return;
    final group = _groups.where((g) => g.key == key).firstOrNull;
    if (group == null || _selectedGroupBy == null) return;

    final requestId = _requestId;
    _loadingGroups.add(key);
    _failedGroups.remove(key);
    notifyListeners();
    try {
      final items = await _service.fetchOrderpoints(
        domain: [
          ..._domain,
          [_selectedGroupBy, '=', group.value],
        ],
        limit: groupPageSize,
      );
      if (requestId != _requestId) return;
      _groupItems[key] = items;
    } catch (_) {
      if (requestId != _requestId) return;
      _failedGroups.add(key);
    } finally {
      if (requestId == _requestId) {
        _loadingGroups.remove(key);
        notifyListeners();
      }
    }
  }

  Future<void> goToNextPage() async {
    if (!canGoToNextPage || _isLoading) return;
    _currentPage++;
    _items = [];
    await _loadPage();
  }

  Future<void> goToPreviousPage() async {
    if (!canGoToPreviousPage || _isLoading) return;
    _currentPage--;
    _items = [];
    await _loadPage();
  }

  /// Restores the default filters when none is on.
  ///
  /// Used by pull-to-refresh, to match reloading the page in Odoo. Filters the
  /// user chose are kept. Returns whether anything changed; the caller reloads.
  bool restoreDefaultFilters() {
    if (activeFilterCount > 0) return false;
    _notSnoozed = true;
    _toReorder = _defaultToReorder;
    _panelTrigger ??= _defaultPanelTrigger;
    notifyListeners();
    return true;
  }

  /// Removes every filter, the Trigger panel's included, and the grouping.
  ///
  /// Does not reload.
  void clearFilters() {
    _searchQuery = '';
    _notSnoozed = false;
    _toReorder = false;
    _triggers = const {};
    _panelTrigger = null;
    _archived = false;
    _setGroupBy(null);
    notifyListeners();
  }

  /// Drops the loaded data and restores the default filters, for use when the
  /// account changes.
  void resetState() {
    _requestId++;
    _items = [];
    _currentPage = 0;
    _totalCount = 0;
    _isLoading = false;
    _hasLoadedOnce = false;
    _error = null;
    _searchQuery = '';
    _notSnoozed = true;
    _toReorder = _defaultToReorder;
    _triggers = const {};
    _panelTrigger = _defaultPanelTrigger;
    _archived = false;
    _setGroupBy(null);
    notifyListeners();
  }

  /// Sets the group-by field, dropping the loaded groups when it changes.
  void _setGroupBy(String? groupBy) {
    if (groupBy != _selectedGroupBy) {
      _groups = [];
      _groupItems.clear();
      _loadingGroups.clear();
      _failedGroups.clear();
    }
    _selectedGroupBy = groupBy;
  }

  /// Sets the group-by field, or null for none, without reloading.
  void setGroupBy(String? groupBy) {
    _setGroupBy(groupBy);
    notifyListeners();
  }

  /// Applies the filter sheet's choices and reloads.
  ///
  /// Null arguments keep their current value, except [groupBy], where null
  /// ungroups the list. [clearPanelTrigger] puts the Trigger panel back to All.
  void applyFilters({
    String? search,
    bool? notSnoozed,
    bool? toReorder,
    Set<String>? triggers,
    String? panelTrigger,
    bool clearPanelTrigger = false,
    bool? archived,
    String? groupBy,
  }) {
    _searchQuery = search ?? _searchQuery;
    if (notSnoozed != null) _notSnoozed = notSnoozed;
    if (toReorder != null) _toReorder = toReorder;
    if (triggers != null) _triggers = Set.unmodifiable(triggers);
    if (panelTrigger != null || clearPanelTrigger) {
      _panelTrigger = panelTrigger;
    }
    if (archived != null) _archived = archived;
    _setGroupBy(groupBy);
    fetch();
  }

  /// Orders [ids] and returns the name of the order Odoo generated, if any.
  Future<String?> actionReplenish({required List<int> ids}) =>
      _service.actionReplenish(ids: ids);

  /// Switches [ids] to automatic and orders them at once.
  ///
  /// Returns the name of the order Odoo generated, if any.
  Future<String?> actionReplenishAuto({required List<int> ids}) =>
      _service.actionReplenishAuto(ids: ids);

  /// Snoozes [ids] and returns the date they are snoozed until.
  Future<DateTime> snoozeOrderpoints({
    required List<int> ids,
    required String predefinedDate,
    DateTime? customDate,
  }) => _service.snoozeOrderpoints(
    ids: ids,
    predefinedDate: predefinedDate,
    customDate: customDate,
  );

  /// The internal locations an orderpoint of [companyId] can be moved to.
  Future<List<Map<String, dynamic>>> fetchLocations({int? companyId}) =>
      _service.fetchLocations(companyId: companyId);

  /// Writes the given values on orderpoint [id].
  ///
  /// Reloads the list afterwards unless [refreshAfter] is false.
  Future<void> updateOrderpointValues({
    required int id,
    double? minQty,
    double? maxQty,
    double? manualToOrderQty,
    int? locationId,
    bool refreshAfter = true,
  }) async {
    await _service.updateOrderpointValues(
      id: id,
      minQty: minQty,
      maxQty: maxQty,
      manualToOrderQty: manualToOrderQty,
      locationId: locationId,
    );
    if (refreshAfter) await fetch();
  }
}
