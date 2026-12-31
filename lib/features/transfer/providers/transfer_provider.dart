import 'package:flutter/material.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/odoo/odoo_compat.dart';
import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/transfer_model.dart';
import '../services/transfer_service.dart';

/// Holds the internal transfer list with its filters, groups and pages, and
/// creates, edits and processes transfers.
class TransferProvider extends ChangeNotifier {
  final TransferService _service = TransferService();

  bool _isLoading = false;
  String? _error;
  List<InternalTransfer> _transfers = [];
  int _totalCount = 0;
  int _currentPage = 0;
  final int _pageSize = 20;
  bool _hasLoadedOnce = false;

  /// Number of the latest list fetch (a search or a page).
  ///
  /// An answer to an older fetch is dropped, so a slow search cannot overwrite
  /// what a newer one loaded.
  int _listSeq = 0;

  /// Number of the latest group-summary fetch, used like [_listSeq].
  int _groupSeq = 0;

  String _searchQuery = '';
  List<String> _selectedStates = [];
  DateTime? _startDate;
  DateTime? _endDate;
  String? _selectedGroupBy;

  Map<String, int> _groupSummary = {};
  final Map<String, List<InternalTransfer>> _loadedGroups = {};

  /// The Odoo domain that selects each group's transfers, by group label.
  final Map<String, List<dynamic>> _groupDomains = {};

  List<Map<String, dynamic>> _pickingTypes = [];
  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _products = [];

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<InternalTransfer> get transfers => _transfers;
  int get totalCount => _totalCount;
  String get searchQuery => _searchQuery;
  List<String> get selectedStates => _selectedStates;
  DateTime? get startDate => _startDate;
  DateTime? get endDate => _endDate;
  String? get selectedGroupBy => _selectedGroupBy;
  bool get isGrouped => _selectedGroupBy != null;
  Map<String, int> get groupSummary => _groupSummary;
  Map<String, List<InternalTransfer>> get loadedGroups => _loadedGroups;

  List<Map<String, dynamic>> get pickingTypes => _pickingTypes;
  List<Map<String, dynamic>> get locations => _locations;
  List<Map<String, dynamic>> get products => _products;

  int get pageSize => _pageSize;
  int get currentPage => _currentPage;
  int get currentStartIndex => (_currentPage * _pageSize) + 1;
  int get currentEndIndex => (_currentPage + 1) * _pageSize > _totalCount
      ? _totalCount
      : (_currentPage + 1) * _pageSize;
  int get totalPages =>
      _totalCount > 0 ? ((_totalCount - 1) ~/ _pageSize) + 1 : 0;
  bool get canGoToPreviousPage => _currentPage > 0;
  bool get canGoToNextPage => (_currentPage + 1) * _pageSize < _totalCount;
  bool get hasLoadedOnce => _hasLoadedOnce;

  /// Returns the pager text, such as `21-40/57`.
  String getPaginationText() {
    if (_totalCount == 0 && _transfers.isEmpty) return "0 items";
    if (_totalCount == 0) return "${_transfers.length} items";

    final pageStart = (_currentPage * _pageSize) + 1;
    final pageEnd = currentEndIndex;
    return "$pageStart-$pageEnd/$_totalCount";
  }

  /// Loads the internal operation types of the allowed companies, then reloads
  /// the transfer list.
  Future<void> fetchPickingTypes() async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final allowedIds =
          await OdooSessionManager.getSelectedAllowedCompanyIds();
      final List<dynamic> domain = [
        ['code', '=', 'internal'],
      ];
      if (allowedIds.isNotEmpty) {
        domain.add('|');
        domain.add(['company_id', '=', false]);
        domain.add(['company_id', 'in', allowedIds]);
      }

