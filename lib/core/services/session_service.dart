import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/appsession.dart';
import 'odoo_session_manager.dart';
import 'odoo_metadata_service.dart';
import 'list_cache.dart';
import 'secure_storage_service.dart';
import 'session_store.dart';
import 'connectivity_service.dart';
import 'device_user_agent.dart';
import '../utils/base64_utils.dart';

/// Holds the signed-in session for the UI, and the list of saved accounts.
///
/// Follows [OdooSessionManager] through its callbacks and notifies listeners on
/// every committed session change.
class SessionService extends ChangeNotifier {
  static final SessionService instance = SessionService._internal();
  factory SessionService() => instance;
  SessionService._internal();

  AppSessionData? _currentSession;
  bool _isInitialized = false;
  bool _isServerUnreachable = false;
  List<Map<String, dynamic>> _storedAccounts = [];

  @visibleForTesting
  void resetForTesting() {
    _currentSession = null;
    _isInitialized = false;
    _storedAccounts = [];
  }

  AppSessionData? get currentSession => _currentSession;
  bool get isInitialized => _isInitialized;
  bool get hasValidSession => _currentSession != null;
  bool get isServerUnreachable => _isServerUnreachable;
  List<Map<String, dynamic>> get storedAccounts => _storedAccounts;

  /// Restores the session and the saved accounts, and starts following session
  /// changes and the server's reachability. Later calls do nothing.
  Future<void> initialize() async {
    if (_isInitialized) {
      return;
    }

    OdooSessionManager.setSessionCallbacks(
      onSessionUpdated: (sessionModel) {
        updateSession(sessionModel);
      },
      onSessionCleared: () {
        clearSession();
      },
    );

    _currentSession = await OdooSessionManager.getCurrentSession();

    await _loadStoredAccounts();

    await _migratePasswordsToSecureStorage();

    if (_currentSession != null) {
      await _autoStoreCurrentSession();
    }

    _isInitialized = true;

    ConnectivityService.instance.onServerChanged.listen((isReachable) {
      setServerUnreachable(!isReachable);
    });

    notifyListeners();
  }

  /// Records whether the server can be reached, notifying only on a change.
  void setServerUnreachable(bool unreachable) {
    if (_isServerUnreachable != unreachable) {
      _isServerUnreachable = unreachable;
      notifyListeners();
    }
  }

