import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/secure_storage_service.dart';
import '../services/session_store.dart';

/// A signed-in Odoo session: server, database, user, password and company
/// scope.
class AppSessionData {
  final OdooSession odooSession;

  /// Empty when the session was restored by its id without a saved password.
  final String password;
  final String serverUrl;
  final String database;

  /// Local expiry. Once it has passed, the session is checked with the server
  /// before its next use. Null means never.
  final DateTime? expiresAt;

  /// The company chosen in the app, or null for the session's own company.
  final int? selectedCompanyId;

  /// The companies whose records requests may return.
  final List<int> allowedCompanyIds;

  const AppSessionData({
    required this.odooSession,
    required this.password,
    required this.serverUrl,
    required this.database,
    this.expiresAt,
    this.selectedCompanyId,
    this.allowedCompanyIds = const [],
  });

  /// Whether [expiresAt] has passed.
  bool get isExpired =>
      expiresAt != null ? DateTime.now().isAfter(expiresAt!) : false;

  String get userLogin => odooSession.userLogin;
  String get userName => odooSession.userName;
  int get userId => odooSession.userId;
  String get sessionId => odooSession.id;

  /// The active company: [selectedCompanyId], else the session's own.
  int get companyId => selectedCompanyId ?? odooSession.companyId;

  /// Returns a copy with the given values replaced.
  ///
  /// A null argument keeps the current value, so a field cannot be cleared this
  /// way.
  AppSessionData copyWith({
    OdooSession? odooSession,
    String? password,
    String? serverUrl,
    String? database,
    DateTime? expiresAt,
    int? selectedCompanyId,
    List<int>? allowedCompanyIds,
  }) {
    return AppSessionData(
      odooSession: odooSession ?? this.odooSession,
      password: password ?? this.password,
      serverUrl: serverUrl ?? this.serverUrl,
      database: database ?? this.database,
      expiresAt: expiresAt ?? this.expiresAt,
      selectedCompanyId: selectedCompanyId ?? this.selectedCompanyId,
      allowedCompanyIds: allowedCompanyIds ?? this.allowedCompanyIds,
    );
  }

  /// The secure storage key of one account's password.
  ///
  /// It must name the server: `admin` is user 2 on nearly every Odoo database,
  /// so without it two servers with the same database name would share one
  /// password, and one would be sent the other's.
  static String passwordKey({
    required String serverUrl,
    required String database,
    required String userLogin,
  }) {
    var server = serverUrl.trim().toLowerCase();
    while (server.endsWith('/')) {
      server = server.substring(0, server.length - 1);
    }
    return 'session_password::$server::$database::$userLogin';
  }

  /// Where older versions kept a password: under the user alone, with or
  /// without the database.
  static List<String> legacyPasswordKeys({
    required Object? userId,
    required Object? userLogin,
    required Object? database,
  }) => [
    'password_${userLogin}_$database',
    'password_${userId}_$database',
    'session_password_username_$userLogin',
    'session_password_$userId',
  ];

  /// Saves the session to [SharedPreferences], and its id and password to
  /// secure storage.
  ///
  /// An empty password is never written. A session restored by its id carries
  /// none, and saving that would erase the stored one.
  Future<void> saveToPrefs() async {
    final prefs = await SharedPreferences.getInstance();

    await SessionStore.saveCurrent(odooSession.id);
    await prefs.setString('userLogin', odooSession.userLogin);
    await prefs.setString('database', database);
    await prefs.setString('serverUrl', serverUrl);
    await prefs.setString('serverVersion', odooSession.serverVersion);
    await prefs.setInt('userId', odooSession.userId);

    if (expiresAt != null) {
      await prefs.setString('expiresAt', expiresAt!.toIso8601String());
    } else {
      await prefs.remove('expiresAt');
    }

    if (selectedCompanyId != null) {
      await prefs.setInt('selected_company_id', selectedCompanyId!);
    } else {
      await prefs.remove('selected_company_id');
    }

    await prefs.setStringList(
      'selected_allowed_company_ids',
      allowedCompanyIds.map((e) => e.toString()).toList(),
    );
    await prefs.setString('userName', odooSession.userName);
    await prefs.setBool('isLoggedIn', true);

    if (password.isEmpty) return;
    await SecureStorageService.instance.storePassword(
      passwordKey(
        serverUrl: serverUrl,
        database: database,
        userLogin: odooSession.userLogin,
      ),
      password,
    );
  }

