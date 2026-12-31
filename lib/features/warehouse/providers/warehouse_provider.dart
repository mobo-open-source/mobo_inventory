import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../models/warehouse_model.dart';
import '../services/warehouse_service.dart';

/// Holds the warehouse list with its filters, paging and grouping.
class WarehouseProvider with ChangeNotifier {
  final WarehouseService _service = WarehouseService();
  bool _isDisposed = false;

  /// Identifies the latest load, so an older answer cannot replace a newer one.
  int _requestId = 0;

  List<Warehouse> _warehouses = [];
  bool _isLoading = false;
  String? _error;

  static const int _pageSize = 20;
  int _currentPage = 0;
  int _totalCount = 0;

  String _searchQuery = '';

  String? _selectedGroupBy;
  bool _filterHasStockLocation = false;
  bool _filterHasCode = false;

  List<Warehouse> get warehouses => _warehouses;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get totalCount => _totalCount;
  int get currentPage => _currentPage;
  int get pageSize => _pageSize;
  String? get selectedGroupBy => _selectedGroupBy;

  /// How many warehouses a fetch asks for: one page, or all when grouped.
  ///
  /// The groups are built in the app, so a grouped list needs every record.
  int? get _fetchLimit => _selectedGroupBy == null ? _pageSize : null;
  bool get filterHasStockLocation => _filterHasStockLocation;
  bool get filterHasCode => _filterHasCode;

  /// The range on screen and the total, such as `1-20/34`.
  String getPaginationText() {
    if (_totalCount == 0) return '0 items';
    final start = (_currentPage * _pageSize) + 1;
    final end = ((_currentPage + 1) * _pageSize) > _totalCount
        ? _totalCount
        : (_currentPage + 1) * _pageSize;
    return '$start-$end/$_totalCount';
  }

  /// Notifies listeners unless the provider was disposed during a fetch.
  void _safeNotifyListeners() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _requestId++;
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> fetchCompanies() {
    return _service.fetchCompanies();
  }

  Future<Map<String, dynamic>?> fetchCompanyDetail(int companyId) {
    return _service.fetchCompanyDetail(companyId);
  }

  Future<int> getWarehouseCountByCompany(int companyId) {
    return _service.getWarehouseCountByCompany(companyId);
  }

  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;

  /// Shows the cached list, if there is one.
  Future<void> loadCachedWarehouses() async {
    try {
      final cached = await _service.loadCachedWarehouses();
      if (cached.isNotEmpty) {
        _warehouses = cached;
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
  /// [searchQuery] keeps its current value when null. Unless [forceRefresh] is
  /// true, an empty list shows the cached one first, and the call is ignored
  /// while another load is running.
  Future<void> fetchWarehouses({
    String? searchQuery,
    bool forceRefresh = false,
  }) async {
    if (_isLoading &&
        !forceRefresh &&
        (searchQuery == null || searchQuery == _searchQuery)) {
      return;
    }
    final requestId = ++_requestId;

    if (!forceRefresh &&
        _warehouses.isEmpty &&
        (searchQuery == null || searchQuery.isEmpty)) {
      await loadCachedWarehouses();
      if (requestId != _requestId) return;
    }

    _searchQuery = searchQuery ?? _searchQuery;
    _isLoading = true;
    _error = null;
    _currentPage = 0;

    if (forceRefresh) {
      _warehouses = [];
      _totalCount = 0;
      notifyListeners();
    } else {
      notifyListeners();
    }

    try {
      final warehouses = await _service.fetchWarehouses(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        limit: _fetchLimit,
        offset: 0,
        hasStockLocation: _filterHasStockLocation,
        hasCode: _filterHasCode,
      );

      final count = await _service.getWarehouseCount(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        hasStockLocation: _filterHasStockLocation,
        hasCode: _filterHasCode,
      );

      if (requestId != _requestId) return;
      _warehouses = warehouses;
      _totalCount = count;

      if (_searchQuery.isEmpty) {
        await _service.cacheWarehouses(warehouses);
      }
    } catch (e) {
      if (requestId != _requestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        _safeNotifyListeners();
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

  /// Loads the rows of [_currentPage], keeping the known total.
  Future<void> _fetchPage() async {
    final requestId = ++_requestId;
    _isLoading = true;
    _warehouses = [];
    _error = null;
    notifyListeners();

    try {
      final offset = _currentPage * _pageSize;
      final warehouses = await _service.fetchWarehouses(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        limit: _fetchLimit,
        offset: offset,
        hasStockLocation: _filterHasStockLocation,
        hasCode: _filterHasCode,
      );

      if (requestId != _requestId) return;
      _warehouses = warehouses;
    } catch (e) {
      if (requestId != _requestId) return;
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        _safeNotifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    await fetchWarehouses(forceRefresh: true);
  }

  /// Creates a warehouse, reloads the list and returns the warehouse's id.
  ///
  /// Sets [error] and rethrows on failure.
  Future<int> createWarehouse({
    required String name,
    required String code,
    required int companyId,
    int? partnerId,
    bool active = true,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();
      final id = await _service.createWarehouse(
        name: name,
        code: code,
        companyId: companyId,
        partnerId: partnerId,
        active: active,
      );
      await fetchWarehouses(forceRefresh: true);
      return id;
    } catch (e) {
      _error = OdooErrorMapper.toUserMessage(e);
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Drops the loaded data, the search, the filters and the grouping.
  void resetState() {
    _requestId++;
    _warehouses = [];
    _isLoading = false;
    _error = null;
    _currentPage = 0;
    _totalCount = 0;
    _searchQuery = '';
    _selectedGroupBy = null;
    _filterHasStockLocation = false;
    _filterHasCode = false;
    notifyListeners();
  }

  /// Removes the search, the filters and the grouping, without reloading.
  void clearFilters() {
    _searchQuery = '';
    _selectedGroupBy = null;
    _filterHasStockLocation = false;
    _filterHasCode = false;
    _currentPage = 0;
    notifyListeners();
  }

  /// Sets the group-by option, or null for none, without reloading.
  void setGroupBy(String? value) {
    _selectedGroupBy = value;
    notifyListeners();
  }

  void setFilterHasStockLocation(bool value) {
    _filterHasStockLocation = value;
    notifyListeners();
  }

  void setFilterHasCode(bool value) {
    _filterHasCode = value;
    notifyListeners();
  }
}
