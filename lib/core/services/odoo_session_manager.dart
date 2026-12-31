import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../../features/login/services/odoo_server_database.dart';
import '../models/appsession.dart';
import 'secure_storage_service.dart';
import 'connectivity_service.dart';
import 'device_user_agent.dart';
import 'session_store.dart';

/// Thrown when the server no longer accepts the active session.
///
/// The session was logged out in Odoo (Preferences → Devices), the password
/// changed, or `db_name` moved the server to another database. Extends
/// [OdooSessionExpiredException], so code that handles an expired session
/// handles this one too.
class SessionEndedException extends OdooSessionExpiredException {
  SessionEndedException() : super(userMessage);

  /// The text shown to the user.
  static const String userMessage =
      'Your session has expired. Please sign in again.';

  @override
  String toString() => userMessage;
}

/// Owns the active Odoo session and the RPC client that goes with it.
///
/// App requests go through [callWithSession] or its wrappers
/// ([callKwWithCompany], [safeCallKwWithoutCompany], [safeCallRPC]). They
/// notice a session the server has ended and drop answers that arrive after the
/// account has changed.
class OdooSessionManager {
  /// The cached client. Null makes the next call build one from the session.
  static OdooClient? _client;

  /// The session requests run as. It may be a provisional one; see
  /// [beginProvisionalSession].
  static AppSessionData? _cachedSession;

  /// When [_client] was last set. It is reused for
  /// [_sessionCacheValidDuration].
  static DateTime? _lastAuthTime;

  /// True while the active session is provisional.
  ///
  /// Signing in, building a client and session id rotation then write nothing
  /// to the device: no session, password or last-used server. Every RPC runs
  /// through [getClientEnsured], which saves the current session, so without
  /// this the checks made on a candidate account would store it before it is
  /// accepted.
  ///
  /// Set by [beginProvisionalSession], cleared by [commitProvisionalSession] or
  /// [discardProvisionalSession].
  static bool _suspendPersistence = false;

  /// `serverUrl|database|userId` of the account the app's screens are showing.
  ///
  /// Unlike [_cachedSession] it does not move during a provisional attempt, so
  /// a refused switch never counts as an account change.
  static String? _committedAccountKey;

  /// The account key of [s], or null without a session.
  static String? _accountKeyOf(AppSessionData? s) =>
      s == null ? null : '${s.serverUrl}|${s.database}|${s.userId}';

  /// Records the committed account and reports [session] to the listener.
  ///
  /// Every committed session change must go through here, or [callWithSession]
  /// cannot tell that the account has changed.
  static void _notifySessionUpdated(AppSessionData session) {
    _committedAccountKey = _accountKeyOf(session);
    _onSessionUpdated?.call(session);
  }

  /// The last write of the session. They run one after another, so a slow save
  /// can neither overwrite a newer session nor bring back one that was signed
  /// out while it ran.
  static Future<void> _lastWrite = Future<void>.value();

  static Future<void> _writeInOrder(Future<void> Function() write) {
    final result = _lastWrite.then((_) => write());
    _lastWrite = result.catchError((Object _) {});
    return result;
  }

  /// Saves the active session, unless it is provisional.
  static Future<void> _persistSession() => _writeInOrder(() async {
    if (_suspendPersistence) return;
    await _cachedSession?.saveToPrefs();
  });

  /// The JSON-RPC error code of a session Odoo no longer has.
  static const int _sessionExpiredCode = 100;

  static const int _maxRetries = 3;
  static const Duration _baseDelay = Duration(milliseconds: 500);
  static const Duration _sessionCacheValidDuration = Duration(minutes: 5);

  static Function(AppSessionData)? _onSessionUpdated;
  static Function()? _onSessionCleared;

  @visibleForTesting
  static void setClientForTesting(OdooClient? client) {
    _client = client;
    _lastAuthTime = DateTime.now();
  }

  @visibleForTesting
  static void setSessionForTesting(AppSessionData? session) {
    _cachedSession = session;
    _lastAuthTime = DateTime.now();
  }

  @visibleForTesting
  static void resetForTesting() {
    _client = null;
    _cachedSession = null;
    _lastAuthTime = null;
    _onSessionUpdated = null;
    _onSessionCleared = null;
    _authenticateMock = null;
    onSessionEnded = null;
    _quietDepth = 0;
    _checks.clear();
    _ending = null;
  }

  /// Replaces the sign-in request of [loginAndSaveSession] in tests.
  static Future<AppSessionData?> Function({
    required String serverUrl,
    required String database,
    required String username,
    required String password,
  })?
  _authenticateMock;

  @visibleForTesting
  static void setAuthenticateForTesting(
    Future<AppSessionData?> Function({
      required String serverUrl,
      required String database,
      required String username,
      required String password,
    })?
    mock,
  ) {
    _authenticateMock = mock;
  }

  /// Registers the callbacks that follow committed session changes and logout.
  static void setSessionCallbacks({
    Function(AppSessionData)? onSessionUpdated,
    Function()? onSessionCleared,
  }) {
    _onSessionUpdated = onSessionUpdated;
    _onSessionCleared = onSessionCleared;
  }

  /// Whether [e] is a network failure worth another attempt.
  static bool _isRetryableError(Object e) {
    if (e is SocketException) return true;
    if (e is TimeoutException) return true;
    if (e is http.ClientException) return true;

    final errorStr = e.toString().toLowerCase();
    return errorStr.contains('connection reset') ||
        errorStr.contains('timed out') ||
        errorStr.contains('connection refused');
  }

