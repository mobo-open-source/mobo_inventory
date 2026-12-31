import 'package:flutter/foundation.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/odoo_session_manager.dart';
import '../data/company_local_datasource.dart';

/// Companies the user can work in, and which of them requests are scoped to.
///
/// [selectedCompanyId] is the active company. [selectedAllowedCompanyIds] are
/// the companies whose records are shown; requests send them as
/// `allowed_company_ids`. Companies are plain `{id, name}` maps.
class CompanyProvider extends ChangeNotifier {
  final CompanyLocalDataSource _localDataSource;

  CompanyProvider({CompanyLocalDataSource? localDataSource})
    : _localDataSource = localDataSource ?? CompanyLocalDataSource();

  List<Map<String, dynamic>> _companies = [];
  int? _selectedCompanyId;
  List<int> _selectedAllowedCompanyIds = [];
  bool _loading = false;
  bool _switching = false;
  String? _error;

  List<Map<String, dynamic>> get companies => _companies;
  int? get selectedCompanyId => _selectedCompanyId;
  List<int> get selectedAllowedCompanyIds => _selectedAllowedCompanyIds;
  bool get isLoading => _loading;
  bool get isSwitching => _switching;
  String? get error => _error;

  Map<String, dynamic>? get selectedCompany {
    if (_selectedCompanyId == null) return null;
    try {
      return _companies.firstWhere((c) => c['id'] == _selectedCompanyId);
    } catch (e) {
      return null;
    }
  }

  /// Sets the companies whose records requests return (`allowed_company_ids`).
  ///
  /// Unknown ids are dropped. The active company does not change and always
  /// stays in the list.
  Future<void> setAllowedCompanies(List<int> allowedIds) async {
    final availableIds = _companies.map((c) => c['id'] as int).toSet();
    final filtered = allowedIds
        .where((id) => availableIds.contains(id))
        .toList();
    if (_selectedCompanyId != null && !filtered.contains(_selectedCompanyId)) {
      filtered.add(_selectedCompanyId!);
    }
    _selectedAllowedCompanyIds = filtered;
    await _applySelection();
    notifyListeners();
  }

  /// Clears all company state on logout or account switch, so nothing of the
  /// outgoing account reaches the next session.
  void reset() {
    _companies = [];
    _selectedCompanyId = null;
    _selectedAllowedCompanyIds = [];
    _loading = false;
    _switching = false;
    _error = null;
    notifyListeners();
  }

