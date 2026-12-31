import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/inventory_access_service.dart';
import '../../../core/services/session_service.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/database_service.dart';
import '../../../core/services/default_database_service.dart';
import '../../../core/services/device_user_agent.dart';
import '../pages/login_layout.dart' show DatabaseExpiry;
import '../pages/totp_page.dart';
import '../services/odoo_server_database.dart';
import '../utils/server_url_failure.dart';

/// State and logic of the sign-in flow: server address, database choice and
/// credentials.
///
/// The server setup and credentials screens each use their own instance.
class LoginProvider with ChangeNotifier {
  GlobalKey<FormState> formKey = GlobalKey<FormState>();

  /// Whether the typed address was checked and a database is available on it.
  bool urlCheck = false;
  bool disableFields = false;
  String? database;
  String? errorMessage;

  /// Set by [login] when the credentials are valid but the server lacks the
  /// required Inventory module. The session of that attempt is already
  /// discarded.
  bool moduleMissing = false;

  /// Set by [login] when the credentials are valid but the user is a portal
  /// user. The session of that attempt is already discarded.
  bool accessDenied = false;

  /// Set by [login] when the credentials are valid but the database's Odoo
  /// subscription has expired. The session of that attempt is already
  /// discarded.
  bool databaseExpired = false;
  bool isLoading = false;
  bool isLoadingDatabases = false;
  List<String> dropdownItems = [];

  /// Note shown under the database field.
  String? dbInfoMessage;

  /// Whether the server hides its database list but picks its own database
  /// (`db_name` / `dbfilter`).
  ///
  /// There is nothing to choose or type then, and [login] learns the name
  /// through [signInOnServerDatabase].
  bool serverPicksDatabase = false;

  /// Whether the server hides its database list and the database is settled
  /// without the user.
  ///
  /// It is then the server's own ([serverPicksDatabase], or a detected name) or
  /// the one last signed into on it, and the server screen shows no database
  /// field.
  bool databaseSettled = false;
  OdooClient? client;
  bool obscurePassword = true;
  List<String> _previousUrls = [];

  /// Known server addresses to suggest, each with its scheme.
  List<String> get previousUrls => _previousUrls;

  /// Database last used on each server address.
  final Map<String, String> _serverDatabaseMap = {};
  bool _disposed = false;

  /// Counts the database lookups, so only the latest one is applied.
  int _lookupId = 0;
  String _selectedProtocol = 'https://';
  String get selectedProtocol => _selectedProtocol;
  bool _isInitialized = false;

  /// Whether the saved server history has finished loading.
  bool get isInitialized => _isInitialized;

  final TextEditingController urlController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  /// RPC client factory accepted for tests; the provider itself does not call
  /// it.
  final OdooClient Function(String)? clientFactory;
  final DatabaseService _databaseService;

  /// Finds a server's database when it will not list them.
  final Future<String?> Function(String baseUrl) _findDefaultDatabase;

  LoginProvider({
    this.clientFactory,
    DatabaseService? databaseService,
    Future<String?> Function(String baseUrl)? findDefaultDatabase,
  }) : _databaseService = databaseService ?? DatabaseService(),
       _findDefaultDatabase =
           findDefaultDatabase ?? DefaultDatabaseService.getDefaultDatabase {
    _loadSavedCredentials();
  }

