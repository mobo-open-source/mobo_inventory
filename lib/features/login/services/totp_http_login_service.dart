import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/services/device_user_agent.dart';

/// Drives Odoo's two-factor login over plain HTTP instead of an embedded
/// browser.
///
/// The login is three ordinary form requests:
///
/// 1. `GET /web/login?db=<db>` starts a session (Odoo redirects once to set the
///    `session_id` cookie for that database) and carries the CSRF token.
/// 2. `POST /web/login` with a correct password gives a *partial* session
///    (`pre_uid`, not signed in yet) and answers `303 /web/login/totp`.
/// 3. `POST /web/login/totp` with a correct code completes the session, rotates
///    its id and answers `303 /web` (`/odoo` from version 18). The new id in
///    that response's `Set-Cookie` is the session the app uses.
///
/// The routes, field names and redirect targets are the same on Odoo 16 to 19,
/// and every MFA variant (`auth_totp`, `auth_totp_mail`,
/// `auth_totp_mail_enforce`) posts to `/web/login/totp`.
///
/// Steps 1 and 2 need no code, so they run while the user is still typing it.
/// Anything unexpected throws [TotpHandshakeUnsupported], so the caller can
/// fall back to the WebView.
class OdooTotpHttpClient {
  OdooTotpHttpClient({
    required String serverUrl,
    required this.database,
    this.timeout = const Duration(seconds: 20),
  }) : _base = _parseBase(serverUrl);

  /// The Odoo database to authenticate against.
  final String database;

  /// Applied to each individual request, not to the flow as a whole.
  final Duration timeout;

  final Uri _base;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    // Keeps the connection open between the handshake and the code, so
    // submitting a code costs one round trip and no new TLS negotiation.
    ..idleTimeout = const Duration(seconds: 60);

  /// Cookies of this login only.
  ///
  /// Never share this jar or seed it from the system cookie store: with a
  /// `td_id` cookie ("don't ask again on this device") Odoo finalizes the
  /// session on `GET /web/login/totp` without asking for a code.
  final Map<String, String> _cookies = {};

  String? _csrfToken;
  Uri? _totpUrl;
  bool _closed = false;

  static const String _sessionCookie = 'session_id';
  static const String _trustedDeviceCookie = 'td_id';
  static const int _maxRedirects = 5;

