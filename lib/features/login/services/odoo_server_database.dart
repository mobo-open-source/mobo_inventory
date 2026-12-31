import 'dart:async';
import 'dart:convert';

// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Thrown when Odoo accepted the password but the account also needs its
/// two-factor code.
///
/// [sessionId] is the half-signed-in session Odoo keeps between the two steps,
/// already bound to the database the server picked. The code is posted on it
/// (`/web/login/totp`) without sending the password again.
class ServerDatabaseTwoFactorRequired implements Exception {
  const ServerDatabaseTwoFactorRequired(this.sessionId);

  final String sessionId;

  @override
  String toString() => 'Two-factor authentication is required.';
}

/// Thrown when Odoo refused a sign-in through its login form, or it could not
/// be completed. [message] is meant for the user.
class ServerDatabaseSignInException implements Exception {
  const ServerDatabaseSignInException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A signed-in session on the database a server picks for itself, from
/// [OdooServerDatabase.signInOnServerDatabase].
class ServerDatabaseSession {
  const ServerDatabaseSession({
    required this.database,
    required this.sessionId,
  });

  /// The database the server signed the account into.
  final String database;

  /// The live session: the app's sign-in, not to be signed in again.
  final String sessionId;
}

/// Sign-in on Odoo servers that hide their database list (`list_db = False`).
///
/// No endpoint of such a server names a database before sign-in, but Odoo
/// settles on one itself when `db_name` is set or `dbfilter` leaves a single
/// one. [serverPicksDatabase] checks for that.
///
/// The app needs the database's name, which Odoo only gives to a signed-in
/// session:
///
/// * [signInOnServerDatabase] signs in through the login page and keeps that
///   session as the app's own, so the account shows once in Odoo's Devices
///   list.
/// * [resolveDatabase] only reads the name and signs out again; Odoo still
///   lists the ended session until its cleanup.
///
/// Where the server picks none, [rememberedDatabase] gives the one last signed
/// into from this device, as a browser's session cookie does. It outlives
/// logout and is recorded by [rememberDatabase].
class OdooServerDatabase {
  OdooServerDatabase._();

  static const _timeout = Duration(seconds: 20);

  static const _wrongCredentials =
      'Incorrect email or password. Please check your login credentials.';

  static const _noDefaultDatabase =
      'This server does not list its databases and has no default one. Ask '
      'your Odoo administrator to set a default database (db_name).';

  static const _notCompleted =
      'Could not complete sign-in on this server. Please try again.';