  /// Makes [companyId] the active company of the saved session.
  ///
  /// [companyId] is added to the allowed companies without checking the user's
  /// access to it. Returns false when there is no session, the id is not
  /// positive, or the server cannot be reached.
  static Future<bool> restoreSession({required int companyId}) async {
    if (companyId <= 0) return false;

    final saved = await getCurrentSession();
    if (saved == null) return false;

    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(saved.serverUrl);

      final OdooClient client = OdooClient(
        saved.serverUrl,
        sessionId: saved.odooSession,
        httpClient: DeviceUserAgentClient(),
      );

      List<int> allowed = [...saved.allowedCompanyIds];

      if (allowed.isEmpty && saved.userId != 0) {
        try {
          final userCompanies = await _fetchUserCompanies(client, saved.userId);
          final loadedAllowed =
              (userCompanies['company_ids'] as List<int>? ?? []);
          if (loadedAllowed.isNotEmpty) allowed = loadedAllowed;
        } catch (_) {
          // The chosen company alone is enough to work with.
        }
      }

      if (!allowed.contains(companyId)) {
        allowed.add(companyId);
      }

      final refreshed = saved.copyWith(
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
        selectedCompanyId: companyId,
        allowedCompanyIds: <int>{...allowed}.toList(),
      );

      _client = client;
      _cachedSession = refreshed;
      _lastAuthTime = DateTime.now();
      await _persistSession();
      ConnectivityService.instance.setCurrentServerUrl(refreshed.serverUrl);
      _notifySessionUpdated(refreshed);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether [e] looks like a refused or expired session.
  ///
  /// "Server error" and "500" must not be matched: `odoo_rpc` reports every
  /// business error (UserError, ValidationError, ...) as "Odoo Server Error".
  ///
  /// HTML is matched because Odoo can answer an expired session with its login
  /// page, which the client then fails to decode as JSON.
  static bool _isAuthError(Object e) {
    // JSON-RPC error code 100, Odoo's own verdict.
    if (e is OdooSessionExpiredException) return true;

    final errorStr = e.toString().toLowerCase();
    return errorStr.contains('401') ||
        errorStr.contains('unauthorized') ||
        errorStr.contains('access denied') ||
        errorStr.contains('invalid session') ||
        errorStr.contains('session expired') ||
        errorStr.contains('authentication') ||
        errorStr.contains('forbidden') ||
        errorStr.contains('403') ||
        (errorStr.contains('odooexception') &&
            (errorStr.contains('session_expired') ||
                errorStr.contains('token_expired'))) ||
        errorStr.contains('<!doctype html') ||
        errorStr.contains('<html');
  }

  /// Returns the active session, restoring the saved one on first use.
  ///
  /// Restoring a session that has not expired moves its local expiry 24 hours
  /// ahead. Returns null when no one is signed in or nothing can be restored.
  static Future<AppSessionData?> getCurrentSession() async {
    if (_cachedSession != null) return _cachedSession;

    try {
      var saved = await AppSessionData.fromPrefs();
      if (saved == null) return null;

      if (!saved.isExpired) {
        final extendedExpiry = DateTime.now().add(const Duration(hours: 24));
        saved = saved.copyWith(expiresAt: extendedExpiry);
      }

      // Another caller may have restored or changed the session meanwhile.
      final active = _cachedSession;
      if (active != null) return active;

      _client = OdooClient(
        saved.serverUrl,
        sessionId: saved.odooSession,
        httpClient: DeviceUserAgentClient(),
      );
      _cachedSession = saved;
      _committedAccountKey = _accountKeyOf(saved);
      _lastAuthTime = DateTime.now();
      ConnectivityService.instance.setCurrentServerUrl(saved.serverUrl);
      await _persistSession();

      return _cachedSession;
    } catch (e) {
      return null;
    }
  }

  /// Whether an account is signed in on this device.
  ///
  /// Only reads the stored flag. To ask the server, use [verifySession].
  static Future<bool> isSessionValid() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('isLoggedIn') ?? false;
  }

  /// Signs in and makes the account the active one.
  ///
  /// With a [sessionId], that existing session is checked with the server and
  /// taken over instead of signing in with [password]. Transient network errors
  /// are retried up to [_maxRetries] times. Nothing is saved while the session
  /// is provisional; see [beginProvisionalSession].
  ///
  /// Returns false when the server refuses the account or the attempt fails.
  /// Throws for missing parameters, an unreachable server, a two-factor account
  /// and an HTML answer.
  static Future<bool> loginAndSaveSession({
    required String serverUrl,
    required String database,
    required String userLogin,
    required String password,
    String? sessionId,
    String? serverVersion,
    bool autoLoadCompanies = true,
  }) async {
    if (serverUrl.isEmpty || database.isEmpty || userLogin.isEmpty) {
      throw Exception('Invalid login parameters');
    }

    if (_authenticateMock != null) {
      final session = await _authenticateMock!(
        serverUrl: serverUrl,
        database: database,
        username: userLogin,
        password: password,
      );
      if (session != null) {
        _cachedSession = session;
        _lastAuthTime = DateTime.now();
        await session.saveToPrefs();
        ConnectivityService.instance.setCurrentServerUrl(session.serverUrl);
        _notifySessionUpdated(session);
        return true;
      }
      return false;
    }

    String normalizedUrl = serverUrl.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = 'https://$normalizedUrl';
    }

    await ConnectivityService.instance.ensureInternetOrThrow();
    await ConnectivityService.instance.ensureServerReachable(normalizedUrl);

    OdooClient client = OdooClient(
      normalizedUrl,
      httpClient: DeviceUserAgentClient(),
    );

    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        OdooSession odooSession;
        if (sessionId != null && sessionId.isNotEmpty) {
          final initialSession = OdooSession(
            id: sessionId,
            dbName: database,
            userId: 0,
            partnerId: 0,
            companyId: 1,
            allowedCompanies: [],
            userLogin: userLogin,
            userName: '',
            userLang: 'en_US',
            userTz: 'UTC',
            isSystem: false,
            serverVersion: serverVersion ?? '',
          );

          client = OdooClient(
            normalizedUrl,
            sessionId: initialSession,
            httpClient: DeviceUserAgentClient(),
          );

          final sessionInfo = await client.callRPC(
            '/web/session/get_session_info',
            'call',
            {},
          );

          if (sessionInfo == null ||
              sessionInfo['uid'] == null ||
              sessionInfo['uid'] == false) {
            return false;
          }

          odooSession = OdooSession(
            id: sessionId,
            dbName: database,
            userId: sessionInfo['uid'] as int,
            partnerId: sessionInfo['partner_id'] is int
                ? sessionInfo['partner_id']
                : 0,
            userLogin: sessionInfo['username']?.toString() ?? userLogin,
            userName: sessionInfo['name']?.toString() ?? '',
            userLang:
                sessionInfo['user_context']?['lang']?.toString() ?? 'en_US',
            userTz: sessionInfo['user_context']?['tz']?.toString() ?? 'UTC',
            isSystem: sessionInfo['is_system'] == true,
            serverVersion: sessionInfo['server_version']?.toString() ?? '',
            companyId: sessionInfo['company_id'] is int
                ? sessionInfo['company_id']
                : 0,
            allowedCompanies: [],
          );

          client = OdooClient(
            normalizedUrl,
            sessionId: odooSession,
            httpClient: DeviceUserAgentClient(),
          );
        } else {
          odooSession = await client.authenticate(
            database,
            userLogin,
            password,
          );
        }

