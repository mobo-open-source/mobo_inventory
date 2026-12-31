import 'package:flutter/foundation.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/services/odoo_metadata_service.dart';
import '../models/move_history_item.dart';
import '../services/move_history_service.dart';

/// Holds the move history list with its filters, paging and groups.
class MoveHistoryProvider extends ChangeNotifier {
  MoveHistoryProvider({MoveHistoryService? service})
    : _service = service ?? MoveHistoryService();

  final MoveHistoryService _service;

  /// Identifies the latest load, so an older answer cannot replace a newer one.
  int _requestId = 0;

  List<MoveHistoryItem> _items = [];
  bool _isLoading = false;
  String? _error;
  bool _hasAutoRetriedInitialLoad = false;

  int _currentPage = 1;
  final int _pageSize = 20;
  int _totalCount = 0;
  bool _hasLoadedOnce = false;

  /// The status the list opens with, as Odoo's Moves History does.
  ///
  /// It limits the list to moves that have happened; without a status, every
  /// move is listed.
  static const String defaultStatus = 'done';

  String _searchQuery = '';
  DateTime? _dateFrom;
  DateTime? _dateTo;
  String? _status = defaultStatus;
  List<String> _pickingTypeCodes = [];
  bool _activeOnly = false;
  bool _inventoryOnly = false;

  String? _groupBy;
  final Map<String, String> _groupByOptions = {
    'product': 'Product',
    'state': 'Status',
    'location': 'Location',
    'category': 'Category',
    'transfer': 'Transfer',
    'date:day': 'Date (Day)',
  };

  /// Each group's move line count on the server, by label, in Odoo's order.
  Map<String, int> _groupSummary = {};

  /// The Odoo domain that selects each group's move lines, by group label.
  final Map<String, List<dynamic>> _groupDomains = {};
  final Map<String, List<MoveHistoryItem>> _loadedGroups = {};

  /// Groups whose move lines could not be loaded.
  final Set<String> _failedGroups = {};

  /// How many move lines a group loads at a time.
  static const int _groupPageSize = 80;

  Map<String, int> get groupSummary => _groupSummary;
  Map<String, List<MoveHistoryItem>> get loadedGroups => _loadedGroups;

  /// Whether the last load of [groupKey]'s move lines failed.
  bool hasGroupFailed(String groupKey) => _failedGroups.contains(groupKey);

  List<MoveHistoryItem> get items => _items;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get totalCount => _totalCount;
  bool get hasLoadedOnce => _hasLoadedOnce;
  int get currentPage => _currentPage;
  int get pageSize => _pageSize;
  String get searchQuery => _searchQuery;
  DateTime? get dateFrom => _dateFrom;
  DateTime? get dateTo => _dateTo;
  String? get status => _status;
  List<String> get pickingTypeCodes => _pickingTypeCodes;
  bool get activeOnly => _activeOnly;
  bool get inventoryOnly => _inventoryOnly;
  String? get selectedGroupBy => _groupBy;
  Map<String, String> get groupByOptions => _groupByOptions;

  bool get canGoToPreviousPage => _currentPage > 1;
  bool get canGoToNextPage => (_currentPage * _pageSize) < _totalCount;

  /// The range on screen and the total, such as `21-40/135`.
  String getPaginationText() {
    final start = (_currentPage - 1) * _pageSize + 1;
    final end = (_currentPage * _pageSize).clamp(0, _totalCount);
    return "$start-$end/$_totalCount";
  }

