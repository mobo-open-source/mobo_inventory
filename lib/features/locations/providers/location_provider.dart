import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../models/location_model.dart';
import '../services/location_service.dart';

/// Holds the stock location list: its search, usage filter, grouping and
/// paging.
class LocationProvider with ChangeNotifier {
  LocationProvider({LocationService? service})
    : _service = service ?? LocationService();

  final LocationService _service;

  /// Number of the latest fetch started (a search, a filter or a page).
  ///
  /// An answer whose number is no longer the latest is dropped, so a slow
  /// search cannot overwrite the result of a newer one.
  int _fetchSeq = 0;

  List<StockLocation> _locations = [];
  bool _isLoading = false;
  String? _error;

  static const int _pageSize = 30;
  int _currentPage = 0;
  int _totalCount = 0;

  /// The usages listed until the Location Usage filter changes them.
  static const List<String> defaultUsages = ['internal'];

  String _searchQuery = '';
  List<String> _usages = List.of(defaultUsages);
  int? _parentId;
  String? _groupBy;

  List<StockLocation> get locations => _locations;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get totalCount => _totalCount;
  int get currentPage => _currentPage;
  int get pageSize => _pageSize;

  /// The location usages the list is limited to (any of them).
  List<String> get usages => List.unmodifiable(_usages);

  /// Whether the usage filter is still the default, i.e. not an active filter.
  bool get hasDefaultUsages => _isDefaultUsages(_usages);

  static bool _isDefaultUsages(List<String> usages) =>
      usages.length == defaultUsages.length &&
      usages.every(defaultUsages.contains);

  int? get parentId => _parentId;
  String? get selectedGroupBy => _groupBy;
  String get searchQuery => _searchQuery;

  /// The pager's label, such as `1-30/120`.
  String getPaginationText() {
    if (_totalCount == 0 && _locations.isEmpty) return '0 items';
    if (_totalCount == 0) return '${_locations.length} items';
    final start = _currentPage * _pageSize + 1;
    final end = ((_currentPage + 1) * _pageSize > _totalCount)
        ? _totalCount
        : (_currentPage + 1) * _pageSize;
    return '$start-$end/$_totalCount';
  }

  /// How many locations a fetch asks for: one page, or all of them when
  /// grouped.
  ///
  /// Groups are built in the app, so their counts need every record.
  int? get _fetchLimit => _groupBy == null ? _pageSize : null;

  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;

  /// Shows the cached list, if there is one, until a fetch answers.
  ///
  /// With [seq] given, the cache is ignored once a newer fetch has started.
  Future<void> loadCached({int? seq}) async {
    try {
      final cached = await _service.loadCachedLocations(parentId: _parentId);
      if (seq != null && seq != _fetchSeq) return;
      if (cached.isNotEmpty) {
        _locations = cached;
        _totalCount = cached.length;
        _isLoading = false;
        notifyListeners();
      }
    } catch (_) {
      // The server is asked next.
    }
  }

  /// Fetches the first page, changing only the filters that are passed.
  ///
  /// When nothing is loaded yet, the cached list is shown first. [forceRefresh]
  /// skips the cache and empties the list instead. A failure ends up in
  /// [error].
  Future<void> fetchLocations({
    String? searchQuery,
    List<String>? usages,
    int? parentId,
    bool forceRefresh = false,
  }) async {
    final seq = ++_fetchSeq;

    // Only the default (internal) list is cached, so it is shown only when that
    // is what was asked for.
    if (!forceRefresh &&
        _locations.isEmpty &&
        (searchQuery == null || searchQuery.isEmpty) &&
        _isDefaultUsages(usages ?? _usages)) {
      await loadCached(seq: seq);
      if (seq != _fetchSeq) return;
    }

    if (usages != null) _usages = List.of(usages);
    _parentId = parentId ?? _parentId;
    _searchQuery = searchQuery ?? _searchQuery;

    _isLoading = true;
    _error = null;
    _currentPage = 0;

    if (forceRefresh) {
      _locations = [];
      _totalCount = 0;
      notifyListeners();
    } else {
      notifyListeners();
    }

    try {
      final items = await _service.fetchLocations(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        usages: _usages,
        parentId: _parentId,
        limit: _fetchLimit,
        offset: 0,
      );

      final count = await _service.getLocationsCount(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        usages: _usages,
        parentId: _parentId,
      );

      if (seq != _fetchSeq) return;
      _locations = items;
      _totalCount = count;

      if (_searchQuery.isEmpty && hasDefaultUsages) {
        await _service.cacheLocations(items, parentId: _parentId);
      }
    } catch (e) {
      if (seq != _fetchSeq) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      // An older fetch must not end the loading state of a newer one.
      if (seq == _fetchSeq) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> goToNextPage() async {
    if (!canGoToNextPage || _isLoading) return;
    _currentPage++;
    await _fetchPage();
  }

  Future<void> goToPreviousPage() async {
    if (!canGoToPreviousPage || _isLoading) return;
    _currentPage--;
    await _fetchPage();
  }

  /// Fetches [currentPage] with the current filters.
  Future<void> _fetchPage() async {
    final seq = ++_fetchSeq;
    _isLoading = true;
    _locations = [];
    _error = null;
    notifyListeners();
    try {
      final offset = _currentPage * _pageSize;
      final items = await _service.fetchLocations(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        usages: _usages,
        parentId: _parentId,
        limit: _fetchLimit,
        offset: offset,
      );
      if (seq != _fetchSeq) return;
      _locations = items;
    } catch (e) {
      if (seq != _fetchSeq) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (seq == _fetchSeq) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Reloads the first page with the current filters.
  Future<void> refresh() async {
    await fetchLocations(forceRefresh: true);
  }

  /// Creates a location, reloads the list and returns the new id.
  ///
  /// [usage] and [parentId] default to the active filters. On failure it sets
  /// [error] and rethrows.
  Future<int> createLocation({
    required String name,
    String? usage,
    int? parentId,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();
      final id = await _service.createLocation(
        name: name,
        usage: usage ?? (_usages.isEmpty ? 'internal' : _usages.first),
        parentId: parentId ?? _parentId,
      );
      await fetchLocations(forceRefresh: true);
      return id;
    } catch (e) {
      _error = OdooErrorMapper.toUserMessage(e);
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Returns to the initial state and drops answers still on their way.
  void resetState() {
    _fetchSeq++;
    _locations = [];
    _isLoading = false;
    _error = null;
    _currentPage = 0;
    _totalCount = 0;
    _searchQuery = '';
    _usages = List.of(defaultUsages);
    _parentId = null;
    _groupBy = null;
    notifyListeners();
  }

  /// Resets the search, filters and grouping without reloading the list.
  void clearFilters() {
    _searchQuery = '';
    _usages = List.of(defaultUsages);
    _parentId = null;
    _groupBy = null;
    _currentPage = 0;
    notifyListeners();
  }

  /// Groups the list by `usage`, `parent` or `name:letter`, or not at all.
  ///
  /// Does not fetch; the caller reloads the list.
  void setGroupBy(String? field) {
    _groupBy = field;
    notifyListeners();
  }

  /// Keeps a fetch that ends after [dispose] from notifying listeners.
  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }
}