  /// Whether [serverUrl] picks its own database when none is named.
  ///
  /// Odoo answers `/web/login` with its sign-in form only when it can settle on
  /// one database, and redirects to its database selector otherwise. A
  /// redirect, an error page or no answer all count as no.
  static Future<bool> serverPicksDatabase(
    String serverUrl, {
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final page = await _send(
        httpClient,
        http.Request('GET', Uri.parse('${_base(serverUrl)}/web/login')),
      );
      return page.statusCode == 200 && _csrfToken(page.body) != null;
    } catch (_) {
      return false;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Returns the name of the database [serverUrl] picks, read by signing in
  /// with [login] and [password] through Odoo's login form.
  ///
  /// The session is signed out again before this returns. Throws
  /// [ServerDatabaseTwoFactorRequired] when the account needs a second factor,
  /// and [ServerDatabaseSignInException] when Odoo refuses the sign-in. Network
  /// failures (`SocketException`, `TimeoutException`, ...) pass through.
  static Future<String> resolveDatabase({
    required String serverUrl,
    required String login,
    required String password,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final base = _base(serverUrl);
    try {
      final sessionId = await _signIn(httpClient, base, login, password);
      final database = await _databaseOf(httpClient, base, sessionId);
      await _signOut(httpClient, base, sessionId);
      if (database == null) {
        throw const ServerDatabaseSignInException(_notCompleted);
      }
      return database;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Signs in with [login] and [password] through Odoo's login form on the
  /// database [serverUrl] picks, and returns that session with the database's
  /// name.
  ///
  /// Use the session as the app's sign-in: signing in again by name would leave
  /// a second session in Odoo's Devices list.
  ///
  /// Throws [ServerDatabaseTwoFactorRequired] when the account needs a second
  /// factor, and [ServerDatabaseSignInException] when Odoo refuses the sign-in.
  /// Network failures pass through.
  static Future<ServerDatabaseSession> signInOnServerDatabase({
    required String serverUrl,
    required String login,
    required String password,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final base = _base(serverUrl);
    try {
      final sessionId = await _signIn(httpClient, base, login, password);
      final database = await _databaseOf(httpClient, base, sessionId);
      if (database == null) {
        await _signOut(httpClient, base, sessionId);
        throw const ServerDatabaseSignInException(_notCompleted);
      }
      return ServerDatabaseSession(database: database, sessionId: sessionId);
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Opens a new half-signed-in session for an account with two-factor
  /// authentication, to post its code on when the earlier one is no longer
  /// usable.
  ///
  /// Returns null if the account no longer asks for a second factor; the
  /// session that sign-in opened is signed out again.
  static Future<String?> startTwoFactorSession({
    required String serverUrl,
    required String login,
    required String password,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final base = _base(serverUrl);
    try {
      final sessionId = await _signIn(httpClient, base, login, password);
      await _signOut(httpClient, base, sessionId);
      return null;
    } on ServerDatabaseTwoFactorRequired catch (e) {
      return e.sessionId;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// The database the signed-in session [sessionId] belongs to, as Odoo
  /// reports it, or null when that cannot be read.
  static Future<String?> databaseOfSession({
    required String serverUrl,
    required String sessionId,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      return await _databaseOf(httpClient, _base(serverUrl), sessionId);
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Preference key of the record [rememberedDatabase] reads.
  static const _rememberedKey = 'odoo_server_database_remembered';

  /// Servers kept in [rememberDatabase]'s record; the oldest goes first.
  static const _rememberedMax = 20;

  /// Returns the database last signed into from this device on [serverUrl]'s
  /// server, or null.
  ///
  /// Only for a server that hides its list and picks no database itself: one
  /// that does pick refuses any other.
  static Future<String?> rememberedDatabase(String serverUrl) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final record = _decodeRemembered(prefs.getString(_rememberedKey));
      final database = record[_serverKey(serverUrl)];
      return database is String && database.isNotEmpty ? database : null;
    } catch (_) {
      return null;
    }
  }

  /// Records [database] as the one last signed into on [serverUrl]'s server.
  ///
  /// Call it once a sign-in has gone through, with the database it went
  /// into. Best effort: a failure only loses the record.
  static Future<void> rememberDatabase(
    String serverUrl,
    String database,
  ) async {
    final name = database.trim();
    if (serverUrl.trim().isEmpty || name.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final record = _decodeRemembered(prefs.getString(_rememberedKey));
      final key = _serverKey(serverUrl);
      // Re-inserted so the map's order stays oldest first.
      record
        ..remove(key)
        ..[key] = name;
      while (record.length > _rememberedMax) {
        record.remove(record.keys.first);
      }
      await prefs.setString(_rememberedKey, jsonEncode(record));
    } catch (_) {}
  }

  /// Decodes the stored record. An unreadable one counts as empty.
  static Map<String, dynamic> _decodeRemembered(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  /// One key per server whichever way its address was typed: no scheme,
  /// trailing slash or `/odoo`, lower case.
  static String _serverKey(String serverUrl) {
    final base = _base(serverUrl).toLowerCase();
    return base.replaceFirst(RegExp(r'^[a-z][a-z0-9+.-]*://'), '');
  }

  /// Signs in through `/web/login` and returns the new session's id.
  static Future<String> _signIn(
    http.Client client,
    String base,
    String login,
    String password,
  ) async {
    // Opening the page binds a session to the database the server picks. The
    // form's CSRF token belongs to it, so its cookie goes with the post.
    final page = await _send(
      client,
      http.Request('GET', Uri.parse('$base/web/login')),
    );
    final csrfToken = page.statusCode == 200 ? _csrfToken(page.body) : null;
    if (csrfToken == null) {
      throw const ServerDatabaseSignInException(_noDefaultDatabase);
    }
    final pageSessionId = _sessionId(page);

    final post = http.Request('POST', Uri.parse('$base/web/login'));
    if (pageSessionId != null) {
      post.headers['Cookie'] = 'session_id=$pageSessionId';
    }
    post.bodyFields = {
      'csrf_token': csrfToken,
      'login': login,
      'password': password,
      'redirect': '',
    };
    final response = await _send(client, post);

    // Odoo renders the form again (200) with its reason when it refuses the
    // sign-in, and redirects once the password is accepted.
    if (response.statusCode == 200) {
      final alert = _alertText(response.body);
      if (alert == null) {
        throw const ServerDatabaseSignInException(_notCompleted);
      }
      throw ServerDatabaseSignInException(
        alert.contains('Wrong login/password') ? _wrongCredentials : alert,
      );
    }
    final sessionId = _sessionId(response) ?? pageSessionId;
    if (response.statusCode < 300 ||
        response.statusCode >= 400 ||
        sessionId == null) {
      throw const ServerDatabaseSignInException(_notCompleted);
    }
    if ((response.headers['location'] ?? '').contains('/web/login/totp')) {
      throw ServerDatabaseTwoFactorRequired(sessionId);
    }
    return sessionId;
  }

  /// The database of the signed-in session [sessionId].
  static Future<String?> _databaseOf(
    http.Client client,
    String base,
    String sessionId,
  ) async {
    final response = await _send(
      client,
      _jsonRpc('$base/web/session/get_session_info', sessionId),
    );
    try {
      final decoded = jsonDecode(response.body);
      final result = decoded is Map ? decoded['result'] : null;
      final database = result is Map ? result['db'] : null;
      return database is String && database.isNotEmpty ? database : null;
    } on FormatException {
      return null;
    }
  }

  /// Ends [sessionId] on the server. Best effort: one left behind only lingers
  /// until Odoo expires it.
  static Future<void> _signOut(
    http.Client client,
    String base,
    String sessionId,
  ) async {
    try {
      await _send(client, _jsonRpc('$base/web/session/destroy', sessionId));
    } catch (_) {}
  }

  /// Builds an empty JSON-RPC call to [url], sent as [sessionId].
  static http.Request _jsonRpc(String url, String sessionId) =>
      http.Request('POST', Uri.parse(url))
        ..headers['Content-Type'] = 'application/json'
        ..headers['Cookie'] = 'session_id=$sessionId'
        ..body = jsonEncode({
          'jsonrpc': '2.0',
          'method': 'call',
          'params': <String, dynamic>{},
        });

  /// Sends [request] without following redirects: the cookie Odoo sets on a
  /// sign-in arrives on the redirect itself.
  static Future<http.Response> _send(
    http.Client client,
    http.Request request,
  ) async {
    request.followRedirects = false;
    final streamed = await client.send(request).timeout(_timeout);
    return http.Response.fromStream(streamed).timeout(_timeout);
  }

  /// Returns [serverUrl] without trailing slashes or a trailing `/odoo`.
  static String _base(String serverUrl) {
    var url = serverUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (url.endsWith('/odoo')) url = url.substring(0, url.length - 5);
    return url;
  }

  /// Returns `session_id` from a response's `Set-Cookie`.
  ///
  /// Matched by name because cookie attributes (`Expires=Wed, 21 Oct ...`) can
  /// contain commas.
  static String? _sessionId(http.BaseResponse response) {
    final cookies = response.headers['set-cookie'];
    if (cookies == null) return null;
    return RegExp(r'session_id=([^;,\s]+)').firstMatch(cookies)?.group(1);
  }

  /// The login form's `csrf_token`, whatever the attribute order.
  static String? _csrfToken(String html) {
    final input = RegExp(
      r'''<input[^>]*name=["']csrf_token["'][^>]*>''',
      caseSensitive: false,
    ).firstMatch(html)?.group(0);
    if (input == null) return null;
    return RegExp(r'''value=["']([^"']+)["']''').firstMatch(input)?.group(1);
  }

  /// Odoo's own reason for refusing the sign-in, from the form it renders
  /// again (`<p class="alert alert-danger">`).
  static String? _alertText(String html) {
    final inner = RegExp(
      r'''class=["'][^"']*alert-danger[^"']*["'][^>]*>(.*?)</(?:p|div)>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html)?.group(1);
    if (inner == null) return null;
    final text = inner
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#34;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }
}
