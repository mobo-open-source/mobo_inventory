import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../models/manufacturing_transfer_model.dart';
import '../services/manufacturing_service.dart';

/// Holds the manufacturing order list with its filters, paging and groups.
class ManufacturingProvider extends ChangeNotifier {
  final ManufacturingService _service = ManufacturingService();

  /// The Status filter the list opens with.
  ///
  /// Defaults to Odoo's "Confirmed", which the dashboard's Manufacturing Orders
  /// card also counts.
  final List<String> initialStates;

  ManufacturingProvider({
    this.initialStates = ManufacturingService.toManufactureStates,
  }) : _states = List<String>.of(initialStates);

  bool _isLoading = false;
  String? _error;

  /// Identifies the latest load, so an older answer cannot replace a newer one.
  int _requestId = 0;
  int _groupRequestId = 0;

  List<ManufacturingTransfer> _items = [];
  int _totalCount = 0;
  int _currentPage = 0;
  final int _pageSize = 20;

  String _searchQuery = '';
  List<String> _states;
  DateTime? _startDate;
  DateTime? _endDate;
  String? _selectedGroupBy;

  Map<String, int> _groupSummary = {};
  final Map<String, List<ManufacturingTransfer>> _loadedGroups = {};

  /// The Odoo domain that selects each group's orders, by group label.
  final Map<String, List<dynamic>> _groupDomains = {};

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<ManufacturingTransfer> get items => _items;
  int get totalCount => _totalCount;
  int get pageSize => _pageSize;
  int get currentPage => _currentPage;
  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;

  /// The range on screen and the total, such as `1-20/57`.
  String getPaginationText() {
    if (_totalCount == 0 && _items.isEmpty) return '0 items';
    if (_totalCount == 0) return '${_items.length} items';
    final start = _currentPage * _pageSize + 1;
    final end = ((_currentPage + 1) * _pageSize > _totalCount)
        ? _totalCount
        : (_currentPage + 1) * _pageSize;
    return '$start-$end/$_totalCount';
  }

  String get searchQuery => _searchQuery;
  List<String> get states => _states;
  DateTime? get startDate => _startDate;
  DateTime? get endDate => _endDate;
  String? get selectedGroupBy => _selectedGroupBy;
  Map<String, int> get groupSummary => _groupSummary;
  Map<String, List<ManufacturingTransfer>> get loadedGroups => _loadedGroups;

  /// Whether [states] holds exactly the [initialStates], in any order.
  bool _isInitialStates(List<String> states) =>
      states.length == initialStates.length &&
      states.toSet().containsAll(initialStates);

  /// Whether the list has no search, no dates and its opening Status filter.
  ///
  /// Only this view is kept in the offline cache.
  bool get _isDefaultView =>
      _searchQuery.isEmpty &&
      _startDate == null &&
      _endDate == null &&
      _isInitialStates(_states);

  /// Shows the cached default list, if there is one.
  Future<void> loadCachedManufacturing() async {
    try {
      final cached = await _service.loadCachedManufacturing();
      if (cached.isNotEmpty) {
        _items = cached;
        _totalCount = cached.length;
        _isLoading = false;
        notifyListeners();
      }
    } catch (_) {
      // The server is asked next.
    }
  }

