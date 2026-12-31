import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/odoo/odoo_search_filters.dart';
import '../../../core/services/odoo_metadata_service.dart';
import '../models/inventory_product.dart';
import '../services/inventory_product_service.dart';
import '../services/inventory_group_service.dart';
import '../services/product_search_filters_service.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/connectivity_service.dart';

/// Holds the product list: its search, filters, grouping and paging.
class InventoryProductProvider with ChangeNotifier {
  final InventoryProductService _service;
  final InventoryGroupService _groupService;
  final ProductSearchFiltersService _searchFiltersService;

  InventoryProductProvider({
    InventoryProductService? service,
    InventoryGroupService? groupService,
    ProductSearchFiltersService? searchFiltersService,
  }) : _service = service ?? InventoryProductService(),
       _groupService = groupService ?? InventoryGroupService(),
       _searchFiltersService =
           searchFiltersService ?? ProductSearchFiltersService();

  List<InventoryProduct> _products = [];
  bool _isLoading = false;
  bool _isOfflineCached = false;

  static const int _pageSize = 40;
  int _currentPage = 0;
  bool _hasMoreData = true;
  int _totalProducts = 0;
  String? _error;
  bool _hasLoadedOnce = false;

  /// Number of the latest list fetch started (a search, a filter or a page).
  ///
  /// An answer whose number is no longer the latest is dropped, so a slow
  /// search cannot overwrite the result of a newer one.
  int _listSeq = 0;

  /// The same as [_listSeq], for the group summary.
  int _groupSeq = 0;

  String _currentSearchQuery = '';

  /// The filters of Odoo's Products search; null until they load.
  OdooSearchFilters? _searchFilters;
  Future<void>? _loadingSearchFilters;

  /// Names of the applied [searchFilters].
  ///
  /// They start as the action's defaults (Goods on 18+) once the filters load,
  /// unless the user has chosen meanwhile.
  Set<String> _activeFilters = const {};

  /// Whether the default filters still have to be applied.
  bool _defaultFiltersPending = true;

  /// Counts account changes (see [resetState]), so filters still loading for
  /// the previous account are dropped.
  int _accountGeneration = 0;

  bool? _isStorable;
  bool? _hasActivityException;
  bool? _hasNegativeStock;

  Map<String, String> _groupByOptions = {};
  String? _selectedGroupBy;
  bool _isGrouped = false;
  Map<String, int> _groupSummary = {};
  final Map<String, List<InventoryProduct>> _loadedGroups = {};

  bool _isLoadingGroups = false;
  String? _groupError;

  /// Groups whose products could not be loaded.
  final Set<String> _failedGroups = {};

  /// The Odoo domain that selects each group's products, by group label.
  final Map<String, List<dynamic>> _groupDomains = {};

  /// The product types as the server names them (value to label).
  ///
  /// Odoo 18 replaced Storable and Consumable with Goods (`consu`) and added
  /// Combo.
  Map<String, String> _typeOptions = {};

  /// Whether the server has `is_storable`, which Odoo 18 introduced.
  bool _hasStorableField = false;

  List<InventoryProduct> get products => _products;
  bool get isLoading => _isLoading;
  bool get hasMoreData => _hasMoreData;
  int get totalProducts => _totalProducts;
  String? get error => _error;
  bool get hasLoadedOnce => _hasLoadedOnce;
  bool get isOfflineCached => _isOfflineCached;
  Map<String, String> get typeOptions => _typeOptions;
  bool get hasStorableField => _hasStorableField;

  /// The filters of Odoo's Products search, in its sections.
  ///
  /// Empty until they load (see [loadSearchFilters]).
  OdooSearchFilters get searchFilters =>
      _searchFilters ?? OdooSearchFilters.empty;

  /// Names of the applied [searchFilters].
  Set<String> get activeFilters => _activeFilters;

  /// The search text the list and the groups are filtered by.
  String get searchQuery => _currentSearchQuery;

  List<dynamic> get _filterDomain => searchFilters.domainFor(_activeFilters);

  List<dynamic> get _domain => InventoryProductService.buildDomain(
    searchQuery: _currentSearchQuery.isEmpty ? null : _currentSearchQuery,
    filterDomain: _filterDomain,
    isStorable: _isStorable,
    hasActivityException: _hasActivityException,
    hasNegativeStock: _hasNegativeStock,
  );
  Map<String, String> get groupByOptions => _groupByOptions;
  String? get selectedGroupBy => _selectedGroupBy;
  bool get isGrouped => _isGrouped;

