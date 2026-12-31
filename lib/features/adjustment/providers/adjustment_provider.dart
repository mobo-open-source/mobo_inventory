import 'package:flutter/foundation.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/exceptions/inventory_exceptions.dart';
import '../../../core/services/odoo_metadata_service.dart';
import '../models/adjustment_filter.dart';
import '../models/inventory_adjustment_model.dart';
import '../services/adjustment_service.dart';

/// Holds the stock count list with its filters, paging and quantity updates.
class AdjustmentProvider extends ChangeNotifier {
  AdjustmentProvider({AdjustmentService? service})
    : _service = service ?? AdjustmentService();

  final AdjustmentService _service;

  /// Identifies the latest load, so an older answer cannot replace a newer one.
  int _requestId = 0;

  List<InventoryAdjustment> adjustments = [];
  List<Map<String, dynamic>> _locations = [];
  bool _isLoading = false;
  String? _error;

  int _currentPage = 1;
  final int _pageSize = 20;
  int _totalCount = 0;

  String _searchQuery = '';
  int? _selectedLocationId;
  String? _selectedGroupBy;

  bool _filterInternalLocations = true;
  bool _filterTransitLocations = true;
  bool _filterOnHand = false;
  bool _filterToCount = false;
  bool _filterToApply = false;
  bool _filterInStock = false;
  bool _filterConflicts = false;
  bool _filterNegativeStock = false;
  DateTime? _incomingDateStart;
  DateTime? _incomingDateEnd;

  bool _reservedOnly = false;
  bool _mineOnly = false;
  bool _quantityPositive = false;
  bool _onHandFlag = false;
  bool _incomingDateToToday = false;
  bool _countedSet = false;

  List<Map<String, dynamic>> get locations => _locations;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get currentPage => _currentPage;
  int get totalCount => _totalCount;
  int get pageSize => _pageSize;
  String get searchQuery => _searchQuery;
  int? get selectedLocationId => _selectedLocationId;
  String? get selectedGroupBy => _selectedGroupBy;
  bool get isGrouped =>
      _selectedGroupBy != null && _selectedGroupBy!.isNotEmpty;

  bool get filterInternalLocations => _filterInternalLocations;
  bool get filterTransitLocations => _filterTransitLocations;
  bool get filterOnHand => _filterOnHand;
  bool get filterToCount => _filterToCount;
  bool get filterToApply => _filterToApply;
  bool get filterInStock => _filterInStock;
  bool get filterConflicts => _filterConflicts;
  bool get filterNegativeStock => _filterNegativeStock;
  DateTime? get incomingDateStart => _incomingDateStart;
  DateTime? get incomingDateEnd => _incomingDateEnd;
  bool get reservedOnly => _reservedOnly;
  bool get mineOnly => _mineOnly;
  bool get quantityPositive => _quantityPositive;
  bool get onHandFlag => _onHandFlag;
  bool get incomingDateToToday => _incomingDateToToday;
  bool get countedSet => _countedSet;

  bool get canGoToPreviousPage => _currentPage > 1;
  bool get canGoToNextPage => (_currentPage * _pageSize) < _totalCount;

  /// The range on screen and the total, such as `21-40/135`.
  String getPaginationText() {
    final start = (_currentPage - 1) * _pageSize + 1;
    final end = (_currentPage * _pageSize).clamp(0, _totalCount);
    return "$start-$end/$_totalCount";
  }

