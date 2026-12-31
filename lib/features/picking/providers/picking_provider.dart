import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../models/picking_model.dart';
import '../services/picking_service.dart';

/// Holds one picking list with its filters, groups and pages.
class PickingProvider extends ChangeNotifier {
  final PickingService _service;
  final String pickingTypeCode;

  /// The Status filter the list opens with, which the user can change or clear.
  ///
  /// A dashboard card's list opens with [PickingService.toProcessStates], so
  /// its total is the number the card shows.
  final List<String> initialStates;

  /// The name of this list's offline cache; defaults to [pickingTypeCode].
  ///
  /// Two lists of one operation type (PoS Orders and Delivery Orders) need
  /// different names.
  final String cacheName;

  PickingProvider({
    required this.pickingTypeCode,
    this.initialStates = const [],
    PickingService? service,
    String? cacheName,
  }) : _service = service ?? PickingService(),
       cacheName = cacheName ?? pickingTypeCode,
       _states = List<String>.of(initialStates);

  bool _isLoading = false;
  String? _error;

  /// Identifies the latest load, so an older answer cannot replace a newer one.
  int _requestId = 0;
  int _groupRequestId = 0;

  List<Picking> _items = [];
  int _totalCount = 0;
  bool _hasLoadedOnce = false;

  int _currentPage = 0;
  final int _pageSize = 20;

  String _searchQuery = '';
  List<String> _states;
  DateTime? _startDate;
  DateTime? _endDate;
  String? _selectedGroupBy;

  Map<String, int> _groupSummary = {};
  final Map<String, List<Picking>> _loadedGroups = {};

  /// The Odoo domain that selects each group's pickings, by group label.
  final Map<String, List<dynamic>> _groupDomains = {};

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<Picking> get items => _items;
  int get totalCount => _totalCount;
  int get pageSize => _pageSize;
  int get currentPage => _currentPage;
  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;
  bool get hasLoadedOnce => _hasLoadedOnce;

  /// Returns the pager text, such as `21-40/57`.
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
  Map<String, List<Picking>> get loadedGroups => _loadedGroups;

  /// The offline cache this list reads and writes.
  ///
  /// It includes [initialStates], so a list that opens filtered never shows
  /// cached rows of the unfiltered one.
  String get _cacheScope => initialStates.isEmpty
      ? cacheName
      : '${cacheName}_${initialStates.join('_')}';

  /// Whether [states] holds the same states as [initialStates], in any order.
  bool _isInitialStates(List<String> states) =>
      states.length == initialStates.length &&
      states.toSet().containsAll(initialStates);

  /// Whether the list shows what it opened with: no search, no dates and the
  /// initial Status filter. Only this view is cached.
  bool get _isDefaultView =>
      _searchQuery.isEmpty &&
      _startDate == null &&
      _endDate == null &&
      _isInitialStates(_states);

  /// Shows the pickings of the offline cache, if there are any.
  Future<void> loadCachedPickings() async {
    try {
      final cached = await _service.loadCachedPickings(_cacheScope);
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
  Future<void> fetchPickings({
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
      await loadCachedPickings();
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
      final items = await _service.fetchPickings(
        pickingTypeCode: pickingTypeCode,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: 0,
      );
      final count = await _service.getPickingCount(
        pickingTypeCode: pickingTypeCode,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _states.isEmpty ? null : _states,
        startDate: _startDate,
        endDate: _endDate,
      );

      if (requestId != _requestId) return;
      _items = items;
      _totalCount = count;

      if (_isDefaultView) {
        await _service.cachePickings(_cacheScope, items);
      }
    } catch (e) {
      if (requestId != _requestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        _hasLoadedOnce = true;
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

  /// Loads the page at [_currentPage] under the current filters.
  Future<void> _fetchSpecificPage() async {
    final requestId = ++_requestId;
    _isLoading = true;
    _items = [];
    _error = null;
    notifyListeners();

    try {
      final items = await _service.fetchPickings(
        pickingTypeCode: pickingTypeCode,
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
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }
  }

  /// Puts [initialStates] back when neither a status nor a date filter is on,
  /// as reloading the page in Odoo does.
  ///
  /// Returns whether it changed anything. Loads nothing.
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

  /// Clears the search, the filters and the grouping. Loads nothing.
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

  /// Sets the grouping, or removes it when [groupBy] is null. Loads nothing.
  void setGroupBy(String? groupBy) {
    _selectedGroupBy = groupBy;
    if (groupBy == null) {
      _groupSummary.clear();
      _groupDomains.clear();
      _loadedGroups.clear();
    }
    notifyListeners();
  }

  /// Loads the groups of the current grouping with their counts, showing the
  /// cached counts first when there are none yet.
  Future<void> fetchGroupSummary() async {
    final groupBy = _selectedGroupBy;
    if (groupBy == null) return;
    final requestId = ++_groupRequestId;

    if (_groupSummary.isEmpty) {
      final cached = await _service.loadCachedGroupSummary(
        _cacheScope,
        groupBy,
      );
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
        pickingTypeCode: pickingTypeCode,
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
        await _service.cacheGroupSummary(_cacheScope, groupBy, summary);
      }

      notifyListeners();
    } catch (e) {
      if (requestId != _groupRequestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
      notifyListeners();
    }
  }

  /// Loads up to 100 pickings of [groupKey] by the group's own Odoo domain,
  /// unless they are loaded already.
  Future<void> loadGroupPickings(String groupKey) async {
    if (_loadedGroups.containsKey(groupKey)) return;
    try {
      // Groups shown from the offline cache have no domain yet.
      if (!_groupDomains.containsKey(groupKey)) await fetchGroupSummary();
      final domain = _groupDomains[groupKey];
      // Without its domain, the group's pickings cannot be told apart.
      if (domain == null) return;

      final items = await _service.fetchPickings(
        pickingTypeCode: pickingTypeCode,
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

  /// Drops everything loaded and puts the initial filters back.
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