      final res = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.picking.type',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': [
            'id',
            'name',
            'display_name',
            'company_id',
            'default_location_src_id',
            'default_location_dest_id',
            'code',
          ],
        },
      });

      if (res is List) {
        _pickingTypes = res.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      _error =
          'Failed to fetch picking types: ${OdooErrorMapper.toUserMessage(e)}';
    } finally {
      await fetchTransfers(forceRefresh: true, updateFilters: false);
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Loads up to 100 internal locations of the allowed companies.
  Future<void> fetchLocations() async {
    try {
      final allowedIds =
          await OdooSessionManager.getSelectedAllowedCompanyIds();
      final List<dynamic> domain = [
        ['usage', '=', 'internal'],
      ];
      if (allowedIds.isNotEmpty) {
        domain.add('|');
        domain.add(['company_id', '=', false]);
        domain.add(['company_id', 'in', allowedIds]);
      }

      final res = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.location',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': ['id', 'name', 'complete_name', 'company_id'],
          'limit': 100,
        },
      });

      if (res is List) {
        _locations = res.cast<Map<String, dynamic>>();
      }
      notifyListeners();
    } catch (e) {
      _error = 'Failed to fetch locations: ${OdooErrorMapper.toUserMessage(e)}';
      notifyListeners();
    }
  }

  /// Loads up to 50 products, matching [search] against their name and
  /// internal reference.
  Future<void> fetchProducts({String? search}) async {
    try {
      final domain = [];
      if (search != null && search.isNotEmpty) {
        domain.add('|');
        domain.add(['name', 'ilike', search]);
        domain.add(['default_code', 'ilike', search]);
      }

      final res = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': [
            'id',
            'name',
            'display_name',
            'default_code',
            'barcode',
            'uom_id',
            'qty_available',
            'virtual_available',
            'type',
            'list_price',
            'standard_price',
            'categ_id',
            'image_128',
          ],
          'limit': 50,
          'order': 'name asc',
        },
      });

      _products = res.cast<Map<String, dynamic>>();
      notifyListeners();
    } catch (e) {
      _error = 'Failed to fetch products: ${OdooErrorMapper.toUserMessage(e)}';
      notifyListeners();
    }
  }

  /// Creates a draft transfer with its moves and returns its id.
  ///
  /// The operation type and both locations must belong to one company. If a
  /// move cannot be created the picking is deleted again, so a failed create
  /// leaves no empty transfer behind. Sets [error] and rethrows on failure.
  Future<int?> createInternalTransfer({
    required int pickingTypeId,
    required int locationId,
    required int locationDestId,
    required List<Map<String, dynamic>> moveLines,
    DateTime? scheduledDate,
  }) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final formattedDate = scheduledDate != null
          ? formatOdooDateTime(scheduledDate)
          : null;

      int? extractCompanyId(dynamic cmp) {
        if (cmp is int) return cmp;
        if (cmp is List && cmp.isNotEmpty) return cmp[0] as int?;
        return null;
      }

      int? companyIdForPicking;
      try {
        final pt = _pickingTypes.firstWhere(
          (e) => (e['id'] as int) == pickingTypeId,
          orElse: () => <String, dynamic>{},
        );
        companyIdForPicking = extractCompanyId(pt['company_id']);
      } catch (_) {}

      companyIdForPicking ??= await OdooSessionManager.getSelectedCompanyId();

      int? locCompany(int id) {
        try {
          final loc = _locations.firstWhere(
            (e) => (e['id'] as int) == id,
            orElse: () => <String, dynamic>{},
          );
          return extractCompanyId(loc['company_id']);
        } catch (_) {
          return null;
        }
      }

      bool companyMatches(int? a, int? b) => a == null || b == null || a == b;

      // The cached list may be stale, so the server is asked first.
      final srcCmp =
          await _service.fetchLocationCompanyId(locationId) ??
          locCompany(locationId);
      final dstCmp =
          await _service.fetchLocationCompanyId(locationDestId) ??
          locCompany(locationDestId);
      if (!companyMatches(companyIdForPicking, srcCmp) ||
          !companyMatches(companyIdForPicking, dstCmp)) {
        _isLoading = false;
        _error =
            'Selected Operation Type and Locations must belong to the same company.';
        notifyListeners();
        throw Exception(_error);
      }

      final allowed = <int>{
        if (companyIdForPicking != null) companyIdForPicking,
        if (srcCmp != null) srcCmp,
        if (dstCmp != null) dstCmp,
      }.toList();

      final pickingResult = await OdooSessionManager.callKwWithCompany(
        {
          'model': 'stock.picking',
          'method': 'create',
          'args': [
            {
              'picking_type_id': pickingTypeId,
              'location_id': locationId,
              'location_dest_id': locationDestId,
              if (formattedDate != null) 'scheduled_date': formattedDate,
            },
          ],
          'kwargs': {},
        },
        companyId: companyIdForPicking,
        allowedCompanyIds: allowed,
      );

      if (pickingResult == null) {
        throw Exception('Failed to create transfer: No picking ID returned');
      }

      final pickingId = pickingResult is int
          ? pickingResult
          : int.parse(pickingResult.toString());

      final compat = await OdooCompat.current();

      try {
        for (final line in moveLines) {
          final Map<String, dynamic> moveVals = {
            'picking_id': pickingId,
            'product_id': line['product_id'],
            'product_uom_qty': line['quantity'],
            compat.stockMoveUomField: line['product_uom'],
            'location_id': locationId,
            'location_dest_id': locationDestId,
            'price_unit': (line['unit_price'] as num?)?.toDouble() ?? 0.0,
            // Odoo computes scheduled_date from the moves' `date`, so a move
            // without one reschedules the transfer to now.
            if (formattedDate != null) 'date': formattedDate,
          };

          if (compat.stockMoveHasName) {
            moveVals['name'] = line['product_name'] ?? 'Internal Transfer';
          }

          await OdooSessionManager.callKwWithCompany(
            {
              'model': 'stock.move',
              'method': 'create',
              'args': [moveVals],
              'kwargs': {},
            },
            companyId: companyIdForPicking,
            allowedCompanyIds: allowed,
          );
        }
      } catch (_) {
        try {
          await OdooSessionManager.callKwWithCompany(
            {
              'model': 'stock.picking',
              'method': 'unlink',
              'args': [
                [pickingId],
              ],
              'kwargs': {},
            },
            companyId: companyIdForPicking,
            allowedCompanyIds: allowed,
          );
        } catch (_) {}
        rethrow;
      }

      _isLoading = false;
      notifyListeners();
      return pickingId;
    } catch (e) {
      _error = 'Failed to create transfer: ${OdooErrorMapper.toUserMessage(e)}';

      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Loads the first page of transfers and their total count.
  ///
  /// With [updateFilters] the given search and dates replace the current ones,
  /// and so do [states] unless null; without it the current filters are kept.
  /// Does nothing while a load is running, unless [forceRefresh] is set.
  Future<void> fetchTransfers({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    bool forceRefresh = false,
    bool updateFilters = true,
  }) async {
    if (forceRefresh) {
      _transfers = [];
      _isLoading = false;
      _totalCount = 0;
      _currentPage = 0;
      notifyListeners();
    }

    if (_isLoading) return;

    if (updateFilters) {
      _searchQuery = searchQuery ?? '';

      if (states != null) {
        _selectedStates = states;
      }

      _startDate = startDate;
      _endDate = endDate;
    }

    final seq = ++_listSeq;
    _isLoading = true;
    _error = null;
    _currentPage = 0;
    notifyListeners();

    try {
      final operationTypeIssue = await _service
          .checkInternalOperationTypeStatus();
      if (seq != _listSeq) return;
      if (operationTypeIssue != null) {
        _isLoading = false;
        _error = operationTypeIssue;
        notifyListeners();
        return;
      }

      final transfers = await _service.fetchTransfers(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates.isEmpty ? null : _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: 0,
      );

      final count = await _service.getTransferCount(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates.isEmpty ? null : _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
      );

      if (seq != _listSeq) return;
      _transfers = transfers;
      _totalCount = count;
      _currentPage = 0;
    } catch (e) {
      if (seq != _listSeq) return;
      _error = 'Failed to fetch transfers: ${OdooErrorMapper.toUserMessage(e)}';
    } finally {
      // An older fetch must not end the loading of a newer one.
      if (seq == _listSeq) {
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
    final seq = ++_listSeq;
    _isLoading = true;
    _transfers = [];
    _error = null;
    notifyListeners();

    try {
      final transfers = await _service.fetchTransfers(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates.isEmpty ? null : _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: _currentPage * _pageSize,
      );

      if (seq != _listSeq) return;
      _transfers = transfers;
    } catch (e) {
      if (seq != _listSeq) return;
      _error = 'Failed to fetch transfers: ${OdooErrorMapper.toUserMessage(e)}';
    } finally {
      if (seq == _listSeq) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
    }
  }

  /// Appends the next page to [transfers].
  Future<void> loadMoreTransfers() async {
    if (_isLoading || _transfers.length >= _totalCount) return;

    _isLoading = true;
    notifyListeners();

    try {
      final nextPage = _currentPage + 1;
      final moreTransfers = await _service.fetchTransfers(
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates.isEmpty ? null : _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
        limit: _pageSize,
        offset: nextPage * _pageSize,
      );

      _transfers.addAll(moreTransfers);
      _currentPage = nextPage;
    } catch (e) {
      _error =
          'Failed to load more transfers: ${OdooErrorMapper.toUserMessage(e)}';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Loads the groups of the current grouping with their counts.
  ///
  /// Groups that were already loaded are loaded again under the new counts.
  Future<void> fetchGroupSummary() async {
    if (_selectedGroupBy == null) return;

    final seq = ++_groupSeq;
    try {
      final summary = await _service.fetchGroupSummary(
        groupByField: _selectedGroupBy!,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates.isEmpty ? null : _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
      );

      // Overtaken by a newer search or filter, or the grouping was removed.
      if (seq != _groupSeq) return;

      final reopen = _loadedGroups.keys
          .where((key) => summary.any((g) => g.label == key))
          .toList();
      _groupSummary = {for (final g in summary) g.label: g.count};
      _groupDomains
        ..clear()
        ..addAll({for (final g in summary) g.label: g.domain});
      _loadedGroups.clear();
      notifyListeners();
      for (final groupKey in reopen) {
        await loadGroupTransfers(groupKey);
      }
    } catch (e) {
      if (seq != _groupSeq) return;
      _error =
          'Failed to fetch group summary: ${OdooErrorMapper.toUserMessage(e)}';
      notifyListeners();
    }
  }

  /// Loads the first transfers of [groupKey] by the group's own Odoo domain,
  /// unless they are loaded already.
  Future<void> loadGroupTransfers(String groupKey) async {
    if (_loadedGroups.containsKey(groupKey)) return;

    try {
      final domain = _groupDomains[groupKey];
      final transfers = await _service.fetchTransfers(
        domainOverride: domain,
        searchQuery: _searchQuery.isEmpty ? null : _searchQuery,
        states: _selectedStates,
        startDate: _startDate,
        endDate: _endDate,
        limit: _groupPageSize,
      );

      // A newer summary replaced the group's domain while this loaded, so
      // these transfers belong to the old search.
      if (!identical(_groupDomains[groupKey], domain)) return;
      _loadedGroups[groupKey] = transfers;
      notifyListeners();
    } catch (_) {
      // The group stays empty; opening it again tries once more.
    }
  }

  /// How many transfers a group loads at a time.
  static const int _groupPageSize = 100;

  /// Appends the next page of [groupKey]'s transfers to those it shows.
  Future<void> loadMoreGroupTransfers(String groupKey) async {
    final loaded = _loadedGroups[groupKey];
    final domain = _groupDomains[groupKey];
    if (loaded == null || domain == null) return loadGroupTransfers(groupKey);

    try {
      final more = await _service.fetchTransfers(
        domainOverride: domain,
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

  /// Sets the grouping, or removes it when [groupBy] is null. Loads nothing.
  void setGroupBy(String? groupBy) {
    _selectedGroupBy = groupBy;
    // A summary still on its way belongs to the old grouping.
    _groupSeq++;
    if (groupBy == null) {
      _groupSummary.clear();
      _groupDomains.clear();
      _loadedGroups.clear();
    }
    notifyListeners();
  }

  /// Clears the search, the filters and the grouping. Loads nothing.
  void clearFilters() {
    _searchQuery = '';
    _selectedStates.clear();
    _startDate = null;
    _endDate = null;
    _selectedGroupBy = null;
    _groupSeq++;
    _groupSummary.clear();
    _groupDomains.clear();
    _loadedGroups.clear();
    notifyListeners();
  }

  /// Sets the scheduled date range to filter by. Loads nothing.
  void setDateRange(DateTime? start, DateTime? end) {
    _startDate = start;
    _endDate = end;
    notifyListeners();
  }

  /// Saves the differences between [original], the transfer as it was read
  /// from the server, and the edited values.
  ///
  /// Returns false and sets [error] when it fails.
  Future<bool> updateInternalTransfer({
    required InternalTransfer original,
    int? locationId,
    int? locationDestId,
    DateTime? scheduledDate,
    required List<Map<String, dynamic>> moveLines,
  }) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.updateInternalTransfer(
        original: original,
        locationId: locationId,
        locationDestId: locationDestId,
        scheduledDate: scheduledDate,
        moveLines: moveLines,
      );

      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _error = 'Failed to update transfer: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Cancels a transfer and reloads the list. Sets [error] and rethrows on
  /// failure.
  Future<bool> cancelInternalTransfer(int transferId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.cancelInternalTransfer(transferId);
      if (success) {
        await fetchTransfers(forceRefresh: true, updateFilters: false);
      }
      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _error = 'Failed to cancel transfer: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Reads a transfer with its moves. Returns null and sets [error] when it
  /// fails.
  Future<InternalTransfer?> fetchTransferDetails(int transferId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final transfer = await _service.fetchTransferDetails(transferId);

      _isLoading = false;
      notifyListeners();
      return transfer;
    } catch (e) {
      _error =
          'Failed to fetch transfer details: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  /// Confirms a draft transfer and reloads the list. Sets [error] and rethrows
  /// on failure.
  Future<bool> markAsTodo(int transferId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.markAsTodo(transferId);
      if (success) {
        await fetchTransfers(forceRefresh: true, updateFilters: false);
      }
      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _error =
          'Failed to mark transfer as todo: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Validates a transfer for its full demand and reloads the list. Sets
  /// [error] and rethrows on failure.
  Future<bool> validateTransfer(int transferId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final success = await _service.validateTransfer(transferId);
      if (success) {
        await fetchTransfers(forceRefresh: true, updateFilters: false);
      }
      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _error =
          'Failed to validate transfer: ${OdooErrorMapper.toUserMessage(e)}';
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Drops everything loaded, for use when the signed-in account changes.
  void resetState() {
    // Answers still on their way belong to the state being discarded.
    _listSeq++;
    _groupSeq++;
    _isLoading = false;
    _error = null;
    _transfers = [];
    _totalCount = 0;
    _currentPage = 0;
    _hasLoadedOnce = false;
    _searchQuery = '';
    _selectedStates = [];
    _startDate = null;
    _endDate = null;
    _selectedGroupBy = null;
    _groupSummary = {};
    _groupDomains.clear();
    _loadedGroups.clear();
    _pickingTypes = [];
    _locations = [];
    _products = [];
    notifyListeners();
  }
}