  /// Loads the current page and the total, replacing the list.
  ///
  /// The filter arguments take effect only when [updateFilters] is true, which
  /// also returns to the first page. [searchQuery], [locationId] and the
  /// incoming dates are then replaced even when null; the others keep their
  /// value. [productId] applies to this call only.
  ///
  /// A call without [updateFilters] is ignored while a load is running; one
  /// with it replaces the running load.
  Future<void> fetchAdjustments({
    String? searchQuery,
    int? productId,
    int? locationId,
    bool? internalLocations,
    bool? transitLocations,
    bool? onHand,
    bool? onHandFlag,
    bool? quantityPositive,
    bool? toCount,
    bool? countedSet,
    bool? toApply,
    bool? inStock,
    bool? conflicts,
    bool? negativeStock,
    bool? reservedOnly,
    bool? mineOnly,
    DateTime? incomingDateStart,
    DateTime? incomingDateEnd,
    bool? incomingDateToToday,
    bool updateFilters = false,
  }) async {
    if (_isLoading && !updateFilters) return;
    final requestId = ++_requestId;

    try {
      _isLoading = true;
      _error = null;
      adjustments = [];

      if (updateFilters) {
        _searchQuery = searchQuery ?? '';
        _selectedLocationId = locationId;
        if (internalLocations != null) {
          _filterInternalLocations = internalLocations;
        }
        if (transitLocations != null) {
          _filterTransitLocations = transitLocations;
        }
        if (onHand != null) _filterOnHand = onHand;
        if (onHandFlag != null) _onHandFlag = onHandFlag;
        if (quantityPositive != null) _quantityPositive = quantityPositive;
        if (toCount != null) _filterToCount = toCount;
        if (countedSet != null) _countedSet = countedSet;
        if (toApply != null) _filterToApply = toApply;
        if (inStock != null) _filterInStock = inStock;
        if (conflicts != null) _filterConflicts = conflicts;
        if (negativeStock != null) _filterNegativeStock = negativeStock;
        if (reservedOnly != null) _reservedOnly = reservedOnly;
        if (mineOnly != null) _mineOnly = mineOnly;
        _incomingDateStart = incomingDateStart;
        _incomingDateEnd = incomingDateEnd;
        if (incomingDateToToday != null) {
          _incomingDateToToday = incomingDateToToday;
        }
        _currentPage = 1;
      }

      notifyListeners();

      final hasQuant = await OdooMetadataService.hasModel('stock.quant');
      if (requestId != _requestId) return;
      if (!hasQuant) {
        _isLoading = false;
        _error = OdooErrorMapper.toUserMessage("KeyError: 'stock.quant'");
        notifyListeners();
        return;
      }

      final filter = _filterFor(productId);
      final results = await Future.wait([
        _service.fetchAdjustments(
          filter,
          offset: (_currentPage - 1) * _pageSize,
          limit: _pageSize,
        ),
        _service.getAdjustmentCount(filter),
      ]);
      if (requestId != _requestId) return;

      adjustments = results[0] as List<InventoryAdjustment>;
      _totalCount = results[1] as int;

      _isLoading = false;
      _error = null;
      notifyListeners();
    } catch (e) {
      if (requestId != _requestId) return;
      _error =
          'Failed to fetch adjustments: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
    }
  }

  AdjustmentFilter _filterFor(int? productId) => AdjustmentFilter(
    searchQuery: _searchQuery,
    productId: productId,
    locationId: _selectedLocationId,
    internalLocations: _filterInternalLocations,
    transitLocations: _filterTransitLocations,
    onHandFlag: _onHandFlag,
    quantityPositive: _quantityPositive || _filterOnHand,
    inStock: _filterInStock,
    negativeStock: _filterNegativeStock,
    toApply: _filterToApply,
    countedSet: _countedSet,
    toCount: _filterToCount,
    conflicts: _filterConflicts,
    reservedOnly: _reservedOnly,
    mineOnly: _mineOnly,
    incomingDateStart: _incomingDateStart,
    incomingDateEnd: _incomingDateEnd,
    incomingDateToToday: _incomingDateToToday,
  );

  /// Loads the first page for a new search, keeping every other filter.
  Future<void> search(String query) => fetchAdjustments(
    searchQuery: query,
    locationId: _selectedLocationId,
    incomingDateStart: _incomingDateStart,
    incomingDateEnd: _incomingDateEnd,
    updateFilters: true,
  );