  /// Loads the current page and the total, and the groups when grouped.
  ///
  /// The filter arguments take effect only when [updateFilters] is true, which
  /// also returns to the first page. [searchQuery], [dateFrom], [dateTo] and
  /// [status] are then replaced even when null; the others keep their value.
  /// Without [force] or [updateFilters], no second request starts while a load
  /// is running.
  ///
  /// The first automatic load is repeated once when it fails or comes back
  /// empty: right after a sign-in or a company switch it can run before the
  /// session has settled.
  Future<void> fetchHistory({
    String? searchQuery,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? status,
    List<String>? pickingTypeCodes,
    bool? activeOnly,
    bool? inventoryOnly,
    String? groupBy,
    bool updateFilters = false,
    bool force = false,
  }) async {
    if (_isLoading && !force && !updateFilters) return;
    final isInitialAutoLoad = !_hasLoadedOnce && !force && !updateFilters;
    final requestId = ++_requestId;

    try {
      _isLoading = true;
      _items = [];
      _error = null;

      if (force) {
        _totalCount = 0;
        notifyListeners();
      }

      if (updateFilters) {
        _searchQuery = searchQuery ?? '';
        _dateFrom = dateFrom;
        _dateTo = dateTo;
        _status = status;
        _pickingTypeCodes = pickingTypeCodes ?? _pickingTypeCodes;
        if (activeOnly != null) _activeOnly = activeOnly;
        if (inventoryOnly != null) _inventoryOnly = inventoryOnly;
        _groupBy = groupBy ?? _groupBy;
        _currentPage = 1;
      }

      notifyListeners();

      final hasMoveLine = await OdooMetadataService.hasModel('stock.move.line');
      if (requestId != _requestId) return;
      if (!hasMoveLine) {
        _hasAutoRetriedInitialLoad = true;
        _error = OdooErrorMapper.toUserMessage("KeyError: 'stock.move.line'");
        return;
      }

      final offset = (_currentPage - 1) * _pageSize;

      final results = await Future.wait([
        _service.fetchHistory(
          offset: offset,
          limit: _pageSize,
          searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
          dateFrom: _dateFrom,
          dateTo: _dateTo,
          status: _status,
          pickingTypeCodes: _pickingTypeCodes.isEmpty
              ? null
              : _pickingTypeCodes,
          activeOnly: _activeOnly,
          inventoryOnly: _inventoryOnly,
        ),
        _service.getHistoryCount(
          searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
          dateFrom: _dateFrom,
          dateTo: _dateTo,
          status: _status,
          pickingTypeCodes: _pickingTypeCodes.isEmpty
              ? null
              : _pickingTypeCodes,
          activeOnly: _activeOnly,
          inventoryOnly: _inventoryOnly,
        ),
      ]);

      if (requestId != _requestId) return;
      _items = results[0] as List<MoveHistoryItem>;
      _totalCount = results[1] as int;
      if (_groupBy != null) await fetchGroupSummary();
    } catch (e) {
      if (requestId != _requestId) return;
      _error = 'Failed to fetch history: ${OdooErrorMapper.toUserMessage(e)}';
    } finally {
      if (requestId == _requestId) _finishLoad(isInitialAutoLoad);
    }

    if (requestId == _requestId &&
        isInitialAutoLoad &&
        !_hasAutoRetriedInitialLoad &&
        (_error != null || (_items.isEmpty && _totalCount == 0))) {
      _hasAutoRetriedInitialLoad = true;
      await Future.delayed(const Duration(milliseconds: 700));
      if (requestId == _requestId) await fetchHistory(force: true);
    }
  }

  /// Ends the loading state, unless the first automatic load is about to be
  /// repeated.
  void _finishLoad(bool isInitialAutoLoad) {
    _isLoading = false;

    // An empty result is as suspect as an error: a session that has not
    // settled yet can return no rows without failing.
    final looksSuspiciouslyEmpty =
        _error == null && _items.isEmpty && _totalCount == 0;
    // Stay in the loading state through the retry, so that the error or
    // empty state does not flash up.
    final willAutoRetry =
        isInitialAutoLoad &&
        !_hasAutoRetriedInitialLoad &&
        (_error != null || looksSuspiciouslyEmpty);
    _hasLoadedOnce = !willAutoRetry;
    if (willAutoRetry) _isLoading = true;
    notifyListeners();
  }

  /// Reloads from the first page.
  Future<void> refresh() async {
    _currentPage = 1;
    await fetchHistory(force: true);
  }

  Future<void> goToNextPage() async {
    if (canGoToNextPage && !_isLoading) {
      _currentPage++;
      await fetchHistory();
    }
  }

  Future<void> goToPreviousPage() async {
    if (canGoToPreviousPage && !_isLoading) {
      _currentPage--;
      await fetchHistory();
    }
  }

  /// Restores [defaultStatus] when no filter is on.
  ///
  /// Used by pull-to-refresh, to match reloading the page in Odoo. Filters the
  /// user chose are kept. Returns whether anything changed; the caller reloads.
  bool restoreDefaultFilters() {
    if (_status != null ||
        _dateFrom != null ||
        _dateTo != null ||
        _pickingTypeCodes.isNotEmpty ||
        _activeOnly ||
        _inventoryOnly) {
      return false;
    }
    _status = defaultStatus;
    notifyListeners();
    return true;
  }