  /// A desktop user agent: some reverse proxies in front of Odoo serve a
  /// stripped-down or redirecting page to unknown clients.
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  /// Runs steps 1 and 2: everything that can be done before a code is typed.
  ///
  /// Throws [TotpHandshakeUnsupported] when the login flow is not the standard
  /// Odoo one, and [SocketException], [HandshakeException] or
  /// [TimeoutException] when the server cannot be reached.
  Future<TotpHandshake> begin({
    required String login,
    required String password,
  }) async {
    final loginPage = await _follow(
      'GET',
      _url('/web/login', {'db': database}),
    );

    if (_isDatabaseManagerUrl(loginPage.uri)) {
      // The server will not use the given database. Do not send it the password
      // blind.
      throw const TotpHandshakeUnsupported(
        'the server asked for a database to be selected',
      );
    }

    if (loginPage.statusCode != 200) {
      throw TotpHandshakeUnsupported(
        'the login page answered HTTP ${loginPage.statusCode}',
      );
    }

    final csrfToken = _extractCsrfToken(loginPage.body);
    if (csrfToken == null || !_looksLikeOdooLoginForm(loginPage.body)) {
      throw const TotpHandshakeUnsupported(
        'the server does not serve a standard Odoo login form',
      );
    }
    _csrfToken = csrfToken;

    final posted = await _send(
      'POST',
      _url('/web/login'),
      form: {
        'csrf_token': csrfToken,
        'login': login,
        'password': password,
        'db': database,
        // Odoo 18/19 read the credential type off the form; 16/17 ignore it.
        'type': 'password',
      },
    );

    if (posted.isRedirect) {
      final target = posted.location!;

      if (_isTotpUrl(target)) {
        _totpUrl = target;
        return const TotpHandshake._(TotpHandshakeOutcome.codeRequired);
      }

      // Two-factor was turned off since the RPC login, and the password alone
      // signed the account in.
      final sessionId = _cookies[_sessionCookie];
      if (_isAuthenticatedLanding(target) &&
          sessionId != null &&
          sessionId.isNotEmpty) {
        return TotpHandshake._(
          TotpHandshakeOutcome.authenticated,
          sessionId: sessionId,
        );
      }

      // Any other target (SSO, a custom route) is left to the WebView.
      throw TotpHandshakeUnsupported(
        'the login posted through to ${target.path}',
      );
    }

    if (posted.statusCode == 200) {
      // Some deployments render the challenge in place of redirecting to it.
      if (_isTotpForm(posted.body)) {
        final inlineToken = _extractCsrfToken(posted.body);
        if (inlineToken != null) {
          _csrfToken = inlineToken;
          _totpUrl = _url('/web/login/totp');
          return const TotpHandshake._(TotpHandshakeOutcome.codeRequired);
        }
      }

      // Odoo renders the login form again with its reason: a changed password,
      // a disabled account or the rate limiter.
      final error = _extractAlert(posted.body);
      if (error != null) {
        return TotpHandshake._(
          TotpHandshakeOutcome.credentialsRejected,
          message: error,
        );
      }
    }

    throw TotpHandshakeUnsupported(
      'the login answered HTTP ${posted.statusCode} unexpectedly',
    );
  }

  /// Runs step 3 with the six-digit [code], and on success returns the
  /// session id Odoo issued for the now fully authenticated session.
  ///
  /// [begin] must have returned [TotpHandshakeOutcome.codeRequired] first.
  Future<TotpSubmission> submitCode(String code) async {
    final totpUrl = _totpUrl;
    final csrfToken = _csrfToken;
    if (totpUrl == null || csrfToken == null) {
      throw StateError('submitCode() called before a successful begin()');
    }

    var response = await _postCode(totpUrl, csrfToken, code);

    if (response.statusCode == HttpStatus.badRequest) {
      // Odoo answers 400 when the CSRF token no longer matches the session.
      // Resend with a fresh token: the code is still good for its window.
      final refreshed = await _refreshCsrfToken(totpUrl);
      if (refreshed == null) return const TotpSubmission.handshakeExpired();
      _csrfToken = refreshed;
      response = await _postCode(totpUrl, refreshed, code);
    }

    if (response.isRedirect) {
      final target = response.location!;

      // The login form means the partial session is gone; the challenge itself
      // means the code was refused.
      if (_isLoginUrl(target)) return const TotpSubmission.handshakeExpired();
      if (_isTotpUrl(target)) {
        return const TotpSubmission.codeRejected(
          'Invalid code or login failed. Please try again.',
        );
      }

      final sessionId = _cookies[_sessionCookie];
      if (sessionId == null || sessionId.isEmpty) {
        throw const TotpHandshakeUnsupported(
          'the server issued no session cookie after the code was accepted',
        );
      }
      return TotpSubmission.authenticated(sessionId);
    }

    if (response.statusCode == 200) {
      // The form comes back with the reason: a wrong code or the rate limiter.
      if (_isTotpForm(response.body)) {
        return TotpSubmission.codeRejected(
          _extractAlert(response.body) ??
              'Invalid code. Please try again with a fresh code from your '
                  'authenticator app.',
        );
      }
    }

    throw TotpHandshakeUnsupported(
      'the code submission answered HTTP ${response.statusCode} unexpectedly',
    );
  }