  /// Loads [locations]. A failure keeps the current ones.
  Future<void> fetchLocations() async {
    try {
      _locations = await _service.fetchLocations();
      notifyListeners();
    } catch (_) {
      // The current locations stay.
    }
  }

  /// Records a count without applying it, and updates its row in the list.
  ///
  /// Returns false and sets [error] on failure.
  Future<bool> updateCountedQuantity({
    required int quantId,
    required double countedQuantity,
  }) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.updateInventoryQuantity(
        quantId: quantId,
        countedQuantity: countedQuantity,
      );

      if (success) {
        final index = adjustments.indexWhere((adj) => adj.id == quantId);
        if (index != -1) {
          adjustments[index] = adjustments[index].copyWith(
            countedQuantity: countedQuantity,
            difference: countedQuantity - adjustments[index].onHandQuantity,
            hasSavedCount: true,
          );

          notifyListeners();
        }
      }

      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _error = 'Failed to update quantity: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Applies a recorded count and removes its row from the list.
  ///
  /// Returns false and sets [error] on failure.
  Future<bool> applyAdjustment(int quantId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.applyAdjustment(quantId);

      if (success) {
        final index = adjustments.indexWhere((adj) => adj.id == quantId);
        if (index != -1) {
          adjustments.removeAt(index);
          _totalCount = _totalCount > 0 ? _totalCount - 1 : 0;
        }
      }

      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      if (e is ValidationException) {
        _error = e.userMessage;
      } else if (e is OdooApiException) {
        _error = e.message;
      } else {
        _error =
            'Failed to apply adjustment: ${OdooErrorMapper.toUserMessage(e)}';
      }
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> goToNextPage() async {
    if (canGoToNextPage && !_isLoading) {
      _currentPage++;
      await fetchAdjustments();
    }
  }

  Future<void> goToPreviousPage() async {
    if (canGoToPreviousPage && !_isLoading) {
      _currentPage--;
      await fetchAdjustments();
    }
  }

  /// Resets the search, the filters and the grouping, without reloading.
  void clearFilters() {
    _searchQuery = '';
    _selectedLocationId = null;
    _selectedGroupBy = null;
    _filterInternalLocations = true;
    _filterTransitLocations = true;
    _filterOnHand = false;
    _filterToCount = false;
    _filterToApply = false;
    _filterInStock = false;
    _filterConflicts = false;
    _filterNegativeStock = false;
    _incomingDateStart = null;
    _incomingDateEnd = null;
    _reservedOnly = false;
    _mineOnly = false;
    _quantityPositive = false;
    _onHandFlag = false;
    _incomingDateToToday = false;
    _countedSet = false;
    _currentPage = 1;
    notifyListeners();
  }

  /// Reloads from the first page.
  Future<void> refresh() async {
    _currentPage = 1;
    await fetchAdjustments();
  }

  /// Sets the field the page on screen is grouped by, or null for none.
  void setGroupBy(String? field) {
    _selectedGroupBy = field;
    notifyListeners();
  }

  /// Drops the loaded data and every filter, for use when the account changes.
  void resetState() {
    _requestId++;
    adjustments = [];
    _locations = [];
    _isLoading = false;
    _error = null;
    _currentPage = 1;
    _totalCount = 0;
    _searchQuery = '';
    _selectedLocationId = null;
    _selectedGroupBy = null;
    _filterInternalLocations = true;
    _filterTransitLocations = true;
    _filterOnHand = false;
    _filterToCount = false;
    _filterToApply = false;
    _filterInStock = false;
    _filterConflicts = false;
    _filterNegativeStock = false;
    _incomingDateStart = null;
    _incomingDateEnd = null;
    _reservedOnly = false;
    _mineOnly = false;
    _quantityPositive = false;
    _onHandFlag = false;
    _incomingDateToToday = false;
    _countedSet = false;
    notifyListeners();
  }
}