  /// Checks the internet and the server now and updates [isServerUnreachable].
  Future<void> checkConnectivity() async {
    if (_currentSession == null) return;
    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(
        _currentSession!.serverUrl,
      );
      setServerUnreachable(false);
    } catch (e) {
      setServerUnreachable(true);
    }
  }

  /// Makes [newSession] the current one for the UI and updates the saved entry
  /// of its account. The session itself is saved by [OdooSessionManager].
  void updateSession(AppSessionData newSession) {
    _currentSession = newSession;
    notifyListeners();
    unawaited(_syncStoredAccount(newSession));
  }

  /// Keeps the saved entry of [session]'s account in step with the live
  /// session: its `sessionId`, `isCurrent` flag and `lastLogin`.
  ///
  /// This must run on every committed session change. Switching back to an
  /// account reuses its saved `sessionId`, so a stale one would force a new
  /// sign-in, with a new two-factor code. An account not saved yet is left to
  /// [storeAccount], which also fetches its name and avatar.
  Future<void> _syncStoredAccount(AppSessionData session) async {
    final index = _storedAccountIndex(session);
    if (index == -1) return;

    final existing = _storedAccounts[index];
    final alreadyInStep =
        existing['sessionId'] == session.sessionId &&
        existing['isCurrent'] == true;
    if (alreadyInStep) return;

    for (final account in _storedAccounts) {
      account['isCurrent'] = false;
    }
    _storedAccounts[index] = {
      ...existing,
      'sessionId': session.sessionId,
      'isCurrent': true,
      'lastLogin': DateTime.now().toIso8601String(),
    };
    await _saveStoredAccountsWithRetry();
    notifyListeners();
  }

  /// Position of [session]'s account in the saved list, or -1.
  int _storedAccountIndex(AppSessionData session) =>
      _storedAccounts.indexWhere((account) => _isAccountOf(account, session));

  /// Whether the saved [account] has the user, server and database of
  /// [session].
  static bool _isAccountOf(
    Map<String, dynamic> account,
    AppSessionData session,
  ) =>
      account['userId']?.toString() == session.userId.toString() &&
      (account['serverUrl'] ?? account['url']) == session.serverUrl &&
      account['database'] == session.database;

  /// Updates the saved name and avatar of [session]'s account, which the
  /// account switcher shows.
  ///
  /// Pass the session the data was read for, not the current one: a switch
  /// while the read is in flight must not put one account's name on another.
  /// Saves only when something changed, as the avatar is a full base64 image.
  Future<void> updateStoredAccountProfile(
    AppSessionData session, {
    String? name,
    String? imageBase64,
  }) async {
    final index = _storedAccountIndex(session);
    if (index == -1) return;

    final existing = _storedAccounts[index];
    final updated = Map<String, dynamic>.from(existing);
    if (name != null && name.isNotEmpty && name != 'false') {
      updated['name'] = name;
      updated['userName'] = name;
    }
    if (imageBase64 != null) {
      updated['imageBase64'] = imageBase64.isNotEmpty ? imageBase64 : null;
    }
    if (mapEquals(updated, existing)) return;

    _storedAccounts[index] = updated;
    await _saveStoredAccountsWithRetry();
    notifyListeners();
  }

  /// Drops the current session from the UI. Stored data is not touched.
  void clearSession() {
    _currentSession = null;
    notifyListeners();
  }

  /// Logs out and forgets every saved account, session and password.
  ///
  /// The active session, under the id the server last rotated it to, and those
  /// of all saved accounts are ended on the server too. Otherwise they would
  /// stay listed, and usable, under the user's devices in Odoo. The logout does
  /// not wait for the server to do so.
  Future<void> logout() async {
    final currentServerUrl = _currentSession?.serverUrl;
    final currentDatabase = _currentSession?.database;
    final serverSessions = _serverSessionsToEnd();

    try {
      for (final account in [..._storedAccounts]) {
        await _forgetAccount(account);
      }
      try {
        await OdooSessionManager.logout();
      } catch (_) {
        // The rest still has to go.
      }

      // A model wrongly cached as missing must not carry over to the next
      // login.
      OdooMetadataService.reset();

      await _clearStoredAccountsData();
      await _clearPasswordCaches();
      await _rememberServer(currentServerUrl, currentDatabase);
    } finally {
      clearSession();
    }

    for (final session in serverSessions) {
      unawaited(
        OdooSessionManager.endServerSession(
          url: session.url,
          database: session.database,
          sessionId: session.sessionId,
        ),
      );
    }
  }

  /// Signs out of the active account after the server ended its session (logged
  /// out in Odoo, or `db_name` moved to another database).
  ///
  /// The other saved accounts and the remembered server and database stay, so
  /// signing in again or switching is one step. Nothing is ended on the server,
  /// which already has.
  Future<void> endSessionKeepingAccounts() async {
    final currentServerUrl = _currentSession?.serverUrl;
    final currentDatabase = _currentSession?.database;

    try {
      try {
        await OdooSessionManager.logout();
      } catch (_) {
        // The server has ended the session, so what is left opens nothing.
      }
      OdooMetadataService.reset();
      await _rememberServer(currentServerUrl, currentDatabase);
    } finally {
      clearSession();
    }
  }

  /// The sessions a full logout ends: the active one under its live id, then
  /// every other saved account's.
  List<({String url, String database, String sessionId})>
  _serverSessionsToEnd() {
    final sessions = <({String url, String database, String sessionId})>[];
    final seen = <String>{};
    void add(String? url, String? database, String? sessionId) {
      if (url == null || url.isEmpty) return;
      if (sessionId == null || sessionId.isEmpty) return;
      if (!seen.add('$url|$sessionId')) return;
      sessions.add((url: url, database: database ?? '', sessionId: sessionId));
    }

    final current = _currentSession;
    if (current != null) {
      final live = OdooSessionManager.liveSessionId();
      add(
        current.serverUrl,
        current.database,
        live.isNotEmpty ? live : current.sessionId,
      );
    }
    for (final account in _storedAccounts) {
      // The active account's saved id may be the one rotated away from.
      if (current != null && _isAccountOf(account, current)) continue;
      add(
        (account['serverUrl'] ?? account['url'])?.toString(),
        account['database']?.toString(),
        account['sessionId']?.toString(),
      );
    }
    return sessions;
  }

  /// Keeps [serverUrl] and [database] as the ones the login screen offers.
  Future<void> _rememberServer(String? serverUrl, String? database) async {
    if (serverUrl == null || serverUrl.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('lastServerUrl', serverUrl);

      if (database != null && database.isNotEmpty) {
        await prefs.setString('lastDatabase', database);
        await prefs.setString('server_db_$serverUrl', database);
      }

      List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
      if (!urls.contains(serverUrl)) {
        urls.insert(0, serverUrl);
        if (urls.length > 10) {
          urls = urls.take(10).toList();
        }
        await prefs.setStringList('previous_server_urls', urls);
      }
    } catch (_) {
      // Only a convenience for the next sign-in.
    }
  }

  /// Loads the saved accounts with their session ids, skipping entries that
  /// cannot be decoded.
  Future<void> _loadStoredAccounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final accounts = <Map<String, dynamic>>[];
      var hasPlainSessionIds = false;

      for (final json in prefs.getStringList('stored_accounts') ?? const []) {
        final Map<String, dynamic> account;
        try {
          account = Map<String, dynamic>.from(jsonDecode(json));
        } catch (_) {
          continue;
        }
        if ((account['sessionId']?.toString() ?? '').isNotEmpty) {
          hasPlainSessionIds = true;
        } else {
          account['sessionId'] = await SessionStore.ofAccount(
            _identityOf(account),
          );
        }
        accounts.add(account);
      }
      _storedAccounts = accounts;

      await _cleanupDuplicateAccounts();
      // Older versions kept the ids in the preferences: move them out.
      if (hasPlainSessionIds) await _saveStoredAccountsWithRetry();

      notifyListeners();
    } catch (_) {
      // An unreadable list counts as empty; the active session is kept apart.
      _storedAccounts = [];
    }
  }

  /// Adds the current account to the saved ones when it is missing there.
  Future<void> _autoStoreCurrentSession() async {
    if (_currentSession == null) return;

    final currentExists = _storedAccounts.any(
      (account) =>
          account['userId'] == _currentSession!.userId.toString() &&
          account['serverUrl'] == _currentSession!.serverUrl &&
          account['database'] == _currentSession!.database,
    );

    if (!currentExists) {
      await storeAccount(_currentSession!, '');
    }
  }

  /// Keeps one saved entry per user, server and database.
  ///
  /// Of two duplicates, one holding a password wins over one without. Entries
  /// missing the user, server or database are dropped.
  Future<void> _cleanupDuplicateAccounts() async {
    final uniqueAccounts = <String, Map<String, dynamic>>{};

    for (final account in _storedAccounts) {
      final userId = account['userId']?.toString() ?? '';
      final serverUrl = account['serverUrl']?.toString() ?? '';
      final database = account['database']?.toString() ?? '';

      if (userId.isEmpty || serverUrl.isEmpty || database.isEmpty) {
        continue;
      }

      final key = '${userId}_${serverUrl}_$database';

      if (!uniqueAccounts.containsKey(key)) {
        uniqueAccounts[key] = account;
      } else {
        final existing = uniqueAccounts[key]!;
        final currentHasPassword =
            account['password']?.toString().isNotEmpty == true;
        final existingHasPassword =
            existing['password']?.toString().isNotEmpty == true;

        if (currentHasPassword && !existingHasPassword) {
          uniqueAccounts[key] = account;
        }
      }
    }

    final originalCount = _storedAccounts.length;
    _storedAccounts = uniqueAccounts.values.toList();

    if (_storedAccounts.length != originalCount) {
      await _saveStoredAccountsWithRetry();
    }
  }

  /// Saves [session]'s account for the switcher, with its name and avatar, and
  /// its [password] unless that is empty.
  ///
  /// An entry already saved for the same user, server and database is replaced.
  /// With [markAsCurrent], it becomes the one shown as active.
  Future<void> storeAccount(
    AppSessionData session,
    String password, {
    bool markAsCurrent = true,
  }) async {
    String? imageBase64;
    // Used when the read below fails.
    String userDisplayName =
        (session.userName.isNotEmpty && session.userName != 'false')
        ? session.userName
        : session.userLogin;

    try {
      // Built for this session: while an account is being added, the active
      // client can still belong to the previous one, and would return that
      // user's name and avatar.
      final client = OdooClient(
        session.serverUrl,
        sessionId: session.odooSession,
        httpClient: DeviceUserAgentClient(),
      );

      try {
        final userDetails = await client.callKw({
          'model': 'res.users',
          'method': 'read',
          'args': [
            [session.userId],
            ['name', 'image_1920'],
          ],
          'kwargs': {},
        });

        if (userDetails is List && userDetails.isNotEmpty) {
          final user = userDetails.first as Map;
          final n = user['name'];
          if (n != null && n != false) {
            userDisplayName = n.toString();
          }
          final img = odooBinaryToBase64(user['image_1920']);
          if (img.isNotEmpty) {
            imageBase64 = img;
          }
        }
      } finally {
        client.close();
      }
    } catch (_) {
      // Saved with the login as its name, and without a picture.
    }

    final accountData = {
      'id': session.userId.toString(),
      'name': userDisplayName,
      'email': session.userLogin,
      'url': session.serverUrl.trim(),
      'database': session.database,
      'username': session.userLogin,
      'isCurrent': markAsCurrent,
      'lastLogin': DateTime.now().toIso8601String(),
      'imageBase64': imageBase64?.isNotEmpty == true ? imageBase64 : null,

      'userId': session.userId.toString(),
      'userName': userDisplayName,
      'serverUrl': session.serverUrl,

      'sessionId': session.sessionId,
    };

    if (markAsCurrent) {
      for (var account in _storedAccounts) {
        account['isCurrent'] = false;
      }
    }

    final existingIndex = _storedAccounts.indexWhere(
      (account) =>
          account['id'] == accountData['id'] &&
          account['url'] == accountData['url'] &&
          account['database'] == accountData['database'],
    );

    if (existingIndex != -1) {
      _storedAccounts[existingIndex] = accountData;
    } else {
      _storedAccounts.insert(0, accountData);
    }

    await _saveStoredAccountsWithRetry();

    if (password.isNotEmpty) {
      await _storePassword(session, password);
    }

    notifyListeners();
  }

  /// Saves [password] for [session]'s account.
  Future<void> _storePassword(AppSessionData session, String password) async {
    try {
      await SecureStorageService.instance.storePassword(
        AppSessionData.passwordKey(
          serverUrl: session.serverUrl,
          database: session.database,
          userLogin: session.userLogin,
        ),
        password,
      );
    } catch (_) {
      // The account's session still works; it asks for the password after it.
    }
  }

  /// Names a saved account by its server, database and user, for secure
  /// storage.
  static String _identityOf(Map<String, dynamic> account) =>
      '${account['serverUrl'] ?? account['url']}|${account['database']}'
      '|${account['userId'] ?? account['id']}';

  static String _passwordKeyOf(Map<String, dynamic> account) =>
      AppSessionData.passwordKey(
        serverUrl: (account['serverUrl'] ?? account['url'])?.toString() ?? '',
        database: account['database']?.toString() ?? '',
        userLogin: (account['username'] ?? account['email'])?.toString() ?? '',
      );

  static List<String> _legacyPasswordKeysOf(Map<String, dynamic> account) =>
      AppSessionData.legacyPasswordKeys(
        userId: account['userId'] ?? account['id'],
        userLogin: account['username'] ?? account['email'],
        database: account['database'],
      );

  /// Whether another saved account could own the password under [key].
  bool _isLegacyKeyShared(String key, Map<String, dynamic> account) {
    final identity = _identityOf(account);
    return _storedAccounts.any(
      (other) =>
          _identityOf(other) != identity &&
          _legacyPasswordKeysOf(other).contains(key),
    );
  }

  /// Returns the saved password of the account in [accountData], or null.
  ///
  /// One stored by an older version is only used when no other saved account
  /// shares its key: it could belong to that one, and would be sent to the
  /// wrong server.
  Future<String?> retrievePassword(Map<String, dynamic> accountData) async {
    try {
      final storage = SecureStorageService.instance;
      final password = await storage.getPassword(_passwordKeyOf(accountData));
      if (password != null && password.isNotEmpty) return password;

      for (final key in _legacyPasswordKeysOf(accountData)) {
        if (_isLegacyKeyShared(key, accountData)) continue;
        final legacy = await storage.getPassword(key);
        if (legacy != null && legacy.isNotEmpty) return legacy;
      }
      return null;
    } catch (_) {
      // An unreadable password counts as none: the user can type it again.
      return null;
    }
  }

  /// Writes the saved accounts, trying up to three times. A final failure is
  /// ignored.
  ///
  /// Their session ids sign in without a password, so they go to secure
  /// storage and never into the preferences.
  Future<void> _saveStoredAccountsWithRetry() async {
    const maxRetries = 3;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        final prefs = await SharedPreferences.getInstance();

        for (final account in _storedAccounts) {
          final sessionId = account['sessionId']?.toString() ?? '';
          if (sessionId.isEmpty) continue;
          await SessionStore.saveForAccount(_identityOf(account), sessionId);
        }
        await prefs.setStringList('stored_accounts', [
          for (final account in _storedAccounts)
            jsonEncode({...account}..remove('sessionId')),
        ]);
        return;
      } catch (_) {
        // After the last attempt the list stays as it was last saved.
        if (attempt < maxRetries) {
          await Future.delayed(Duration(milliseconds: 100 * attempt));
        }
      }
    }
  }

  /// Removes the saved account at [accountIndex], with its password, session id
  /// and cached lists, and ends its server session.
  ///
  /// The server session is left alone when the account is the active one, as
  /// the user is still signed in with it.
  Future<void> removeStoredAccount(int accountIndex) async {
    if (accountIndex < 0 || accountIndex >= _storedAccounts.length) {
      return;
    }

    final accountData = _storedAccounts[accountIndex];

    _storedAccounts.removeAt(accountIndex);
    await _saveStoredAccountsWithRetry();
    notifyListeners();

    final current = _currentSession;
    if (current == null || !_isAccountOf(accountData, current)) {
      await _forgetAccount(accountData);
      unawaited(
        OdooSessionManager.endServerSession(
          url:
              (accountData['serverUrl'] ?? accountData['url'])?.toString() ??
              '',
          database: accountData['database']?.toString() ?? '',
          sessionId: accountData['sessionId']?.toString() ?? '',
        ),
      );
    }
  }

  /// Deletes what the device still keeps for a removed account.
  Future<void> _forgetAccount(Map<String, dynamic> account) async {
    final storage = SecureStorageService.instance;
    try {
      await SessionStore.clearForAccount(_identityOf(account));
      await storage.deletePassword(_passwordKeyOf(account));
      for (final key in _legacyPasswordKeysOf(account)) {
        if (!_isLegacyKeyShared(key, account)) {
          await storage.deletePassword(key);
        }
      }
      await ListCache.removeAccount(
        serverUrl: (account['serverUrl'] ?? account['url'])?.toString() ?? '',
        database: account['database']?.toString() ?? '',
        userId: account['userId'] ?? account['id'] ?? '',
      );
    } catch (_) {
      // The session is ended on the server, so what is left opens nothing.
    }
  }

  /// Saves [newSession] and makes it the current one. Returns false when that
  /// fails.
  Future<bool> updateSessionDirectly(AppSessionData newSession) async {
    try {
      _currentSession = newSession;

      await OdooSessionManager.updateSession(newSession);

      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Makes the account of [newSession] the active one.
  Future<bool> switchToAccount(AppSessionData newSession) async {
    return await updateSessionDirectly(newSession);
  }

  /// Deletes the saved accounts from the preferences and from memory.
  Future<void> _clearStoredAccountsData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('stored_accounts');
    } catch (_) {
      // The ids and passwords it names are deleted apart from it.
    }
    _storedAccounts = [];
  }

  /// Deletes everything in secure storage.
  Future<void> _clearPasswordCaches() async {
    try {
      await SecureStorageService.instance.clearAll();
    } catch (_) {
      // The sessions are ended on the server as well.
    }
  }

  /// Moves passwords found in the plain preferences to secure storage, once per
  /// install.
  Future<void> _migratePasswordsToSecureStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      if (prefs.getBool('passwords_migrated') == true) {
        return;
      }

      final secureStorage = SecureStorageService.instance;

      final allKeys = prefs.getKeys();
      for (final key in allKeys) {
        if (key.startsWith('password_')) {
          final password = prefs.getString(key);
          if (password != null && password.isNotEmpty) {
            await secureStorage.storePassword(key, password);
            await prefs.remove(key);
          }
        }
      }

      await prefs.setBool('passwords_migrated', true);
    } catch (_) {
      // Tried again at the next start.
    }
  }
}