  /// Reloads the first page and the total.
  ///
  /// [searchQuery], [states] and the dates keep their current value when null.
  /// Pass [updateDates] to clear the dates as well.
  ///
  /// Unless [forceRefresh] is true, an empty default view shows the cached list
  /// first, and a call that changes nothing is ignored during a load. Any other
  /// call replaces the running load.
  Future<void> fetchProductions({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    bool updateDates = false,
    bool forceRefresh = false,
  }) async {
    final newStart = startDate ?? (updateDates ? null : _startDate);
    final newEnd = endDate ?? (updateDates ? null : _endDate);
    final changesNothing =
        (searchQuery == null || searchQuery == _searchQuery) &&
        states == null &&
        newStart == _startDate &&
        newEnd == _endDate;
    if (_isLoading && !forceRefresh && changesNothing) return;
    final requestId = ++_requestId;

    if (forceRefresh) {
      _items = [];
      _totalCount = 0;
      _currentPage = 0;
      notifyListeners();
    }

    if (!forceRefresh &&
        _items.isEmpty &&
        (searchQuery ?? _searchQuery).isEmpty &&
        _isInitialStates(states ?? _states) &&
        newStart == null &&
        newEnd == null) {
      await loadCachedManufacturing();
      if (requestId != _requestId) return;
    }

    _searchQuery = searchQuery ?? _searchQuery;
    if (states != null) _states = states;
    _startDate = newStart;
    _endDate = newEnd;

    _isLoading = true;
    _error = null;
    _currentPage = 0;
    notifyListeners();

    try {
      final items = await _service.fetchProductions(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: 0,
      );
      final count = await _service.getProductionsCount(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
      );

      if (requestId != _requestId) return;
      _items = items;
      _totalCount = count;

      if (_isDefaultView) {
        await _service.cacheManufacturing(items);
      }
    } catch (e) {
      if (requestId != _requestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> goToNextPage() async {
    if (!canGoToNextPage || _isLoading) return;
    _currentPage++;
    await _fetchSpecificPage();
  }

  Future<void> goToPreviousPage() async {
    if (!canGoToPreviousPage || _isLoading) return;
    _currentPage--;
    await _fetchSpecificPage();
  }

  /// Loads the rows of [_currentPage], keeping the known total.
  Future<void> _fetchSpecificPage() async {
    final requestId = ++_requestId;
    _isLoading = true;
    _items = [];
    _error = null;
    notifyListeners();

    try {
      final items = await _service.fetchProductions(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: _currentPage * _pageSize,
      );
      if (requestId != _requestId) return;
      _items = items;
    } catch (e) {
      if (requestId != _requestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Restores the default Status filter when no filter is on.
  ///
  /// Used by pull-to-refresh, to match reloading the page in Odoo. Filters the
  /// user chose are kept. Returns whether anything changed; the caller reloads.
  bool restoreDefaultFilters() {
    if (initialStates.isEmpty ||
        _states.isNotEmpty ||
        _startDate != null ||
        _endDate != null) {
      return false;
    }
    _states = List<String>.of(initialStates);
    notifyListeners();
    return true;
  }

  /// Removes the search, the filters and the grouping, without reloading.
  void clearFilters() {
    _searchQuery = '';
    _states = [];
    _startDate = null;
    _endDate = null;
    _selectedGroupBy = null;
    _groupSummary.clear();
    _groupDomains.clear();
    _loadedGroups.clear();
    notifyListeners();
  }

  /// Sets the group-by field. Null ungroups the list and drops its groups.
  void setGroupBy(String? groupBy) {
    _selectedGroupBy = groupBy;
    if (groupBy == null) {
      _groupSummary.clear();
      _groupDomains.clear();
      _loadedGroups.clear();
    }
    notifyListeners();
  }

  /// Counts the orders of each group under the current filters.
  ///
  /// Shows the cached counts first when no groups are loaded.
  Future<void> fetchGroupSummary() async {
    final groupBy = _selectedGroupBy;
    if (groupBy == null) return;
    final requestId = ++_groupRequestId;

    if (_groupSummary.isEmpty) {
      final cached = await _service.loadCachedGroupSummary(groupBy);
      if (requestId != _groupRequestId) return;
      if (cached.isNotEmpty) {
        _groupSummary = cached;
        notifyListeners();
      }
    }

    try {
      final domains = <String, List<dynamic>>{};
      final summary = await _service.fetchGroupSummary(
        domainsOut: domains,
        groupByField: groupBy,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
      );
      if (requestId != _groupRequestId) return;
      _groupSummary = summary;
      _groupDomains
        ..clear()
        ..addAll(domains);
      _loadedGroups.clear();

      if (_isDefaultView) {
        await _service.cacheGroupSummary(groupBy, summary);
      }

      notifyListeners();
    } catch (e) {
      if (requestId != _groupRequestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
      notifyListeners();
    }
  }

  /// Loads the first 100 orders of [groupKey], once.
  Future<void> loadGroupProductions(String groupKey) async {
    if (_loadedGroups.containsKey(groupKey)) return;
    try {
      // Groups shown from the offline cache carry no domain yet.
      if (!_groupDomains.containsKey(groupKey)) await fetchGroupSummary();
      final domain = _groupDomains[groupKey];
      // Without the group's domain there is nothing correct to show.
      if (domain == null) return;

      final items = await _service.fetchProductions(
        domainOverride: domain,
        limit: 100,
        offset: 0,
      );
      _loadedGroups[groupKey] = items;
      notifyListeners();
    } catch (e) {
      _error = OdooErrorMapper.toUserMessage(e);
      notifyListeners();
    }
  }

  /// Drops the loaded data and restores the opening filters.
  void resetState() {
    _requestId++;
    _groupRequestId++;
    _isLoading = false;
    _error = null;
    _items = [];
    _totalCount = 0;
    _currentPage = 0;
    _searchQuery = '';
    _states = List<String>.of(initialStates);
    _startDate = null;
    _endDate = null;
    _selectedGroupBy = null;
    _groupSummary.clear();
    _groupDomains.clear();
    _loadedGroups.clear();
    notifyListeners();
  }

  /// Drops answers still on their way, so that they are neither shown nor
  /// cached.
  @override
  void dispose() {
    _requestId++;
    _groupRequestId++;
    super.dispose();
  }
}