  /// The number of products per group label.
  Map<String, int> get groupSummary => _groupSummary;

  /// The products loaded so far per group label.
  Map<String, List<InventoryProduct>> get loadedGroups => _loadedGroups;
  bool get isLoadingGroups => _isLoadingGroups;

  /// Why the groups could not be loaded, or null.
  String? get groupError => _groupError;

  /// Whether the last load of [groupKey]'s products failed.
  bool hasGroupFailed(String groupKey) => _failedGroups.contains(groupKey);
  bool? get isStorable => _isStorable;
  bool? get hasActivityException => _hasActivityException;
  bool? get hasNegativeStock => _hasNegativeStock;

  int get pageSize => _pageSize;
  int get currentPage => _currentPage;
  int get currentStartIndex => (_currentPage * _pageSize) + 1;
  int get currentEndIndex => (_currentPage + 1) * _pageSize > _totalProducts
      ? _totalProducts
      : (_currentPage + 1) * _pageSize;
  int get totalPages =>
      _totalProducts > 0 ? ((_totalProducts - 1) ~/ _pageSize) + 1 : 0;
  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalProducts;

  /// The pager's label, such as `1-40/250`.
  String getPaginationText() {
    if (_totalProducts == 0 && _products.isEmpty) return "0 items";
    if (_totalProducts == 0) return "${_products.length} items";

    final pageStart = (_currentPage * _pageSize) + 1;
    final pageEnd = currentEndIndex;
    return "$pageStart-$pageEnd/$_totalProducts";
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

  /// Fetches [currentPage] with the current filters.
  Future<void> _fetchSpecificPage() async {
    if (_isLoading) return;

    final seq = ++_listSeq;
    _isLoading = true;
    _products = [];
    _error = null;
    _isOfflineCached = false;
    notifyListeners();

    try {
      final hasProduct = await OdooMetadataService.hasModel('product.product');
      if (seq != _listSeq) return;
      if (!hasProduct) {
        _isLoading = false;
        _error = OdooErrorMapper.toUserMessage("KeyError: 'product.product'");
        notifyListeners();
        return;
      }
      final offset = _currentPage * _pageSize;
      final products = await _service.fetchProducts(
        searchQuery: _currentSearchQuery.isEmpty ? null : _currentSearchQuery,
        filterDomain: _filterDomain,
        isStorable: _isStorable,
        hasActivityException: _hasActivityException,
        hasNegativeStock: _hasNegativeStock,
        limit: _pageSize,
        offset: offset,
      );

      if (seq != _listSeq) return;
      _products = products;
      _hasMoreData = products.length >= _pageSize;
    } catch (e) {
      if (seq != _listSeq) return;
      if (e is NoInternetException || e is ServerUnreachableException) {
        _products = [];
        _hasMoreData = false;
      }
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      // An older fetch must not end the loading state of a newer one.
      if (seq == _listSeq) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }
  }

  /// Loads the filters of Odoo's Products search, once per account.
  ///
  /// Calls made while a load is running share it. After a failure the next call
  /// tries again.
  Future<void> loadSearchFilters() {
    if (_searchFilters != null) return Future.value();
    final pending = _loadingSearchFilters;
    if (pending != null) return pending;

    final account = _accountGeneration;
    late final Future<void> load;
    load =
        () async {
          try {
            final filters = await _searchFiltersService.fetch();
            if (account != _accountGeneration) return;
            _searchFilters = filters;
            // The list opens with the action's default filter, as Odoo's does
            // (Goods on 18+, Products before).
            if (_defaultFiltersPending) {
              _activeFilters = filters.defaults;
              _defaultFiltersPending = false;
            }
            notifyListeners();
          } catch (_) {
            // The list loads without a filter, and the next call tries again.
          }
        }().whenComplete(() {
          // Another account's load may have replaced this one meanwhile.
          if (identical(_loadingSearchFilters, load)) {
            _loadingSearchFilters = null;
          }
        });
    _loadingSearchFilters = load;
    return load;
  }

  /// Applies the [searchFilters] named in [filters], or none, and reloads the
  /// first page.
  Future<void> applyFilters({Set<String> filters = const {}}) {
    _activeFilters = filters;
    _defaultFiltersPending = false;
    return fetchProducts(forceRefresh: true);
  }

  /// Fetches the first page of products with the current filters.
  ///
  /// Ignored while another load is running, unless [forceRefresh] is set. Only
  /// [applyFilters] and [clearFilters] change the filters, so a search or a
  /// refresh keeps them.
  Future<void> fetchProducts({
    String? searchQuery,
    bool forceRefresh = false,
  }) async {
    // Even the first list must be fetched under the backend's default filter.
    if (_searchFilters == null) await loadSearchFilters();
    if (forceRefresh) {
      _products = [];
      _isLoading = false;
      _currentPage = 0;
      _hasMoreData = true;
      _totalProducts = 0;
      notifyListeners();
    }

    if (_isLoading) {
      return;
    }

    _currentSearchQuery = searchQuery ?? _currentSearchQuery;

    final seq = ++_listSeq;
    _isLoading = true;
    _error = null;
    _isOfflineCached = false;
    _currentPage = 0;
    notifyListeners();

    try {
      final products = await _service.fetchProducts(
        searchQuery: _currentSearchQuery.isEmpty ? null : _currentSearchQuery,
        filterDomain: _filterDomain,
        isStorable: _isStorable,
        hasActivityException: _hasActivityException,
        hasNegativeStock: _hasNegativeStock,
        limit: _pageSize,
        offset: 0,
      );

      final count = await _service.getProductCount(
        searchQuery: _currentSearchQuery.isEmpty ? null : _currentSearchQuery,
        filterDomain: _filterDomain,
        isStorable: _isStorable,
        hasActivityException: _hasActivityException,
        hasNegativeStock: _hasNegativeStock,
      );

      if (seq != _listSeq) return;
      _products = products;
      _totalProducts = count;
      _hasMoreData = products.length >= _pageSize;
    } catch (e) {
      if (seq != _listSeq) return;
      if (e is NoInternetException || e is ServerUnreachableException) {
        _products = [];
        _totalProducts = 0;
        _hasMoreData = false;
      }
      _error = OdooErrorMapper.toUserMessage(e);
    } finally {
      if (seq == _listSeq) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }
  }

  /// Sets the field to group by, or none when null.
  ///
  /// Does not fetch the groups; call [fetchGroupSummary] next.
  void setGroupBy(String? groupBy) {
    _selectedGroupBy = groupBy;
    _isGrouped = groupBy != null;
    // A summary still on its way belongs to the old grouping.
    _groupSeq++;
    _isLoadingGroups = false;
    _groupError = null;
    _failedGroups.clear();
    if (groupBy == null) {
      _groupSummary.clear();
      _groupDomains.clear();
      _loadedGroups.clear();
    }
    notifyListeners();
  }

  /// Reads which fields the server can group by, and its product types.
  Future<void> fetchGroupByOptions() async {
    try {
      final hasProduct = await OdooMetadataService.hasModel('product.product');
      if (!hasProduct) {
        _groupByOptions = {};
        notifyListeners();
        return;
      }

      final fieldsResult = await OdooSessionManager.callKwWithCompany({
        'model': 'product.template',
        'method': 'fields_get',
        'args': [],
        'kwargs': {
          'attributes': ['string', 'type', 'selection'],
        },
      });

      final fields = fieldsResult as Map<String, dynamic>;

      final typeField = fields['type'];
      final selection = typeField is Map ? typeField['selection'] : null;
      _typeOptions = {
        if (selection is List)
          for (final option in selection)
            if (option is List && option.length >= 2)
              option[0].toString(): option[1].toString(),
      };
      _hasStorableField = fields.containsKey('is_storable');

      final options = <String, String>{
        'type': 'Product Type',
        'categ_id': 'Product Category',
        'pos_categ_ids': 'POS Category',
      };

      _groupByOptions = {};
      options.forEach((key, value) {
        if (fields.containsKey(key)) {
          _groupByOptions[key] = value;
        }
      });

      notifyListeners();
    } catch (_) {
      // The group-by choices stay as they are.
    }
  }

  /// Reloads the groups and their counts under the current filters.
  ///
  /// Groups already loaded are loaded again, so they don't keep the products of
  /// the old filters. A failure ends up in [groupError].
  Future<void> fetchGroupSummary() async {
    if (_selectedGroupBy == null) return;

    if (_searchFilters == null) await loadSearchFilters();
    final seq = ++_groupSeq;
    _isLoadingGroups = true;
    _groupError = null;
    notifyListeners();
    try {
      final domains = <String, List<dynamic>>{};
      final summary = await _groupService.fetchGroupSummary(
        groupByField: _selectedGroupBy!,
        domain: _domain,
        domainsOut: domains,
        typeLabels: _typeOptions,
      );

      // Overtaken by a newer search or filter, or the grouping was removed.
      if (seq != _groupSeq) return;

      final reopen = _loadedGroups.keys.where(summary.containsKey).toList();
      _groupSummary = summary;
      _groupDomains
        ..clear()
        ..addAll(domains);
      _loadedGroups.clear();
      _failedGroups.clear();
      _isLoadingGroups = false;
      notifyListeners();
      for (final groupKey in reopen) {
        await loadGroupProducts(groupKey);
      }
    } catch (e) {
      if (seq != _groupSeq) return;
      // The groups on screen belong to the search before this one.
      _groupSummary = {};
      _groupDomains.clear();
      _loadedGroups.clear();
      _failedGroups.clear();
      _groupError = OdooErrorMapper.toUserMessage(e);
      _isLoadingGroups = false;
      notifyListeners();
    }
  }

  /// Loads the first products of [groupKey]; see [hasGroupFailed].
  Future<void> loadGroupProducts(String groupKey) async {
    if (_selectedGroupBy == null) return;

    if (!_groupDomains.containsKey(groupKey)) await fetchGroupSummary();
    final domain = _groupDomains[groupKey];
    if (domain == null) return;
    if (_failedGroups.remove(groupKey)) notifyListeners();

    try {
      final products = await _groupService.fetchGroupProducts(
        domain: domain,
        limit: _groupPageSize,
        offset: 0,
      );

      // A newer summary replaced the group's domain meanwhile, so these are the
      // old search's products.
      if (!identical(_groupDomains[groupKey], domain)) return;
      _loadedGroups[groupKey] = products;
      notifyListeners();
    } catch (_) {
      if (!identical(_groupDomains[groupKey], domain)) return;
      _failedGroups.add(groupKey);
      notifyListeners();
    }
  }

  /// How many products a group loads at a time.
  static const int _groupPageSize = 50;

  /// Appends the next page of [groupKey]'s products to those it shows.
  Future<void> loadMoreGroupProducts(String groupKey) async {
    final loaded = _loadedGroups[groupKey];
    final domain = _groupDomains[groupKey];
    if (loaded == null || domain == null) return loadGroupProducts(groupKey);

    try {
      final more = await _groupService.fetchGroupProducts(
        domain: domain,
        limit: _groupPageSize,
        offset: loaded.length,
      );
      if (!identical(_groupDomains[groupKey], domain)) return;
      _loadedGroups[groupKey] = [...loaded, ...more];
      notifyListeners();
    } catch (_) {
      // The group keeps what it shows.
    }
  }

  /// Brings back Odoo's default filter when no filter is active.
  ///
  /// Pull-to-refresh uses it, to match reloading the page in Odoo. Filters the
  /// user chose are kept. Returns whether anything changed; the caller reloads
  /// the list.
  bool restoreDefaultFilters() {
    if (_activeFilters.isNotEmpty ||
        _hasActivityException != null ||
        _hasNegativeStock != null) {
      return false;
    }
    final filters = _searchFilters;
    if (filters == null) {
      // Not loaded yet: the next load applies the defaults.
      _defaultFiltersPending = true;
      return true;
    }
    if (filters.defaults.isEmpty) return false;
    _activeFilters = filters.defaults;
    notifyListeners();
    return true;
  }

  /// Clears the filters and the grouping, but not the search, without
  /// reloading.
  void clearFilters() {
    _activeFilters = const {};
    _defaultFiltersPending = false;
    _isStorable = null;
    _hasActivityException = null;
    _hasNegativeStock = null;
    _selectedGroupBy = null;
    _isGrouped = false;
    _groupSeq++;
    _groupSummary.clear();
    _groupDomains.clear();
    _loadedGroups.clear();
    notifyListeners();
  }

  /// Clears everything when the account changes.
  ///
  /// Answers still on their way for the previous account are dropped.
  void resetState() {
    _listSeq++;
    _groupSeq++;
    _products = [];
    _isLoading = false;
    _currentPage = 0;
    _hasMoreData = true;
    _totalProducts = 0;
    _error = null;
    _hasLoadedOnce = false;
    _currentSearchQuery = '';
    _accountGeneration++;
    _searchFilters = null;
    _loadingSearchFilters = null;
    _activeFilters = const {};
    _defaultFiltersPending = true;
    _isStorable = null;
    _hasActivityException = null;
    _hasNegativeStock = null;
    _groupByOptions = {};
    _selectedGroupBy = null;
    _isGrouped = false;
    _groupSummary = {};
    _groupDomains.clear();
    _loadedGroups.clear();
    _typeOptions = {};
    _hasStorableField = false;
    notifyListeners();
  }
}