        List<int> allowedCompanyIds = [];
        int? selectedCompanyId;

        if (autoLoadCompanies) {
          // Left empty when this fails: Odoo then uses the user's own company.
          final userInfo = await _fetchUserCompanies(
            client,
            odooSession.userId,
          );
          final available =
              (userInfo['company_ids'] as List?)?.cast<int>() ?? [];
          if (available.isNotEmpty) {
            final active = userInfo['company_id'] as int? ?? available.first;
            selectedCompanyId = active;
            // Only the active one, as in Odoo's web client: records of several
            // companies are mixed only when the user asks for it.
            allowedCompanyIds = [active];
          }
        }

        final sessionData = AppSessionData(
          odooSession: odooSession,
          password: password,
          serverUrl: normalizedUrl,
          database: database,
          expiresAt: DateTime.now().add(const Duration(hours: 24)),
          selectedCompanyId: selectedCompanyId,
          allowedCompanyIds: allowedCompanyIds,
        );

        _client = client;
        _cachedSession = sessionData;
        _lastAuthTime = DateTime.now();

        // A provisional session is written by [commitProvisionalSession].
        if (!_suspendPersistence) {
          await _persistSession();

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lastServerUrl', normalizedUrl);
          await prefs.setString('lastDatabase', database);
          await OdooServerDatabase.rememberDatabase(normalizedUrl, database);
        }

        ConnectivityService.instance.setCurrentServerUrl(normalizedUrl);
        if (!_suspendPersistence) {
          _notifySessionUpdated(sessionData);
        }