  /// Loads the companies from the server and applies the active one to the
  /// session.
  ///
  /// The active company is a switch still waiting to be sent, if there is one,
  /// else the server's current company, else the one saved on the device. The
  /// allowed companies stay as the user ticked them, or start over from the
  /// active one when [keepAllowed] is false or the active one is not among
  /// them.
  ///
  /// Uses the companies cached on the device when there is no session or the
  /// server cannot be reached. Returns whether the companies came from the
  /// server.
  Future<bool> initialize({bool keepAllowed = true}) async {
    if (_loading) return false;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final session = await OdooSessionManager.getCurrentSession();
      if (session == null) {
        _companies = await _localDataSource.getAllCompanies();
        _selectedCompanyId = null;
        return false;
      }

      List<int> companyIds = [];
      int? currentCompanyId;
      Map<int, String> companyNames = {};

      final sessionInfo = await OdooSessionManager.getSessionInfo();
      if (sessionInfo != null) {
        if (sessionInfo['company_id'] != null) {
          currentCompanyId = sessionInfo['company_id'] is int
              ? sessionInfo['company_id']
              : int.tryParse(sessionInfo['company_id'].toString());
        }

        // `user_companies` also names the companies, which saves a request.
        if (sessionInfo['user_companies'] != null) {
          try {
            final userCompaniesRaw = sessionInfo['user_companies'];
            if (userCompaniesRaw is Map) {
              final allowedRaw = userCompaniesRaw['allowed_companies'];
              if (allowedRaw is Map) {
                for (var entry in allowedRaw.entries) {
                  final id = int.tryParse(entry.key.toString()) ?? -1;
                  if (id > 0) {
                    companyIds.add(id);
                    final companyData = entry.value;
                    if (companyData is Map) {
                      companyNames[id] =
                          companyData['name']?.toString() ?? 'Company $id';
                    }
                  }
                }
              }
              // `current_company` is an id, or `[id, name]` on older versions.
              if (currentCompanyId == null) {
                final currentRaw = userCompaniesRaw['current_company'];
                if (currentRaw is List && currentRaw.isNotEmpty) {
                  currentCompanyId = currentRaw[0] is int
                      ? currentRaw[0]
                      : int.tryParse(currentRaw[0].toString());
                } else if (currentRaw is int) {
                  currentCompanyId = currentRaw;
                }
              }
            }
          } catch (_) {}
        }
      }

      if (companyIds.isEmpty) {
        // Not in the session info: read them from the user record.
        final userRes = await OdooSessionManager.safeCallKwWithoutCompany({
          'model': 'res.users',
          'method': 'read',
          'args': [
            [session.userId],
            ['company_id', 'company_ids'],
          ],
          'kwargs': {},
        });

        if (userRes is List && userRes.isNotEmpty) {
          final row = userRes.first as Map<String, dynamic>;
          if (row['company_ids'] is List) {
            final raw = row['company_ids'] as List;
            companyIds = raw.whereType<int>().toList();
          }
          if (row['company_id'] is List &&
              (row['company_id'] as List).isNotEmpty) {
            currentCompanyId = (row['company_id'] as List).first as int?;
          }
        }
      }

      if (companyIds.isEmpty) {
        _companies = [];
        _selectedCompanyId = currentCompanyId;
        return true;
      }

      if (companyNames.isNotEmpty) {
        _companies =
            companyNames.entries
                .map((e) => <String, dynamic>{'id': e.key, 'name': e.value})
                .toList()
              ..sort(
                (a, b) => (a['name'] as String).compareTo(b['name'] as String),
              );
      } else {
        final companiesRes = await OdooSessionManager.safeCallKwWithoutCompany({
          'model': 'res.company',
          'method': 'search_read',
          'args': [
            [
              ['id', 'in', companyIds],
            ],
          ],
          'kwargs': {
            'fields': ['id', 'name'],
            'order': 'name asc',
          },
        });

        final serverCompanies = (companiesRes is List)
            ? companiesRes.cast<Map<String, dynamic>>()
            : <Map<String, dynamic>>[];

        _companies = serverCompanies;
      }

      try {
        await _localDataSource.putAllCompanies(_companies);
      } catch (_) {
        // Only the offline copy is missing.
      }

      final prefs = await SharedPreferences.getInstance();
      final waitingId = await _sendPendingSwitch(
        session.userId,
        companyIds,
        currentCompanyId,
      );

      final candidates = [
        waitingId,
        currentCompanyId,
        prefs.getInt('selected_company_id'),
      ].whereType<int>().where(companyIds.contains);
      final activeId = candidates.isNotEmpty
          ? candidates.first
          : companyIds.first;

      final ticked =
          (prefs.getStringList('selected_allowed_company_ids') ?? const [])
              .map(int.tryParse)
              .whereType<int>()
              .where(companyIds.contains)
              .toList();

      _selectedCompanyId = activeId;
      _selectedAllowedCompanyIds = keepAllowed && ticked.contains(activeId)
          ? ticked
          : [activeId];
      await _applySelection();
      return true;
    } catch (e) {
      await _restoreFromDevice();
      if (_companies.isEmpty) _error = e.toString();
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Sends a company switch made while the server could not be reached.
  ///
  /// Returns the company to use, or null when no switch is waiting. One the
  /// server refuses, or whose company is gone, is dropped. One that still
  /// cannot be sent stays queued and is used on this device until then.
  Future<int?> _sendPendingSwitch(
    int userId,
    List<int> companyIds,
    int? currentCompanyId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final pendingId = prefs.getInt('pending_company_id');
    if (pendingId == null) return null;

    int? result;
    if (companyIds.contains(pendingId)) {
      try {
        if (pendingId != currentCompanyId) {
          await _applyCompanyOnServer(userId, pendingId);
        }
        result = pendingId;
      } on OdooException {
        // Refused: the server's own current company is used.
      } catch (_) {
        return pendingId;
      }
    }
    await prefs.remove('pending_company_id');
    return result;
  }

  /// Uses the companies and the selection kept on the device.
  Future<void> _restoreFromDevice() async {
    try {
      if (_companies.isEmpty) {
        _companies = await _localDataSource.getAllCompanies();
      }
      if (_selectedCompanyId == null) {
        _selectedCompanyId = await OdooSessionManager.getSelectedCompanyId();
        _selectedAllowedCompanyIds =
            await OdooSessionManager.getSelectedAllowedCompanyIds();
      }
    } catch (_) {
      // Nothing usable on the device: the list stays empty.
    }
  }

  /// Saves the selection and uses it for every request from now on.
  Future<void> _applySelection() async {
    final activeId = _selectedCompanyId;
    if (activeId == null) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selected_company_id', activeId);
    await prefs.setStringList('selected_allowed_company_ids', [
      for (final id in _selectedAllowedCompanyIds) '$id',
    ]);
    await OdooSessionManager.updateCompanySelection(
      companyId: activeId,
      allowedCompanyIds: _selectedAllowedCompanyIds,
    );
  }

  /// Reloads only the companies list, leaving the selection alone.
  ///
  /// Use this after a company switch, where [initialize] could reset the
  /// selection.
  Future<void> refreshCompaniesList() async {
    _loading = true;
    notifyListeners();

    try {
      final list = await OdooSessionManager.getAllowedCompaniesList();
      // An empty answer is a failed read, so the loaded list is kept.
      if (list.isNotEmpty) _companies = list;
    } catch (_) {
      // The loaded list is kept.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Makes [companyId] the active company, on the server and on this device.
  ///
  /// Returns true when the server has it. When the server cannot be reached,
  /// the switch is applied on this device and queued, and [initialize] sends it
  /// later. When the server refuses it, nothing changes and [error] says so.
  Future<bool> switchCompany(int companyId) async {
    if (_selectedCompanyId == companyId) return true;
    _switching = true;
    _error = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final session = await OdooSessionManager.getCurrentSession();

      var sent = false;
      if (session != null) {
        try {
          await _applyCompanyOnServer(session.userId, companyId);
          sent = true;
        } on OdooException {
          _error =
              'Odoo did not accept the company switch. Your company has not '
              'changed.';
          return false;
        } catch (_) {
          // Most likely offline: queued below, and used locally until then.
        }
      }
      if (sent) {
        await prefs.remove('pending_company_id');
      } else {
        await prefs.setInt('pending_company_id', companyId);
      }

      _selectedCompanyId = companyId;
      if (!_selectedAllowedCompanyIds.contains(companyId)) {
        _selectedAllowedCompanyIds = [..._selectedAllowedCompanyIds, companyId];
      }
      await _applySelection();
      notifyListeners();

      await refreshCompaniesList();
      return sent;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      _switching = false;
      notifyListeners();
    }
  }

  /// Saves [companyId] as the user's current company in Odoo.
  ///
  /// The allowed companies are not written on purpose: `company_ids` on
  /// `res.users` is the user's permanent access to companies. The selection
  /// only travels as `allowed_company_ids` in the context of each request.
  Future<void> _applyCompanyOnServer(int userId, int companyId) async {
    await OdooSessionManager.safeCallKwWithoutCompany({
      'model': 'res.users',
      'method': 'write',
      'args': [
        [userId],
        {'company_id': companyId},
      ],
      'kwargs': {},
    });
  }

  /// Adds [companyId] to the allowed companies, or removes it. The active
  /// company cannot be removed.
  Future<void> toggleAllowedCompany(int companyId) async {
    if (_selectedAllowedCompanyIds.contains(companyId)) {
      if (companyId == _selectedCompanyId) {
        return;
      }
      _selectedAllowedCompanyIds = _selectedAllowedCompanyIds
          .where((id) => id != companyId)
          .toList();
    } else {
      _selectedAllowedCompanyIds = [..._selectedAllowedCompanyIds, companyId];
    }

    await _applySelection();
    notifyListeners();
  }

  /// Allows every available company.
  Future<void> selectAllCompanies() async {
    final allIds = _companies.map((c) => c['id'] as int).toList();
    await setAllowedCompanies(allIds);
  }

  /// Allows only the active company.
  Future<void> deselectAllCompanies() async {
    if (_selectedCompanyId != null) {
      await setAllowedCompanies([_selectedCompanyId!]);
    }
  }

  /// Whether [companyId] is in the allowed companies.
  bool isCompanyAllowed(int companyId) {
    return _selectedAllowedCompanyIds.contains(companyId);
  }
}