  /// Releases the underlying connection. Safe to call more than once.
  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }

  /// Posts [code] to the two-factor form.
  Future<_RawResponse> _postCode(Uri totpUrl, String csrfToken, String code) {
    return _send(
      'POST',
      totpUrl,
      form: {
        'csrf_token': csrfToken,
        'totp_token': code,
        // `remember` is left out on purpose: the trusted-device cookie it asks
        // for would only weaken the next sign-in.
      },
    );
  }

  /// Re-reads the CSRF token off the TOTP form, or returns null when the
  /// partial session behind it is gone.
  Future<String?> _refreshCsrfToken(Uri totpUrl) async {
    final response = await _send('GET', totpUrl);
    // No `td_id` is ever sent (see [_cookies]), so this GET cannot finalize the
    // session.
    if (response.isRedirect || response.statusCode != 200) return null;
    return _extractCsrfToken(response.body);
  }

  /// Sends one request without following redirects: which redirect Odoo answers
  /// with is the result of each step.
  Future<_RawResponse> _send(
    String method,
    Uri url, {
    Map<String, String>? form,
  }) async {
    final request = await _client.openUrl(method, url);
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.userAgentHeader, _userAgent)
      ..set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      )
      ..set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');

    if (_cookies.isNotEmpty) {
      request.headers.set(HttpHeaders.cookieHeader, _cookieHeader());
    }

    if (form != null) {
      final body = utf8.encode(_encodeForm(form));
      request.headers
        ..set(
          HttpHeaders.contentTypeHeader,
          'application/x-www-form-urlencoded',
        )
        ..set(HttpHeaders.contentLengthHeader, body.length.toString());
      request.add(body);
    }

    final response = await request.close().timeout(timeout);
    _absorbCookies(response);

    final location = _redirectTarget(response, url);
    if (location != null) {
      await response.drain<void>();
      return _RawResponse(
        statusCode: response.statusCode,
        uri: url,
        location: location,
        body: '',
      );
    }

    final body = await response
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(timeout);
    return _RawResponse(statusCode: response.statusCode, uri: url, body: body);
  }

  /// Like [_send], but follows redirects as a browser would.
  ///
  /// Used for the opening `GET /web/login?db=…`, which Odoo redirects to the
  /// same URL once it has set the session cookie for that database.
  Future<_RawResponse> _follow(
    String method,
    Uri url, {
    Map<String, String>? form,
  }) async {
    var response = await _send(method, url, form: form);
    var hops = 0;
    while (response.isRedirect) {
      if (++hops > _maxRedirects) {
        throw const TotpHandshakeUnsupported('too many redirects');
      }
      response = await _send('GET', response.location!);
    }
    return response;
  }

  /// Returns the rebased `Location` of [response], or null when it is not a
  /// redirect.
  Uri? _redirectTarget(HttpClientResponse response, Uri from) {
    const redirects = {
      HttpStatus.movedPermanently,
      HttpStatus.found,
      HttpStatus.seeOther,
      HttpStatus.temporaryRedirect,
      HttpStatus.permanentRedirect,
    };
    if (!redirects.contains(response.statusCode)) return null;
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null || location.isEmpty) return null;
    return _rebase(from.resolve(location));
  }

  /// Stores the cookies [response] sets.
  ///
  /// Parsed by hand because [HttpClientResponse.cookies] rejects attribute
  /// spellings some proxies emit, and that error would lose the session cookie
  /// in the same response.
  void _absorbCookies(HttpClientResponse response) {
    final headers = response.headers[HttpHeaders.setCookieHeader];
    if (headers == null) return;

    for (final header in headers) {
      final pair = header.split(';').first.trim();
      final separator = pair.indexOf('=');
      if (separator <= 0) continue;

      final name = pair.substring(0, separator).trim();
      // Never kept: with a trusted-device cookie `/web/login/totp` could skip
      // the code.
      if (name == _trustedDeviceCookie) continue;

      var value = pair.substring(separator + 1).trim();
      if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
        value = value.substring(1, value.length - 1);
      }
      if (value.isEmpty) {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }

  String _cookieHeader() =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static String _encodeForm(Map<String, String> form) => form.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}='
            '${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');

  /// Builds the URL of [path] on this server, with [query] when given.
  Uri _url(String path, [Map<String, String>? query]) {
    final url = _base.replace(path: _path(path));
    return query == null || query.isEmpty
        ? url
        : url.replace(queryParameters: query);
  }

  /// Keeps every hop on the address the user signed in to, taking only the path
  /// and query from the redirect.
  ///
  /// Odoo behind a reverse proxy often redirects to its internal host name, or
  /// to `http://` where the user came over `https://`. Following that would
  /// send the session cookie elsewhere and leave the app with a session for a
  /// host its RPC client never uses.
  Uri _rebase(Uri resolved) => _base.replace(
    path: _path(resolved.path),
    query: resolved.hasQuery ? resolved.query : null,
  );

  /// Re-applies the server's path prefix, since Odoo served under a sub-path
  /// still sends root-relative redirects.
  String _path(String path) {
    final prefix = _base.path;
    if (prefix.isEmpty || prefix == '/') return path;
    if (path == prefix || path.startsWith('$prefix/')) return path;
    return '$prefix$path';
  }

  bool _isTotpUrl(Uri url) => url.path.endsWith('/web/login/totp');

  bool _isLoginUrl(Uri url) =>
      url.path.endsWith('/web/login') || url.path.endsWith('/web/login/');

  bool _isDatabaseManagerUrl(Uri url) =>
      url.path.contains('/web/database/selector') ||
      url.path.contains('/web/database/manager');

  /// Whether [url] is where Odoo sends a fully signed-in user: the web client
  /// (`/web`, `/odoo` from version 18) or the portal landing page.
  ///
  /// An allowlist on purpose: an SSO step or a custom route must go to the
  /// WebView, not be taken for a completed sign-in.
  bool _isAuthenticatedLanding(Uri url) {
    final path = url.path;
    return path == '/web' ||
        path == '/web/' ||
        path == '/odoo' ||
        path == '/odoo/' ||
        path.startsWith('/web/login_successful') ||
        _path('/web') == path ||
        _path('/odoo') == path;
  }

  /// Parses the typed server URL, adding `https://` when it has no scheme.
  ///
  /// A path prefix (Odoo behind a proxy on a sub-path) is kept and re-applied
  /// by [_path].
  static Uri _parseBase(String serverUrl) {
    var url = serverUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return Uri.parse(url);
  }

  static final RegExp _csrfFieldPattern = RegExp(
    r'''name=["']csrf_token["'][^>]*?value=["']([^"']+)["']''',
    caseSensitive: false,
  );

  static final RegExp _csrfFieldReversedPattern = RegExp(
    r'''value=["']([^"']+)["'][^>]*?name=["']csrf_token["']''',
    caseSensitive: false,
  );

  static final RegExp _alertPattern = RegExp(
    r'''<(p|div)[^>]*class=["'][^"']*alert-danger[^"']*["'][^>]*>(.*?)</\1>''',
    caseSensitive: false,
    dotAll: true,
  );

  static final RegExp _tagPattern = RegExp(r'<[^>]*>');
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static String? _extractCsrfToken(String html) =>
      _csrfFieldPattern.firstMatch(html)?.group(1) ??
      _csrfFieldReversedPattern.firstMatch(html)?.group(1);

  static bool _looksLikeOdooLoginForm(String html) =>
      html.contains('name="login"') && html.contains('name="password"');

  static bool _isTotpForm(String html) => html.contains('name="totp_token"');

  /// Returns the text of Odoo's `alert-danger` block on one line, or null.
  static String? _extractAlert(String html) {
    final match = _alertPattern.firstMatch(html);
    if (match == null) return null;

    final text = _unescapeHtml(
      match.group(2) ?? '',
    ).replaceAll(_tagPattern, ' ').replaceAll(_whitespacePattern, ' ').trim();
    return text.isEmpty ? null : text;
  }

  static String _unescapeHtml(String value) => value
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&#34;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

  /// Asks Odoo what [sessionId] really is, through
  /// `/web/session/get_session_info`.
  ///
  /// Only this answer is authoritative: a cookie says nothing about whether the
  /// second factor was verified. Returns null when the call fails or has no
  /// result, which callers must treat as not signed in.
  static Future<Map<String, dynamic>?> fetchSessionInfo({
    required String serverUrl,
    required String sessionId,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(
        _parseBase(serverUrl).resolve('web/session/get_session_info'),
      );
      request.headers
        ..set(HttpHeaders.cookieHeader, '$_sessionCookie=$sessionId')
        ..set(HttpHeaders.contentTypeHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, DeviceUserAgent.value);
      request.write(
        jsonEncode({'jsonrpc': '2.0', 'method': 'call', 'params': {}}),
      );

      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(timeout);

      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['result'] is! Map) return null;
      return Map<String, dynamic>.from(decoded['result'] as Map);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// Thrown when the server's login is not the standard Odoo password and code
/// forms: a themed template without a CSRF field, or an SSO step.
///
/// The caller falls back to the WebView, which can drive whatever is served.
class TotpHandshakeUnsupported implements Exception {
  const TotpHandshakeUnsupported(this.reason);

  final String reason;

  @override
  String toString() => 'TotpHandshakeUnsupported: $reason';
}

/// What [OdooTotpHttpClient.begin] found once the password was accepted.
enum TotpHandshakeOutcome {
  /// Odoo holds a partial session and is waiting for the six-digit code.
  codeRequired,

  /// The server signed the user in with the password alone: two-factor is no
  /// longer required for this account.
  authenticated,

  /// The login/password pair was refused.
  credentialsRejected,
}

/// Result of [OdooTotpHttpClient.begin].
class TotpHandshake {
  const TotpHandshake._(this.outcome, {this.sessionId, this.message});

  final TotpHandshakeOutcome outcome;

  /// Set only for [TotpHandshakeOutcome.authenticated].
  final String? sessionId;

  /// Odoo's own wording, set only for
  /// [TotpHandshakeOutcome.credentialsRejected].
  final String? message;
}

/// What came back from submitting a code.
enum TotpSubmitOutcome {
  /// The code was accepted; [TotpSubmission.sessionId] is the live session.
  authenticated,

  /// The server refused the code (wrong, expired, or rate limited).
  codeRejected,

  /// The partial session behind this attempt is gone, so the password step
  /// has to be replayed before the code can be sent again. Not a wrong code.
  handshakeExpired,
}

/// Result of submitting a code.
class TotpSubmission {
  const TotpSubmission._(this.outcome, {this.sessionId, this.message});

  const TotpSubmission.authenticated(String sessionId)
    : this._(TotpSubmitOutcome.authenticated, sessionId: sessionId);

  const TotpSubmission.codeRejected(String message)
    : this._(TotpSubmitOutcome.codeRejected, message: message);

  const TotpSubmission.handshakeExpired()
    : this._(TotpSubmitOutcome.handshakeExpired);

  final TotpSubmitOutcome outcome;

  /// Set only for [TotpSubmitOutcome.authenticated].
  final String? sessionId;

  /// Set only for [TotpSubmitOutcome.codeRejected].
  final String? message;
}

/// A response read without following its redirect.
class _RawResponse {
  const _RawResponse({
    required this.statusCode,
    required this.uri,
    this.location,
    required this.body,
  });

  final int statusCode;

  /// The URL this response came from; after [_follow], the end of the redirect
  /// chain.
  final Uri uri;

  /// The resolved `Location`, or null when this was not a redirect.
  final Uri? location;

  /// Empty for redirects, which are never read.
  final String body;

  bool get isRedirect => location != null;
}