        return true;
      } catch (e) {
        if (e is FormatException && e.toString().contains('<html>')) {
          throw Exception(
            'Server returned HTML instead of JSON. Please check server URL and ensure Odoo is running.',
          );
        }

        final errorStr = e.toString().toLowerCase();

        // Rethrown so the login flow can ask for the two-factor code.
        if (errorStr.contains('two factor') ||
            errorStr.contains('2fa') ||
            errorStr.contains('totp')) {
          rethrow;
        }

        // Odoo gives a two-factor account no user id, which `odoo_rpc` reports
        // as a null cast error. The login flow treats it as a two-factor
        // prompt.
        if (errorStr.contains('null') && errorStr.contains('subtype')) {
          rethrow;
        }

        if (errorStr.contains('access denied') ||
            errorStr.contains('wrong login/password') ||
            errorStr.contains('invalid database')) {
          return false;
        }

        if (attempt < _maxRetries && _isRetryableError(e)) {
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        // A connection problem must not be reported as a wrong password.
        if (e is NoInternetException ||
            e is ServerUnreachableException ||
            e is TlsException) {
          rethrow;
        }
        return false;
      }
    }

    return false;
  }

  /// Reads the user's own company and the companies they may access.
  ///
  /// Returns `{'company_id': int?, 'company_ids': List<int>}`, or an empty map
  /// when the read fails.
  static Future<Map<String, dynamic>> _fetchUserCompanies(
    OdooClient client,
    int userId,
  ) async {
    try {
      final result = await client.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId],
          ['company_id', 'company_ids'],
        ],
        'kwargs': {},
      });

      if (result is List && result.isNotEmpty) {
        final userData = result[0];

        int? companyId;
        if (userData['company_id'] is int) {
          companyId = userData['company_id'];
        } else if (userData['company_id'] is List &&
            userData['company_id'].isNotEmpty) {
          companyId = userData['company_id'][0];
        }

        List<int> companyIds = [];
        if (userData['company_ids'] is List) {
          companyIds = (userData['company_ids'] as List)
              .map((e) => e is int ? e : null)
              .whereType<int>()
              .toList();
        }

        return {'company_id': companyId, 'company_ids': companyIds};
      }

      return {};
    } catch (e) {
      return {};
    }
  }

  /// Signs in with a password and makes the account active in memory.
  ///
  /// Unlike [loginAndSaveSession], this neither saves the session nor loads the
  /// companies; the caller does that. The server and database are remembered
  /// for the login screen, unless the session is provisional. Throws when the
  /// sign-in fails.
  static Future<AppSessionData?> authenticate({
    required String serverUrl,
    required String database,
    required String username,
    required String password,
  }) async {
    if (serverUrl.isEmpty || database.isEmpty || username.isEmpty) {
      throw Exception('Invalid authentication parameters');
    }

    if (password.isEmpty) {
      throw Exception('Empty password - account needs re-authentication');
    }

    String normalizedUrl = serverUrl.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = 'https://$normalizedUrl';
    }

    await ConnectivityService.instance.ensureInternetOrThrow();
    await ConnectivityService.instance.ensureServerReachable(normalizedUrl);

    final client = OdooClient(
      normalizedUrl,
      httpClient: DeviceUserAgentClient(),
    );

    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        final odooSession = await client.authenticate(
          database,
          username,
          password,
        );

        final sessionData = AppSessionData(
          odooSession: odooSession,
          password: password,
          serverUrl: normalizedUrl,
          database: database,
          expiresAt: DateTime.now().add(const Duration(hours: 24)),
        );

        _cachedSession = sessionData;
        // Kept, so the calls that follow run as this account and not through
        // the client cached for the previous one.
        _client = client;
        _lastAuthTime = DateTime.now();
        ConnectivityService.instance.setCurrentServerUrl(normalizedUrl);

        // A refused account must not leave its server as the one offered next.
        if (!_suspendPersistence) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lastServerUrl', normalizedUrl);
          await prefs.setString('lastDatabase', database);
          await OdooServerDatabase.rememberDatabase(normalizedUrl, database);
        }

        return sessionData;
      } catch (e) {
        if (e is FormatException && e.toString().contains('<html>')) {
          throw Exception(
            'Server returned HTML instead of JSON. Please check server URL.',
          );
        }

        if (e.toString().toLowerCase().contains('access denied') ||
            e.toString().toLowerCase().contains('wrong login/password')) {
          rethrow;
        }

        if (attempt < _maxRetries && _isRetryableError(e)) {
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        rethrow;
      }
    }

    throw Exception('Authentication failed after $_maxRetries attempts');
  }

  /// Holds back session writes until [commitProvisionalSession] or
  /// [discardProvisionalSession] is called.
  ///
  /// Call this before signing in a candidate account, such as one picked in
  /// "Switch Account", so that nothing about it is stored until it is accepted.
  /// The candidate still becomes the active session in memory, which makes the
  /// checks that follow run as that account and not as the one signed in
  /// before.
  static void beginProvisionalSession() {
    _suspendPersistence = true;
  }

  /// Saves the provisional session and resumes normal writes.
  ///
  /// Call this only once the candidate account has passed every check, so that
  /// a refused account never reaches the device.
  static Future<AppSessionData?> commitProvisionalSession() async {
    _suspendPersistence = false;

    final session = _cachedSession;
    if (session == null) return null;

    await _persistSession();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lastServerUrl', session.serverUrl);
    await prefs.setString('lastDatabase', session.database);
    await OdooServerDatabase.rememberDatabase(
      session.serverUrl,
      session.database,
    );

    ConnectivityService.instance.setCurrentServerUrl(session.serverUrl);
    _notifySessionUpdated(session);

    return session;
  }

  /// Drops the provisional session and puts [previous] back, or signs out when
  /// there was no account before it.
  ///
  /// Does nothing once the session has been committed or discarded, so it is
  /// safe to call from a catch that also covers an accepted account.
  static Future<void> discardProvisionalSession(
    AppSessionData? previous,
  ) async {
    if (!_suspendPersistence) return;

    _suspendPersistence = false;
    _client = null;
    _lastAuthTime = null;

    if (previous != null) {
      await updateSession(previous);
    } else {
      _cachedSession = null;
      await logout();
    }
  }

  /// Saves [newSession] and makes it the active one.
  ///
  /// The cached client is dropped, so the next call builds one for it.
  static Future<void> updateSession(AppSessionData newSession) async {
    _cachedSession = newSession;
    _client = null;
    _lastAuthTime = null;
    await _persistSession();

    ConnectivityService.instance.setCurrentServerUrl(newSession.serverUrl);
    _notifySessionUpdated(newSession);
  }

  /// Turns a sign-in error into a message for the user.
  ///
  /// Returns an empty string for a two-factor account, which is handled by
  /// opening the code page rather than by a message.
  static String formatError(dynamic error) {
    if (error == null) return 'Authentication failed.';

    final errorStr = error.toString().toLowerCase();

    if (errorStr.contains('accessdenied') ||
        errorStr.contains('access denied') ||
        errorStr.contains('wrong login/password') ||
        errorStr.contains('invalid login') ||
        (errorStr.contains('{code: 200') &&
            errorStr.contains('accessdenied'))) {
      return 'Incorrect username or password. Please check your login credentials.';
    } else if (errorStr.contains('handshakeexception') ||
        errorStr.contains('ssl') ||
        errorStr.contains('certificate')) {
      return 'The server\'s security certificate is not trusted. Please ask your administrator to install a valid one.';
    } else if (errorStr.contains('html instead of json') ||
        errorStr.contains('formatexception') ||
        errorStr.contains('<html>')) {
      return 'Server configuration issue. This may not be an Odoo server or the URL is incorrect.';
    } else if (errorStr.contains('user not found') ||
        errorStr.contains('no such user')) {
      return 'User account not found. Please check your email address or contact your administrator.';
    } else if (errorStr.contains('database') &&
        (errorStr.contains('not found') ||
            errorStr.contains('does not exist'))) {
      return 'Selected database is not available. Please choose a different database.';
    } else if (errorStr.contains('network') ||
        errorStr.contains('socket') ||
        errorStr.contains('unreachable')) {
      return 'Network connection failed. Please check your internet connection.';
    } else if (errorStr.contains('timeout')) {
      return 'Connection timed out. The server may be slow or unreachable.';
    } else if (errorStr.contains('unauthorized') || errorStr.contains('403')) {
      return 'Access denied. Your account may not have permission to access this database.';
    } else if (errorStr.contains('server') || errorStr.contains('500')) {
      return 'Server error occurred. Please try again later or contact your administrator.';
    } else if (errorStr.contains('connection refused')) {
      return 'Server is not responding. Please verify the server URL and try again.';
    } else if (errorStr.contains('null') && errorStr.contains('subtype')) {
      return '';
    } else if (errorStr.contains('two factor') ||
        errorStr.contains('2fa') ||
        errorStr.contains('totp')) {
      return '';
    } else {
      return 'Login failed. Please check your credentials and server settings.';
    }
  }

  /// Asks the server whether the active session still holds, without signing in
  /// again with the saved password.
  ///
  /// Returns true when it does; its local expiry is then moved ahead and the
  /// client rebuilt from the stored session. Returns false when the server
  /// cannot be reached, or when the session is gone, in which case the app has
  /// been signed out through [onSessionEnded].
  static Future<bool> refreshSession() async {
    final session = await getCurrentSession();
    if (session == null) {
      throw StateError('No Odoo session available. Please login.');
    }
    if (session.sessionId.isEmpty) return false;

    try {
      if (!await _checkSessionOnce(session.sessionId)) {
        await _endSession(session.sessionId);
        return false;
      }
    } catch (_) {
      return false;
    }

    final current = _cachedSession;
    if (current == null || current.sessionId != session.sessionId) {
      return false;
    }
    final refreshed = current.copyWith(
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
    );
    _client = OdooClient(
      refreshed.serverUrl,
      sessionId: refreshed.odooSession,
      httpClient: DeviceUserAgentClient(),
    );
    _cachedSession = refreshed;
    _lastAuthTime = DateTime.now();
    await _persistSession();
    return true;
  }

  /// Like [getClientEnsured], but returns null instead of throwing.
  static Future<OdooClient?> getClient() async {
    try {
      return await getClientEnsured();
    } catch (e) {
      return null;
    }
  }

  /// Returns a client for the active session, building one when needed.
  ///
  /// The cached client is reused for [_sessionCacheValidDuration], and only
  /// while both its user and its server are those of the active session.
  /// Otherwise a client cached for the previous account could answer for the
  /// current one; the user alone is not enough, as admin is uid 2 on every
  /// server.
  ///
  /// Clients are built from the stored session id. Signing in again with the
  /// password would break two-factor accounts.
  ///
  /// Throws a [StateError] when no one is signed in, a [SessionEndedException]
  /// when an expired session turns out to be gone, and a
  /// [ServerUnreachableException] when the server cannot be reached. Without
  /// internet access the returned client carries no session.
  static Future<OdooClient> getClientEnsured() async {
    final session = await getCurrentSession();
    if (session == null) {
      throw StateError('No Odoo session available. Please login.');
    }

    if (session.isExpired) {
      final refreshed = await refreshSession();
      if (!refreshed) {
        if (await getCurrentSession() == null) throw SessionEndedException();
        _client ??= OdooClient(
          session.serverUrl,
          sessionId: session.odooSession,
          httpClient: DeviceUserAgentClient(),
        );
        return _client!;
      }
    }

    if (_client != null &&
        _cachedSession != null &&
        _client!.sessionId?.userId == _cachedSession!.userId &&
        _client!.baseURL == Uri.parse(_cachedSession!.serverUrl).origin &&
        _lastAuthTime != null &&
        DateTime.now().difference(_lastAuthTime!) <
            _sessionCacheValidDuration) {
      return _client!;
    }

    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(
        session.serverUrl,
      );

      // Read again: a switch, a sign-out or a new session id may have come in
      // during the checks, and the older copy must not replace it.
      final active = _cachedSession;
      if (active == null) throw SessionEndedException();

      final client = OdooClient(
        active.serverUrl,
        sessionId: active.odooSession,
        httpClient: DeviceUserAgentClient(),
      );
      _client = client;
      _lastAuthTime = DateTime.now();
      _cachedSession = active.copyWith(
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
      );
      await _persistSession();

      return client;
    } on NoInternetException {
      final client = OdooClient(
        session.serverUrl,
        httpClient: DeviceUserAgentClient(),
      );
      _client = client;
      return client;
    }
  }

  /// Runs [action] with the active session.
  ///
  /// A failure that looks like an ended session is settled by asking the
  /// server, never by signing in again with the saved password: a session ended
  /// in Odoo (Preferences → Devices → Log out, a password change, `db_name`
  /// moving to another database) has to stay ended, as it does in the browser.
  ///
  /// - The session is gone: the app signs out and opens login through
  ///   [onSessionEnded], and the call throws [SessionEndedException].
  /// - The server cannot be reached: the user stays signed in and the call
  ///   throws.
  /// - The session holds and Odoo had refused the call: it is sent once more.
  /// - The session holds but the answer was unreadable, such as the error page
  ///   of a proxy: the call throws. Odoo may still have run it, and sending it
  ///   again could create or validate a record twice.
  ///
  /// When the account changes while the call is out, the returned future never
  /// completes; see [_abandoned].
  static Future<T> callWithSession<T>(
    Future<T> Function(OdooClient client) action,
  ) async {
    // The account this request belongs to. An answer that arrives after a
    // switch or a logout must not reach lists already reset for the next one.
    final startedFor = _committedAccountKey;
    bool accountChanged() =>
        startedFor != null && _committedAccountKey != startedFor;

    final OdooClient client;
    try {
      client = await getClientEnsured();
    } catch (_) {
      if (accountChanged()) return _abandoned<T>();
      rethrow;
    }
    // This client may already be the next account's.
    if (accountChanged()) return _abandoned<T>();
    // Read before the call: `odoo_rpc` clears the client's id itself when Odoo
    // answers that the session expired.
    final sessionId = client.sessionId?.id ?? '';

    try {
      final result = await action(client);
      if (accountChanged()) return _abandoned<T>();
      await _persistRotatedSessionId(client);
      return result;
    } catch (e) {
      // A failure for the previous account is as stale as a result.
      if (accountChanged()) return _abandoned<T>();

      if (e is NoInternetException || e is ServerUnreachableException) {
        rethrow;
      }
      if (e is SessionEndedException) rethrow;

      if (!_mayBeEndedSession(e)) {
        // The failed response may still carry a rotated session id. That of a
        // dead session must be ignored: its cookie is a new, anonymous one.
        await _persistRotatedSessionId(client);
        rethrow;
      }
      // A client built without internet access carries no session, so its
      // failure says nothing about the user's session.
      if (sessionId.isEmpty) rethrow;

      final alive = await _checkSessionOnce(sessionId);
      if (accountChanged()) return _abandoned<T>();
      if (!alive) {
        if (await _endSession(sessionId)) throw SessionEndedException();
        // Another session took this one's place while the call was out.
      }
      if (e is! OdooException) rethrow;

      _client = null;
      _lastAuthTime = null;
      final retry = await getClientEnsured();
      final result = await action(retry);
      if (accountChanged()) return _abandoned<T>();
      await _persistRotatedSessionId(retry);
      return result;
    }
  }

  /// A future that never completes, for a request whose account is gone.
  ///
  /// A value or an error would be applied by the caller to state that now
  /// belongs to another account. Nothing is left waiting: every account-scoped
  /// provider is reset on an account change (see `resetAllAppProviders`), and
  /// the screens that started these requests are closed. Such a future must not
  /// be cached.
  static Future<T> _abandoned<T>() => Completer<T>().future;

  /// Called once the server has ended the active session, to sign the user out
  /// of that account and show the login screen. Set by the app at start-up.
  static Future<void> Function()? onSessionEnded;

  /// How many [withoutEndingSession] calls are running.
  static int _quietDepth = 0;

  /// The checks in flight by session id, shared so concurrent failures ask the
  /// server once.
  static final Map<String, Future<bool>> _checks = {};

  /// The sign-out in flight, shared so concurrent failures sign out once.
  static Future<void>? _ending;

  /// Runs [body] without signing out when a session turns out to be ended: the
  /// call still throws [SessionEndedException], and [body] decides.
  ///
  /// Used by the account switcher, which tries a saved account's session and
  /// goes back to the previous account when it is gone.
  static Future<T> withoutEndingSession<T>(Future<T> Function() body) async {
    _quietDepth++;
    try {
      return await body();
    } finally {
      _quietDepth--;
    }
  }

  /// Asks the server whether the active session still holds, and signs out if
  /// it does not.
  ///
  /// For moments with no call to fail, such as the app coming back to the
  /// foreground after the device was logged out in Odoo. An unreachable server,
  /// or no one signed in, changes nothing.
  static Future<void> verifySession() async {
    try {
      if (await getCurrentSession() == null) return;
      final sessionId = liveSessionId();
      if (sessionId.isEmpty) return;
      if (!await _checkSessionOnce(sessionId)) await _endSession(sessionId);
    } catch (_) {
      // Unreachable is not ended; the next call will tell.
    }
  }

  /// Whether [e] could be Odoo's answer to a session it no longer has.
  ///
  /// That is its session-expired error, or an HTML page where JSON was due: the
  /// login page, or a 404 once `db_name` has moved the server to another
  /// database.
  static bool _mayBeEndedSession(Object e) =>
      e is OdooSessionExpiredException ||
      e is FormatException ||
      _isAuthError(e);

  /// Runs [_sessionStillValid], or joins the check already in flight.
  static Future<bool> _checkSessionOnce(String sessionId) =>
      _checks[sessionId] ??= _sessionStillValid(sessionId).whenComplete(() {
        // Must not be returned: it is this very future, which would then wait
        // for itself.
        _checks.remove(sessionId);
      });

  /// Asks Odoo who [sessionId] belongs to.
  ///
  /// Throws when the server cannot be reached or reports a problem of its own
  /// (a status of 500 or more, such as a proxy's "502 Bad Gateway"): that says
  /// nothing about the session. Any other answer that does not name the
  /// signed-in user means the session is gone.
  static Future<bool> _sessionStillValid(String sessionId) async {
    final session = await getCurrentSession();
    if (session == null) return false;
    final client = DeviceUserAgentClient();
    try {
      final response = await client
          .post(
            Uri.parse(
              '${Uri.parse(session.serverUrl).origin}'
              '/web/session/get_session_info',
            ),
            headers: {
              'Content-Type': 'application/json',
              'Cookie': 'session_id=$sessionId',
            },
            body: jsonEncode({
              'jsonrpc': '2.0',
              'method': 'call',
              'params': <String, dynamic>{},
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 500) {
        throw ServerUnreachableException(
          'The server answered with status ${response.statusCode}.',
        );
      }

      final Object? answer;
      try {
        answer = jsonDecode(response.body);
      } on FormatException {
        return false;
      }
      final error = answer is Map ? answer['error'] : null;
      if (error is Map && error['code'] != _sessionExpiredCode) {
        throw ServerUnreachableException('The server reported an error.');
      }
      final info = answer is Map ? answer['result'] : null;
      final uid = info is Map ? info['uid'] : null;
      return uid is int && uid > 0 && uid == session.userId;
    } finally {
      client.close();
    }
  }

  /// An [OdooSession] carrying only what a request needs: its id.
  static OdooSession _bareSession(String sessionId, String database) =>
      OdooSession(
        id: sessionId,
        userId: 0,
        partnerId: 0,
        userLogin: '',
        userName: '',
        userLang: '',
        userTz: '',
        isSystem: false,
        dbName: database,
        serverVersion: '',
        companyId: 0,
        allowedCompanies: const [],
      );

  /// Signs out of the account whose session was [sessionId], once however many
  /// calls find it gone.
  ///
  /// Returns false when that session is no longer the active one, because a
  /// switch or a rotation replaced it, so there is nothing to sign out of.
  /// Returns true without signing out when no one is signed in any more, inside
  /// [withoutEndingSession], and while a candidate account is being tried: the
  /// session that failed is then not the one the user is signed in to.
  static Future<bool> _endSession(String sessionId) async {
    final current = _cachedSession;
    if (current != null && current.sessionId != sessionId) return false;
    if (current == null || _quietDepth > 0 || _suspendPersistence) return true;
    await (_ending ??= Future(() async {
      await onSessionEnded?.call();
    }).whenComplete(() => _ending = null));
    return true;
  }

  /// Ends [sessionId] on the server at [url].
  ///
  /// Best effort: the local sign-out is what signs the user out, so this never
  /// throws.
  static Future<void> endServerSession({
    required String url,
    required String database,
    required String sessionId,
  }) async {
    if (url.isEmpty || sessionId.isEmpty) return;
    final client = OdooClient(
      url,
      sessionId: _bareSession(sessionId, database),
      httpClient: DeviceUserAgentClient(),
    );
    try {
      await client.destroySession().timeout(const Duration(seconds: 10));
    } catch (_) {
      // The session ends on its own when it expires.
    } finally {
      client.close();
    }
  }

  /// The session id the server accepts now: the live client's when it belongs
  /// to the active account, else the stored one.
  static String liveSessionId() {
    final session = _cachedSession;
    if (session == null) return '';
    final client = _client;
    if (client != null && _isClientOf(client, session)) {
      final live = client.sessionId?.id ?? '';
      if (live.isNotEmpty) return live;
    }
    return session.sessionId;
  }

  /// Whether [client] belongs to the user and server of [session].
  static bool _isClientOf(OdooClient client, AppSessionData session) =>
      client.sessionId?.userId == session.userId &&
      client.baseURL == Uri.parse(session.serverUrl).origin;

  /// Stores the session id the server rotated to.
  ///
  /// Odoo 19 and 20 replace the `session_id` cookie of a signed-in session
  /// every three hours (`SESSION_ROTATION_INTERVAL`) and stop accepting the old
  /// id two minutes later (`SESSION_DELETION_TIMER`). The [OdooClient] picks up
  /// the new id, but clients are rebuilt from the stored one every few minutes,
  /// so it has to be saved or the session goes dead. Odoo 17 and 18 never
  /// rotate it.
  ///
  /// Never throws: the call that triggered it must not fail because of it.
  static Future<void> _persistRotatedSessionId(OdooClient client) async {
    try {
      final liveId = client.sessionId?.id ?? '';
      final session = _cachedSession;
      if (liveId.isEmpty || session == null || !identical(client, _client)) {
        return;
      }
      if (session.sessionId.isEmpty || session.sessionId == liveId) return;
      if (!_isClientOf(client, session)) return;

      final rotated = session.copyWith(
        odooSession: session.odooSession.updateSessionId(liveId),
      );
      _cachedSession = rotated;
      // A candidate account is written by [commitProvisionalSession].
      if (_suspendPersistence) return;

      await SessionStore.replaceCurrent(session.sessionId, liveId);
      _notifySessionUpdated(rotated);
    } catch (_) {
      // The next answer carries the new id again.
    }
  }

  /// Calls a model method with the company context; same as
  /// [callKwWithCompany].
  static Future<dynamic> safeCallKw(Map<String, dynamic> payload) {
    return callKwWithCompany(payload);
  }

  /// Calls a model method without adding the company context.
  ///
  /// For system-level reads that must not be limited to a company, such as the
  /// list of companies itself.
  static Future<dynamic> safeCallKwWithoutCompany(
    Map<String, dynamic> payload,
  ) {
    return callWithSession((client) => client.callKw(payload));
  }

  /// Calls the JSON-RPC route at [path] through [callWithSession].
  static Future<dynamic> safeCallRPC(
    String path,
    String method,
    Map<String, dynamic> args,
  ) {
    return callWithSession((client) => client.callRPC(path, method, args));
  }

  /// Returns the `id` and `name` of every company the user may access.
  ///
  /// Falls back to the user's own company when that list is empty. Returns an
  /// empty list on any error.
  static Future<List<Map<String, dynamic>>> getAllowedCompaniesList() async {
    try {
      final client = await getClientEnsured();
      final session = await getCurrentSession();
      if (session == null) return [];

      final info = await _fetchUserCompanies(client, session.userId);
      final ids = (info['company_ids'] as List?)?.cast<int>() ?? [];

      if (ids.isEmpty) {
        final currentId = info['company_id'] as int?;
        if (currentId != null) {
          ids.add(currentId);
        } else {
          return [];
        }
      }

      final companiesRes = await safeCallKwWithoutCompany({
        'model': 'res.company',
        'method': 'search_read',
        'args': [
          [
            ['id', 'in', ids],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'name'],
          'order': 'name asc',
        },
      });

      if (companiesRes is List) {
        return companiesRes.cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  /// Returns the user's `companies` together with the `selectedCompanyId`.
  static Future<Map<String, dynamic>> getCompaniesForDropdown() async {
    final companies = await getAllowedCompaniesList();
    final selectedId = await getSelectedCompanyId();
    return {'companies': companies, 'selectedCompanyId': selectedId};
  }

  /// Sends a request with the session cookie to [url]: a POST of [body] as
  /// JSON, or a GET without one.
  ///
  /// Retries network errors and the statuses 502, 503 and 504. An HTML answer
  /// is also retried, after [refreshSession], as it can mean an expired
  /// session.
  Future<http.Response> makeAuthenticatedRequest(
    String url, {
    Map<String, dynamic>? body,
  }) async {
    final session = await getCurrentSession();
    if (session == null) {
      throw Exception('No active Odoo session');
    }

    final headers = {
      'Cookie': 'session_id=${session.sessionId}',
      'Content-Type': 'application/json',
      'Accept':
          'application/pdf,application/octet-stream,application/json;q=0.9,*/*;q=0.8',
      'X-Requested-With': 'XMLHttpRequest',
      'Referer': '${session.serverUrl}/web',
      'User-Agent': DeviceUserAgent.value,
    };

    http.Response? lastResponse;
    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        final uri = Uri.parse(url);
        final future = body != null
            ? http.post(uri, headers: headers, body: jsonEncode(body))
            : http.get(uri, headers: headers);
        final response = await future.timeout(const Duration(seconds: 20));

        final contentType = response.headers['content-type'] ?? '';
        final isHtml =
            contentType.contains('text/html') ||
            (response.bodyBytes.isNotEmpty &&
                String.fromCharCodes(
                  response.bodyBytes.take(64),
                ).toLowerCase().contains('<!doctype html'));

        if (isHtml && attempt < _maxRetries) {
          await refreshSession();
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        if ([502, 503, 504].contains(response.statusCode) &&
            attempt < _maxRetries) {
          lastResponse = response;
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        return response;
      } catch (e) {
        if (attempt >= _maxRetries || !_isRetryableError(e)) rethrow;
        final delay = _baseDelay * attempt;
        await Future.delayed(delay);
      }
    }

    if (lastResponse != null) return lastResponse;
    throw Exception('Request to $url failed after $_maxRetries attempts');
  }

  /// Returns the active company of the session, else the one in the
  /// preferences.
  static Future<int?> getSelectedCompanyId() async {
    final session = await getCurrentSession();
    if (session?.companyId != null) {
      return session!.companyId;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('selected_company_id');
    } catch (_) {
      return null;
    }
  }

  /// Returns the allowed companies of the session, else those in the
  /// preferences.
  static Future<List<int>> getSelectedAllowedCompanyIds() async {
    final session = await getCurrentSession();
    if (session != null && session.allowedCompanyIds.isNotEmpty) {
      return session.allowedCompanyIds;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList('selected_allowed_company_ids') ?? [];
      return raw.map((e) => int.tryParse(e) ?? -1).where((e) => e > 0).toList();
    } catch (_) {
      return [];
    }
  }

  /// Makes [companyId] the active company and saves the selection.
  ///
  /// [companyId] is added to [allowedCompanyIds] when it is missing there.
  static Future<void> updateCompanySelection({
    required int companyId,
    required List<int> allowedCompanyIds,
  }) async {
    final session = await getCurrentSession();
    if (session == null) {
      return;
    }

    List<int> finalAllowedIds = [...allowedCompanyIds];
    if (!finalAllowedIds.contains(companyId)) {
      finalAllowedIds.add(companyId);
    }

    final updatedSession = session.copyWith(
      selectedCompanyId: companyId,
      allowedCompanyIds: finalAllowedIds,
    );

    _cachedSession = updatedSession;
    if (_suspendPersistence) return;
    await _persistSession();
    _notifySessionUpdated(updatedSession);
  }

  /// Reads `/web/session/get_session_info`, or returns null when that fails.
  ///
  /// Goes through [callWithSession], so a session the server has ended is
  /// signed out here as on any other call.
  static Future<Map<String, dynamic>?> getSessionInfo() async {
    try {
      final result = await callWithSession(
        (client) => client.callRPC('/web/session/get_session_info', 'call', {}),
      );
      if (result is Map<String, dynamic>) return result;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Empties the session's allowed companies and saves it.
  ///
  /// The selected company stays, because [AppSessionData.copyWith] treats null
  /// as unchanged.
  static Future<void> clearCompanySelection() async {
    final session = await getCurrentSession();
    if (session == null) return;

    final updatedSession = session.copyWith(
      selectedCompanyId: null,
      allowedCompanyIds: [],
    );

    _cachedSession = updatedSession;
    if (_suspendPersistence) return;
    await _persistSession();
    _notifySessionUpdated(updatedSession);
  }

  /// Calls a model method with the company context.
  ///
  /// Adds `company_id` and `allowed_company_ids` to the request's context,
  /// taken from the arguments, else the session, else the preferences.
  ///
  /// The selected company must come first in the list: Odoo takes `env.company`
  /// from `allowed_company_ids[0]` and ignores `company_id` for that. In any
  /// other order, everything the server scopes to the active company silently
  /// uses the wrong one.
  static Future<dynamic> callKwWithCompany(
    Map<String, dynamic> payload, {
    int? companyId,
    List<int>? allowedCompanyIds,
  }) async {
    final map = Map<String, dynamic>.from(payload);

    Map<String, dynamic> kwargs = {};
    final rawKwargs = map['kwargs'];
    if (rawKwargs is Map) {
      kwargs = rawKwargs.map((key, value) => MapEntry(key.toString(), value));
    }

    Map<String, dynamic> ctx = {};
    final rawCtx = kwargs['context'];
    if (rawCtx is Map) {
      ctx = rawCtx.map((key, value) => MapEntry(key.toString(), value));
    }

    int? selectedCompany = companyId;
    List<int>? allowed = allowedCompanyIds;

    if (selectedCompany == null || allowed == null) {
      final session = await getCurrentSession();
      selectedCompany ??= session != null
          ? session.companyId
          : await getSelectedCompanyId();
      allowed ??= session?.allowedCompanyIds.isNotEmpty == true
          ? session!.allowedCompanyIds
          : await getSelectedAllowedCompanyIds();
    }

    if (selectedCompany != null && selectedCompany > 0) {
      ctx['company_id'] = selectedCompany;

      final rest = <int>{...allowed}..remove(selectedCompany);
      ctx['allowed_company_ids'] = <int>[selectedCompany, ...rest];
    }

    kwargs['context'] = ctx;
    map['kwargs'] = kwargs;

    return callWithSession((client) => client.callKw(map));
  }

  /// Clears the active session from memory and the preferences.
  ///
  /// The session is not ended on the server; see [endServerSession]. Passwords
  /// saved for the account switcher are kept.
  static Future<void> logout() async {
    final session = _cachedSession ?? await getCurrentSession();
    if (session?.userId != null) {
      await SecureStorageService.instance.deletePassword(
        'session_password_${session!.userId}',
      );
    }

    _client = null;
    _cachedSession = null;
    _lastAuthTime = null;

    ConnectivityService.instance.setCurrentServerUrl(null);

    const keysToRemove = [
      'userLogin',
      'userName',
      'database',
      'serverUrl',
      'userId',
      'expiresAt',
      'isLoggedIn',
      'serverVersion',
      'selected_company_id',
      'selected_allowed_company_ids',
    ];

    await _writeInOrder(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
      try {
        await SessionStore.clearCurrent();
      } catch (_) {
        // Without the other values above, the id is not read again.
      }
    });

    _committedAccountKey = null;
    _onSessionCleared?.call();
  }

  /// Drops the cached client, so the next call builds one.
  static void clearClientCache() {
    _client = null;
    _lastAuthTime = null;
  }

  /// The server of the last sign-in, offered again by the login screen.
  static Future<String?> getLastServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('lastServerUrl');
  }

  /// The database of the last sign-in, offered again by the login screen.
  static Future<String?> getLastDatabase() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('lastDatabase');
  }

  /// Stores the server and database the login screen offers.
  static Future<void> setLastServerInfo({
    required String serverUrl,
    required String database,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lastServerUrl', serverUrl);
    await prefs.setString('lastDatabase', database);
  }
}