  /// Reads the saved password of the active account, or an empty string.
  ///
  /// One stored by an older version is moved to [passwordKey]. The active
  /// account was the last to write it, so it is this account's.
  static Future<String> _loadPassword({
    required String serverUrl,
    required String database,
    required String userLogin,
    required int userId,
  }) async {
    final storage = SecureStorageService.instance;
    final key = passwordKey(
      serverUrl: serverUrl,
      database: database,
      userLogin: userLogin,
    );
    final password = await storage.getPassword(key);
    if (password != null && password.isNotEmpty) return password;

    final legacyKeys = legacyPasswordKeys(
      userId: userId,
      userLogin: userLogin,
      database: database,
    );
    var found = '';
    for (final legacyKey in legacyKeys) {
      found = await storage.getPassword(legacyKey) ?? '';
      if (found.isNotEmpty) break;
    }
    if (found.isEmpty) return '';

    await storage.storePassword(key, found);
    for (final legacyKey in legacyKeys) {
      await storage.deletePassword(legacyKey);
    }
    return found;
  }

  /// Restores the saved session.
  ///
  /// Returns null when no one is signed in or a value is missing. The password
  /// may be empty, as the session id alone still signs the user in. The partner,
  /// language and timezone of the restored [OdooSession] are placeholders, as
  /// they are not saved.
  static Future<AppSessionData?> fromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
    if (!isLoggedIn) return null;

    final sessionId = await SessionStore.current();
    final userLogin = prefs.getString('userLogin');
    final database = prefs.getString('database');
    String? serverUrl = prefs.getString('serverUrl');
    final userId = prefs.getInt('userId');
    final serverVersion = prefs.getString('serverVersion') ?? '16';

    if (sessionId.isEmpty ||
        [userLogin, database, serverUrl, userId].contains(null)) {
      return null;
    }

    serverUrl = serverUrl!.trim();
    if (!serverUrl.startsWith('http://') && !serverUrl.startsWith('https://')) {
      serverUrl = 'https://$serverUrl';
    }

    final password = await _loadPassword(
      serverUrl: serverUrl,
      database: database!,
      userLogin: userLogin!,
      userId: userId!,
    );

    DateTime? expiresAt;
    final expiresAtStr = prefs.getString('expiresAt');
    if (expiresAtStr != null && expiresAtStr.isNotEmpty) {
      try {
        expiresAt = DateTime.parse(expiresAtStr);
      } catch (_) {
        // An unreadable date counts as no date.
      }
    }

    int? companyId;
    if (prefs.containsKey('selected_company_id')) {
      companyId = prefs.getInt('selected_company_id');
    }

    final allowedRaw =
        prefs.getStringList('selected_allowed_company_ids') ?? const [];
    final allowed = allowedRaw
        .map((e) => int.tryParse(e) ?? -1)
        .where((e) => e > 0)
        .toList();

    final odooSession = OdooSession(
      id: sessionId,
      userId: userId,
      partnerId: 0,
      companyId: companyId ?? 0,
      allowedCompanies: [],
      userLogin: userLogin,
      userName: prefs.getString('userName') ?? '',
      userLang: 'en_US',
      userTz: 'UTC',
      isSystem: false,
      dbName: database,
      serverVersion: serverVersion,
    );

    return AppSessionData(
      odooSession: odooSession,
      password: password,
      serverUrl: serverUrl,
      database: database,
      expiresAt: expiresAt,
      selectedCompanyId: companyId,
      allowedCompanyIds: allowed,
    );
  }
}