  /// Returns the database last used on [fullUrl], or null.
  ///
  /// Also matches an entry saved with the other scheme, or without the trailing
  /// slash [fullUrl] has.
  String? _resolveSavedDatabaseForUrl(String fullUrl) {
    if (_serverDatabaseMap.containsKey(fullUrl)) {
      return _serverDatabaseMap[fullUrl];
    }

    String alt;
    if (fullUrl.startsWith('https://')) {
      alt = 'http://${fullUrl.substring(8)}';
    } else if (fullUrl.startsWith('http://')) {
      alt = 'https://${fullUrl.substring(7)}';
    } else {
      alt = 'https://$fullUrl';
      if (_serverDatabaseMap.containsKey(alt)) return _serverDatabaseMap[alt];
      alt = 'http://$fullUrl';
      if (_serverDatabaseMap.containsKey(alt)) return _serverDatabaseMap[alt];
      return null;
    }
    if (_serverDatabaseMap.containsKey(alt)) {
      return _serverDatabaseMap[alt];
    }

    String stripSlash(String u) =>
        u.endsWith('/') ? u.substring(0, u.length - 1) : u;
    final noSlash = stripSlash(fullUrl);
    if (_serverDatabaseMap.containsKey(noSlash)) {
      return _serverDatabaseMap[noSlash];
    }
    final altNoSlash = stripSlash(alt);
    if (_serverDatabaseMap.containsKey(altNoSlash)) {
      return _serverDatabaseMap[altNoSlash];
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    urlController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void togglePasswordVisibility() {
    obscurePassword = !obscurePassword;
    notifyListeners();
  }

  void setProtocol(String protocol) {
    _selectedProtocol = protocol;
    notifyListeners();
  }

  /// Sets the loading flag. Starting also locks the fields and clears the
  /// error.
  void setLoading(bool value) {
    isLoading = value;
    if (value) {
      disableFields = true;
      errorMessage = null;
    } else {
      disableFields = false;
    }
    _safeNotifyListeners();
  }

  /// Moves [fullUrl] to the top of the saved server history, which keeps 10
  /// addresses.
  Future<void> seedUrlToHistory(String fullUrl) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (fullUrl.isEmpty) return;
      List<String> urls = prefs.getStringList('previous_server_urls') ?? [];

      String u = fullUrl.endsWith('/')
          ? fullUrl.substring(0, fullUrl.length - 1)
          : fullUrl;

      urls.removeWhere((e) => e == u);
      urls.insert(0, u);
      if (urls.length > 10) {
        urls = urls.take(10).toList();
      }
      await prefs.setStringList('previous_server_urls', urls);
      _previousUrls = urls;
      _safeNotifyListeners();
    } catch (_) {}
  }

  /// Loads the known server addresses and the database last used on each one.
  Future<void> _loadSavedCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final historyUrls = prefs.getStringList('previous_server_urls') ?? [];

      final Set<String> orderedUnique = <String>{};

      String normalize(String url) {
        String u = url.trim();
        if (u.isEmpty) return u;

        if (!u.startsWith('http://') && !u.startsWith('https://')) {
          u = '$_selectedProtocol$u';
        }
        if (u.endsWith('/')) u = u.substring(0, u.length - 1);
        return u;
      }

      void addUrl(String? url) {
        if (url == null) return;
        final normalized = normalize(url);
        if (normalized.isEmpty) return;
        orderedUnique.add(normalized);
      }

      try {
        final lastFromPrefs = prefs.getString('lastServerUrl');

        if (lastFromPrefs != null && lastFromPrefs.isNotEmpty) {
          addUrl(lastFromPrefs);
        } else {
          final lastViaMgr = await OdooSessionManager.getLastServerUrl();
          addUrl(lastViaMgr);
        }
      } catch (_) {}

      try {
        final current = await OdooSessionManager.getCurrentSession();
        addUrl(current?.serverUrl);
      } catch (_) {}

      try {
        final accounts = SessionService.instance.storedAccounts;
        for (final acc in accounts) {
          addUrl(acc['url']?.toString());
          addUrl(acc['serverUrl']?.toString());
        }
      } catch (_) {}

      for (final u in historyUrls) {
        addUrl(u);
      }

      _previousUrls = orderedUnique.toList();

      try {
        final rawMap = prefs.getString('server_db_map');
        if (rawMap != null && rawMap.isNotEmpty) {
          final Map<String, dynamic> decoded = Map<String, dynamic>.from(
            jsonDecode(rawMap),
          );
          decoded.forEach((k, v) {
            if (v is String && v.isNotEmpty) {
              _serverDatabaseMap[k] = v;
            }
          });
        }
      } catch (_) {}

      try {
        final mappingKeys = prefs.getKeys().where(
          (key) => key.startsWith('server_db_'),
        );
        for (final key in mappingKeys) {
          final serverUrl = key.substring(10);
          final dbName = prefs.getString(key);
          if (dbName != null) {
            _serverDatabaseMap[serverUrl] = dbName;
          }
        }
      } catch (_) {}

      final lastServer = prefs.getString('lastServerUrl');
      final lastDb = prefs.getString('lastDatabase');
      if ((lastServer != null && lastServer.isNotEmpty) &&
          (lastDb != null && lastDb.isNotEmpty)) {
        _serverDatabaseMap[lastServer] = lastDb;
      }