  /// Removes the search, the filters and the grouping, without reloading.
  void clearFilters() {
    _searchQuery = '';
    _dateFrom = null;
    _dateTo = null;
    _status = null;
    _pickingTypeCodes = [];
    _activeOnly = false;
    _inventoryOnly = false;
    _groupBy = null;
    _clearGroups();
    _currentPage = 1;
    notifyListeners();
  }

  /// Sets the group-by option. Null ungroups the list and drops its groups.
  void setGroupBy(String? field) {
    _groupBy = field;
    if (field == null) _clearGroups();
    notifyListeners();
  }

  void _clearGroups() {
    _groupSummary = {};
    _groupDomains.clear();
    _loadedGroups.clear();
    _failedGroups.clear();
  }

  /// Counts the move lines of each group on the server, under the current
  /// filters.
  ///
  /// Groups that were already open are reloaded. A failure clears the groups.
  Future<void> fetchGroupSummary() async {
    final groupBy = _groupBy;
    if (groupBy == null) return;
    try {
      final domains = <String, List<dynamic>>{};
      final summary = await _service.fetchGroupSummary(
        groupBy: groupBy,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        status: _status,
        pickingTypeCodes: _pickingTypeCodes.isEmpty ? null : _pickingTypeCodes,
        activeOnly: _activeOnly,
        inventoryOnly: _inventoryOnly,
        domainsOut: domains,
      );
      if (_groupBy != groupBy) return; // a newer group-by took over
      final reopen = _loadedGroups.keys.where(summary.containsKey).toList();
      _groupSummary = summary;
      _groupDomains
        ..clear()
        ..addAll(domains);
      _loadedGroups.clear();
      _failedGroups.clear();
      notifyListeners();
      for (final groupKey in reopen) {
        await loadGroupItems(groupKey);
      }
    } catch (_) {
      _clearGroups();
      notifyListeners();
    }
  }

  /// Loads the first move lines of [groupKey], once.
  ///
  /// A group without a known domain stays unloaded, as does one whose call
  /// fails; see [hasGroupFailed].
  Future<void> loadGroupItems(String groupKey) async {
    if (_loadedGroups.containsKey(groupKey)) return;
    final domain = _groupDomains[groupKey];
    if (domain == null) return;
    if (_failedGroups.remove(groupKey)) notifyListeners();
    try {
      final items = await _service.fetchHistory(
        domainOverride: domain,
        limit: _groupPageSize,
      );
      // A newer summary replaced the domain, so these belong to the old search.
      if (!identical(_groupDomains[groupKey], domain)) return;
      _loadedGroups[groupKey] = items;
      notifyListeners();
    } catch (_) {
      if (!identical(_groupDomains[groupKey], domain)) return;
      _failedGroups.add(groupKey);
      notifyListeners();
    }
  }

  /// Appends the next move lines of [groupKey] to those already loaded.
  Future<void> loadMoreGroupItems(String groupKey) async {
    final loaded = _loadedGroups[groupKey];
    final domain = _groupDomains[groupKey];
    if (loaded == null || domain == null) return loadGroupItems(groupKey);
    try {
      final more = await _service.fetchHistory(
        domainOverride: domain,
        limit: _groupPageSize,
        offset: loaded.length,
      );
      if (!identical(_groupDomains[groupKey], domain)) return;
      _loadedGroups[groupKey] = [...loaded, ...more];
      notifyListeners();
    } catch (_) {
      // The group keeps what it shows, with "Load more" to try again.
    }
  }

  /// Drops the loaded data and restores the opening filters, for use when the
  /// account changes.
  void resetState() {
    _requestId++;
    _items = [];
    _isLoading = false;
    _error = null;
    _currentPage = 1;
    _totalCount = 0;
    _hasLoadedOnce = false;
    _hasAutoRetriedInitialLoad = false;
    _searchQuery = '';
    _dateFrom = null;
    _dateTo = null;
    _status = defaultStatus;
    _pickingTypeCodes = [];
    _activeOnly = false;
    _inventoryOnly = false;
    _groupBy = null;
    _clearGroups();
    notifyListeners();
  }
}
