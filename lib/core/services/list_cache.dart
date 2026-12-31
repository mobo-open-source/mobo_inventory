import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'odoo_session_manager.dart';

/// Keeps the last loaded lists on the device, so a screen has something to show
/// while it loads or when the server cannot be reached.
///
/// Every entry belongs to one account and one company selection: the same key
/// holds different records on another server, for another user or in another
/// company. Reads return null and writes do nothing while signed out.
class ListCache {
  ListCache._();

  static const String _prefix = 'list_cache';

  /// The start of the keys used before entries were kept apart by account.
  /// Whose data they hold is unknown, so they are deleted.
  static const List<String> _unscopedPrefixes = [
    'picking_',
    'manufacturing_overview_',
    'warehouse_data',
    'warehouse_detail_',
    'locations_all',
    'locations_parent_',
  ];

  static bool _removedUnscoped = false;

  static String _accountKey(String serverUrl, String database, Object userId) =>
      '$_prefix|$serverUrl|$database|$userId|';

  /// The key of [name] for the signed-in account and its selected companies.
  static Future<String?> _key(String name) async {
    final session = await OdooSessionManager.getCurrentSession();
    final userId = session?.userId;
    if (session == null || userId == null) return null;
    final companies = {...session.allowedCompanyIds}.toList()..sort();
    return '${_accountKey(session.serverUrl, session.database, userId)}'
        '${session.companyId}:${companies.join(',')}|$name';
  }

  static Future<SharedPreferences> _prefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!_removedUnscoped) {
      _removedUnscoped = true;
      await _removeWhere(
        prefs,
        (key) => _unscopedPrefixes.any((prefix) => key.startsWith(prefix)),
      );
    }
    return prefs;
  }

  static Future<void> _removeWhere(
    SharedPreferences prefs,
    bool Function(String key) test,
  ) async {
    for (final key in prefs.getKeys().where(test).toList()) {
      await prefs.remove(key);
    }
  }

  /// Returns the decoded entry [name], or null when there is none.
  static Future<dynamic> read(String name) async {
    try {
      final key = await _key(name);
      if (key == null) return null;
      final text = (await _prefs()).getString(key);
      return text == null || text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      // An unreadable entry counts as a missing one.
      return null;
    }
  }

  /// Stores [value], which must be encodable as JSON, as [name].
  static Future<void> write(String name, Object? value) async {
    try {
      final key = await _key(name);
      if (key == null) return;
      await (await _prefs()).setString(key, jsonEncode(value));
    } catch (_) {
      // The cache is only a convenience, so a failed write is ignored.
    }
  }

  /// Deletes every entry of one account, for when it is removed from the app.
  static Future<void> removeAccount({
    required String serverUrl,
    required String database,
    required Object userId,
  }) async {
    final start = _accountKey(serverUrl, database, userId);
    await _removeWhere(await _prefs(), (key) => key.startsWith(start));
  }
}