      _isInitialized = true;
      _safeNotifyListeners();
    } catch (e) {
      _isInitialized = true;
      _safeNotifyListeners();
    }
  }

  /// Saves the server address and its database, never the login or password.
  Future<void> _saveCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fullUrl = getFullUrl();

      List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
      if (fullUrl.isNotEmpty && !urls.contains(fullUrl)) {
        urls.insert(0, fullUrl);
        if (urls.length > 10) {
          urls = urls.take(10).toList();
        }
        await prefs.setStringList('previous_server_urls', urls);
        _previousUrls = urls;
      }

      if (fullUrl.isNotEmpty && database != null && database!.isNotEmpty) {
        await prefs.setString('server_db_$fullUrl', database!);
        _serverDatabaseMap[fullUrl] = database!;

        try {
          final existing = prefs.getString('server_db_map');
          final Map<String, dynamic> map =
              existing != null && existing.isNotEmpty
              ? Map<String, dynamic>.from(jsonDecode(existing))
              : <String, dynamic>{};
          map[fullUrl] = database!;
          await prefs.setString('server_db_map', jsonEncode(map));
        } catch (_) {}
      }
    } catch (_) {
      // Only a convenience: the user can type the server again.
    }
  }

  /// Returns [url] with a scheme and without a trailing slash.
  String _normalizeUrl(String url) {
    String normalizedUrl = url.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = '$_selectedProtocol$normalizedUrl';
    }
    if (normalizedUrl.endsWith('/')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
    }
    return normalizedUrl;
  }

  /// Returns the typed address with its scheme, or an empty string.
  String getFullUrl() {
    final url = urlController.text.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    return '$_selectedProtocol$url';
  }

  /// Returns the scheme of [fullUrl], or the selected one when it has none.
  String extractProtocol(String fullUrl) {
    if (fullUrl.startsWith('https://')) return 'https://';
    if (fullUrl.startsWith('http://')) return 'http://';
    return _selectedProtocol;
  }

  /// Returns [fullUrl] without its scheme.
  String extractDomain(String fullUrl) {
    if (fullUrl.startsWith('https://')) return fullUrl.substring(8);
    if (fullUrl.startsWith('http://')) return fullUrl.substring(7);
    return fullUrl;
  }

  /// Splits [fullUrl] into the protocol selector and the address field.
  void setUrlFromFullUrl(String fullUrl) {
    final protocol = extractProtocol(fullUrl);
    final domain = extractDomain(fullUrl);
    _selectedProtocol = protocol;
    urlController.text = domain;
  }

  void clearForm() {
    urlController.clear();
    emailController.clear();
    passwordController.clear();
    database = null;
    dropdownItems.clear();
    serverPicksDatabase = false;
    databaseSettled = false;
    urlCheck = false;
    errorMessage = null;
    isLoading = false;
    isLoadingDatabases = false;
    disableFields = false;
    notifyListeners();
  }

  /// Fetches the databases of the typed server and selects one.
  ///
  /// The database saved for this server comes first, then the previous
  /// selection, then the one last signed into. The first in the list is used
  /// only when nothing is selected yet. A server that lists none falls back to
  /// its default database, the one it picks itself, or the one last used from
  /// this device.
  Future<void> fetchDatabaseList() async {
    if (urlController.text.trim().isEmpty) {
      _resetDatabaseState();
      errorMessage = 'Please enter a server URL first.';
      _safeNotifyListeners();
      return;
    }

    if (!isValidUrl(urlController.text.trim())) {
      _resetDatabaseState();
      errorMessage = 'Please enter a valid server URL.';
      _safeNotifyListeners();
      return;
    }

    // A newer lookup, for a changed address, makes this one's answer stale.
    final lookup = ++_lookupId;
    bool isStale() => _disposed || lookup != _lookupId;

    final String? previousSelection = database;
    // The database of the server before must not stay selected for this one.
    database = null;

    isLoadingDatabases = true;
    urlCheck = false;
    errorMessage = null;
    dbInfoMessage = null;
    serverPicksDatabase = false;
    databaseSettled = false;

    dropdownItems.clear();
    _safeNotifyListeners();

    try {
      final baseUrl = _normalizeUrl(urlController.text);

      final response = await Future.any([
        _databaseService.fetchDatabaseList(baseUrl),
        Future.delayed(const Duration(seconds: 15)).then(
          (_) => throw TimeoutException(
            'Request timed out',
            const Duration(seconds: 15),
          ),
        ),
      ]);

      if (isStale()) return;
      final dbList = response;
      if (dbList.isEmpty) {
        final defaultDb = await _defaultDatabaseOf(baseUrl);
        if (isStale()) return;
        if (defaultDb != null && defaultDb.isNotEmpty) {
          _useDetectedDatabase(defaultDb);
        } else if (!await _serverPicksDatabase(baseUrl) &&
            !await _useRememberedDatabase(baseUrl)) {
          if (isStale()) return;
          errorMessage =
              'This server does not expose the database list and no default database could be detected.';
          urlCheck = false;
        }
      } else {
        final uniqueDbList = dbList.toSet().toList();
        uniqueDbList.sort((a, b) => a.toString().compareTo(b.toString()));
        dropdownItems = uniqueDbList.map((e) => e.toString()).toList();
        urlCheck = true;

        try {
          final prefs = await SharedPreferences.getInstance();
          final fullUrl = getFullUrl();
          if (fullUrl.isNotEmpty) {
            List<String> urls =
                prefs.getStringList('previous_server_urls') ?? [];
            if (!urls.contains(fullUrl)) {
              urls.insert(0, fullUrl);
              if (urls.length > 10) {
                urls = urls.take(10).toList();
              }
              await prefs.setStringList('previous_server_urls', urls);
              _previousUrls = urls;
            }
          }
        } catch (_) {}

        final fullUrl = getFullUrl();
        final savedDatabase = _resolveSavedDatabaseForUrl(fullUrl);

        if (savedDatabase != null && dropdownItems.contains(savedDatabase)) {
          database = savedDatabase;
        } else if (previousSelection != null &&
            dropdownItems.contains(previousSelection)) {
          database = previousSelection;
        } else {
          try {
            final lastUrl = await OdooSessionManager.getLastServerUrl();
            final lastDb = await OdooSessionManager.getLastDatabase();

            String normalize(String u) {
              String x = u.trim();
              if (x.endsWith('/')) x = x.substring(0, x.length - 1);
              return x;
            }

            bool urlsMatch(String? a, String? b) {
              if (a == null || b == null) return false;
              final A = normalize(a);
              final B = normalize(b);

              String stripProto(String s) =>
                  s.replaceFirst(RegExp('^https?://'), '');
              return stripProto(A) == stripProto(B);
            }

            if (lastUrl != null &&
                lastDb != null &&
                dropdownItems.contains(lastDb) &&
                urlsMatch(lastUrl, fullUrl)) {
              database = lastDb;
            }
          } catch (_) {}

          if (database == null && uniqueDbList.isNotEmpty) {
            database = uniqueDbList.first.toString();
          }
        }
      }
    } on DatabaseListAccessDenied {
      if (isStale()) return;
      // The server answered but keeps its list private (`list_db = False`).
      _resetDatabaseState();
      final baseUrl = _normalizeUrl(urlController.text);
      final defaultDb = await _defaultDatabaseOf(baseUrl);
      if (isStale()) return;
      if (defaultDb != null && defaultDb.isNotEmpty) {
        _useDetectedDatabase(defaultDb);
      } else if (!await _serverPicksDatabase(baseUrl) &&
          !await _useRememberedDatabase(baseUrl)) {
        if (isStale()) return;
        // Odoo's own words for a hidden list with no database it picks.
        errorMessage =
            'The database manager has been disabled by the administrator';
        urlCheck = false;
      }
    } catch (e) {
      if (isStale()) return;
      // A server that answers without JSON (a proxy blocking `/web/database/*`)
      // may still pick its own database, or have one remembered.
      final baseUrl = _normalizeUrl(urlController.text);
      if (_isNonJsonAnswer(e) &&
          (await _serverPicksDatabase(baseUrl) ||
              await _useRememberedDatabase(baseUrl))) {
        return;
      }
      if (isStale()) return;
      errorMessage = serverUrlErrorMessage(e, scheme: _selectedProtocol);
      _resetDatabaseState();
    } finally {
      if (!isStale()) {
        isLoadingDatabases = false;
        _safeNotifyListeners();
      }
    }
  }

  /// The database [_findDefaultDatabase] finds, or null when it takes too long.
  Future<String?> _defaultDatabaseOf(String baseUrl) => _findDefaultDatabase(
    baseUrl,
  ).timeout(const Duration(seconds: 30), onTimeout: () => null);

  void _resetDatabaseState() {
    database = null;
    urlCheck = false;
    dropdownItems.clear();
    serverPicksDatabase = false;
    databaseSettled = false;
  }

  /// Whether [error] means the server answered with something other than
  /// JSON, rather than not answering at all.
  static bool _isNonJsonAnswer(Object error) {
    final message = error.toString().toLowerCase();
    return error is FormatException ||
        message.contains('formatexception') ||
        message.contains('<html') ||
        message.contains('<!doctype');
  }

  /// Switches to [serverPicksDatabase] when the server, whose list is hidden or
  /// empty, picks its own database. Returns whether it does; a changed address
  /// is left to the lookup for the new one.
  Future<bool> _serverPicksDatabase(String baseUrl) async {
    // Checked over the same strict TLS the sign-in itself uses, so this mode
    // is only offered where that sign-in can go through.
    final client = DeviceUserAgentClient();
    try {
      if (!await OdooServerDatabase.serverPicksDatabase(
        baseUrl,
        client: client,
      )) {
        return false;
      }
    } finally {
      client.close();
    }
    if (_disposed || _normalizeUrl(urlController.text) != baseUrl) return true;
    _resetDatabaseState();
    serverPicksDatabase = true;
    databaseSettled = true;
    urlCheck = true;
    errorMessage = null;
    dbInfoMessage = null;
    return true;
  }

  /// Settles on the database last signed into on [baseUrl]'s server, as a
  /// browser falls back to the one in its session cookie. Only for a server
  /// that hides its list and picks no database itself. Returns whether there
  /// was one; a changed address is left to the lookup for the new one.
  Future<bool> _useRememberedDatabase(String baseUrl) async {
    final remembered = await OdooServerDatabase.rememberedDatabase(baseUrl);
    if (remembered == null) return false;
    if (_disposed || _normalizeUrl(urlController.text) != baseUrl) return true;
    _useDetectedDatabase(remembered);
    return true;
  }

  /// Signs in through Odoo's login form on the database a [serverPicksDatabase]
  /// server picks.
  ///
  /// Returns that session with the database's name. The session is the sign-in
  /// itself, so do not sign in again by name. See
  /// [OdooServerDatabase.signInOnServerDatabase] for what it throws.
  Future<ServerDatabaseSession> signInOnServerDatabase({
    required String serverUrl,
    required String login,
    required String password,
  }) async {
    final client = DeviceUserAgentClient();
    try {
      return await OdooServerDatabase.signInOnServerDatabase(
        serverUrl: serverUrl,
        login: login,
        password: password,
        client: client,
      );
    } finally {
      client.close();
    }
  }

  /// Selects [db] as the only choice and marks the database as settled.
  void _useDetectedDatabase(String db) {
    dropdownItems = [db];
    database = db;
    urlCheck = true;
    errorMessage = null;
    databaseSettled = true;
    dbInfoMessage = null;
  }

  /// Turns an Odoo error into a message for the user, by matching its text.
  String _formatOdooError(OdooException e) {
    final message = e.message.toLowerCase();
    if (message.contains('404') || message.contains('not found')) {
      return 'Server not found. Please verify your server URL is correct and the server is running.';
    } else if (message.contains('403') || message.contains('forbidden')) {
      return 'Access denied. The server may not allow database listing or requires authentication.';
    } else if (message.contains('500') ||
        message.contains('internal server error')) {
      return 'Server error occurred. Please contact your system administrator or try again later.';
    } else if (message.contains('timeout') || message.contains('timed out')) {
      return 'Connection timed out. Please check your internet connection and try again.';
    } else if (message.contains('ssl') || message.contains('certificate')) {
      return 'The server\'s security certificate is not trusted. Ask your administrator to install a valid certificate.';
    } else if (message.contains('connection refused') ||
        message.contains('refused')) {
      return 'Connection refused. Please verify the server URL and port number are correct.';
    } else {
      return 'Unable to connect to server. Please check your server URL and internet connection.';
    }
  }

  void setDatabase(String? value) {
    database = value;
    notifyListeners();
  }

  /// Signs in with the typed credentials and returns whether the app may be
  /// opened.
  ///
  /// The account is saved only after the expiry, module and portal checks pass;
  /// [databaseExpired], [moduleMissing] or [accessDenied] is set when one of
  /// them refuses it. An account with two-factor authentication continues on
  /// [TotpPage], and this returns false.
  Future<bool> login(BuildContext context) async {
    if (!(formKey.currentState?.validate() ?? false)) {
      return false;
    }
    if (!serverPicksDatabase && (database == null || database!.isEmpty)) {
      errorMessage = 'Please select a database first.';
      _safeNotifyListeners();
      return false;
    }

    isLoading = true;
    errorMessage = null;
    moduleMissing = false;
    accessDenied = false;
    databaseExpired = false;
    disableFields = true;
    _safeNotifyListeners();

    try {
      final serverUrl = _normalizeUrl(urlController.text);
      final userLogin = emailController.text.trim();
      // Not trimmed: spaces are part of a password in Odoo.
      final password = passwordController.text;

      if (serverUrl.isEmpty || userLogin.isEmpty || password.isEmpty) {
        throw Exception('Please fill in all required fields.');
      }

      // Restored if this attempt fails. Not null when a stored account signs in
      // again, where a refusal must not sign out the account in use.
      final previous = await OdooSessionManager.getCurrentSession();

      // A server that hides its database list names the database it picks only
      // to a signed-in user, so the login form's session is the sign-in.
      String? formSessionId;
      if (serverPicksDatabase && (database == null || database!.isEmpty)) {
        try {
          final signedIn = await signInOnServerDatabase(
            serverUrl: serverUrl,
            login: userLogin,
            password: password,
          );
          database = signedIn.database;
          formSessionId = signedIn.sessionId;
        } on ServerDatabaseTwoFactorRequired {
          // The two-factor screen signs in through the login form itself,
          // which needs no database name, and reads the name back after.
          if (context.mounted) {
            await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => TotpPage(
                  protocol: selectedProtocol,
                  serverUrl: serverUrl,
                  database: '',
                  username: userLogin,
                  password: password,
                ),
              ),
            );
          }
          return false;
        }
      }

      // Nothing is written to the device until every check below passes.
      OdooSessionManager.beginProvisionalSession();

      final bool loginSuccess;
      try {
        loginSuccess = await OdooSessionManager.loginAndSaveSession(
          serverUrl: serverUrl,
          database: database!,
          userLogin: userLogin,
          password: password,
          sessionId: formSessionId,
        );
      } catch (_) {
        await OdooSessionManager.discardProvisionalSession(previous);
        rethrow;
      }

      if (!loginSuccess) {
        await OdooSessionManager.discardProvisionalSession(previous);
      }

      if (loginSuccess) {
        // Checked first: nothing on an expired database is usable.
        if (await DatabaseExpiry.isCurrentSessionExpired()) {
          await OdooSessionManager.discardProvisionalSession(previous);
          databaseExpired = true;
          return false;
        }

        // Module before portal: a missing module must not be blamed on the
        // user's access rights.
        final accessService = InventoryAccessService();

        final inventoryInstalled = await accessService
            .isInventoryModuleInstalled();
        if (!inventoryInstalled) {
          await OdooSessionManager.discardProvisionalSession(previous);
          moduleMissing = true;
          errorMessage = InventoryAccessService.moduleMissingMessage;
          return false;
        }

        final isPortal = await accessService.isPortalUser();
        if (isPortal) {
          await OdooSessionManager.discardProvisionalSession(previous);
          accessDenied = true;
          errorMessage = InventoryAccessService.portalUserMessage;
          return false;
        }

        // Going back while the checks ran cancels the sign-in.
        if (_disposed) {
          await OdooSessionManager.discardProvisionalSession(previous);
          return false;
        }

        await OdooSessionManager.commitProvisionalSession();

        await _saveCredentials();
        await _setAuthenticationTimestamp();

        try {
          final sessionService = SessionService.instance;
          final currentSession = await OdooSessionManager.getCurrentSession();

          if (currentSession != null) {
            await sessionService.storeAccount(currentSession, password);
          }
        } catch (_) {
          // The user is signed in; only the account switcher misses the entry.
        }

        return true;
      } else {
        errorMessage = 'Login failed. Please check your credentials.';
        return false;
      }
    } on ServerDatabaseSignInException catch (e) {
      errorMessage = e.message;
      return false;
    } on SocketException catch (e) {
      if (e.toString().contains('Network is unreachable')) {
        errorMessage =
            'No internet connection. Please check your network settings.';
      } else if (e.toString().contains('Connection refused')) {
        errorMessage =
            'Server is not responding. Please verify the server URL is correct.';
      } else {
        errorMessage =
            'Network error occurred. Please check your internet connection and server URL.';
      }
      return false;
    } on TimeoutException {
      errorMessage =
          'Connection timed out. The server may be slow or unreachable. Please try again.';
      return false;
    } on OdooException catch (e) {
      final message = e.message.toLowerCase();

      if (message.contains('two factor') ||
          message.contains('two-factor') ||
          message.contains('2fa') ||
          message.contains('totp') ||
          message.contains('token_expired')) {
        if (context.mounted) {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => TotpPage(
                protocol: selectedProtocol,
                serverUrl: _normalizeUrl(urlController.text),
                database: database!,
                username: emailController.text.trim(),
                password: passwordController.text,
              ),
            ),
          );
        }
        return false;
      }

      if (message.contains('invalid login') ||
          message.contains('access denied')) {
        errorMessage =
            'Incorrect email or password. Please check your login credentials.';
      } else if (message.contains('database')) {
        errorMessage =
            'Database access failed. Please verify the selected database is correct.';
      } else {
        errorMessage = _formatOdooError(e);
      }
      return false;
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('two factor') ||
          errorStr.contains('two-factor') ||
          errorStr.contains('2fa') ||
          errorStr.contains('totp') ||
          errorStr.contains('token_expired') ||
          (errorStr.contains('null') && errorStr.contains('subtype'))) {
        if (context.mounted) {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => TotpPage(
                protocol: selectedProtocol,
                serverUrl: _normalizeUrl(urlController.text),
                database: database!,
                username: emailController.text.trim(),
                password: passwordController.text,
              ),
            ),
          );
        }
        return false;
      }

      errorMessage = _formatError(e);
      return false;
    } finally {
      isLoading = false;
      disableFields = false;
      _safeNotifyListeners();
    }
  }

  Future<void> _setAuthenticationTimestamp() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentTime = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt('lastSuccessfulAuth', currentTime);
    } catch (_) {}
  }

  /// Whether [url] parses to an address with a host, adding the selected scheme
  /// when it has none.
  bool isValidUrl(String url) {
    try {
      String urlToValidate = url.trim();
      if (urlToValidate.isEmpty) return false;

      final urlRegExp = RegExp(
        r'^(https?:\/\/)?'
        r'(([a-z\d]([a-z\d-]*[a-z\d])*)\.)+[a-z]{2,}|'
        r'((\d{1,3}\.){3}\d{1,3})'
        r'(\:\d+)?(\/[-a-z\d%_.~+]*)*'
        r'(\?[;&a-z\d%_.~+=-]*)?'
        r'(\#[-a-z\d_]*)?$',
        caseSensitive: false,
      );

      if (!urlRegExp.hasMatch(urlToValidate)) {
        if (urlToValidate.contains(' ') || urlToValidate.contains('!!')) {
          return false;
        }
      }

      if (!urlToValidate.startsWith('http://') &&
          !urlToValidate.startsWith('https://')) {
        urlToValidate = '$_selectedProtocol$urlToValidate';
      }
      final uri = Uri.parse(urlToValidate);
      return uri.hasScheme && uri.host.isNotEmpty && !uri.host.contains(' ');
    } catch (e) {
      return false;
    }
  }

  /// Whether every field is filled and nothing is loading.
  bool get isFormReady {
    return urlController.text.trim().isNotEmpty &&
        emailController.text.trim().isNotEmpty &&
        passwordController.text.trim().isNotEmpty &&
        (serverPicksDatabase || (database != null && database!.isNotEmpty)) &&
        !isLoading &&
        !isLoadingDatabases;
  }

  String _formatError(dynamic e) {
    if (e is OdooException) {
      return _formatOdooError(e);
    }

    if (e is TlsException) {
      return serverUrlErrorMessage(e, scheme: _selectedProtocol);
    }
    if (e is NoInternetException || e is ServerUnreachableException) {
      return OdooErrorMapper.toUserMessage(e);
    }

    final message = e.toString().toLowerCase();
    if (message.contains('socketexception') || message.contains('network')) {
      return 'Network error. Please check your connection.';
    }
    return 'Login failed. Please check your credentials and server settings.';
  }
}
