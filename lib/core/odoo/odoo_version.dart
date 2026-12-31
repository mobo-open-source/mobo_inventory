import '../models/appsession.dart';
import '../services/odoo_session_manager.dart';

/// Finds the major version of the connected Odoo server.
///
/// The app talks to Odoo 16 through 20, which rename fields between releases.
/// Version-dependent decisions go through `OdooCompat`, never through checks
/// such as `serverVersion.contains("17")`, which misread every other release.
class OdooVersion {
  OdooVersion._();

  static const int minSupported = 16;
  static const int maxSupported = 20;

  /// Used when no session records a version and the server cannot be asked.
  static const int fallbackMajor = 18;

  /// Returns the major version in a server version string, or null.
  ///
  /// Takes the first run of digits, which covers `16.0`, `16.0+e`,
  /// `17.0-20240101` and the SaaS form `saas~16.3`.
  static int? parseMajor(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'null') return null;
    final match = RegExp(r'(\d+)').firstMatch(raw);
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    if (major == null || major <= 0) return null;
    return major;
  }

  /// Versions read from the server, by account key.
  static final Map<String, int> _resolved = {};

  /// Account key the request in [_discovery] is for.
  static String? _discoveryKey;

  /// The version request in flight, if any.
  static Future<int>? _discovery;

  static String _identityOf(AppSessionData s) =>
      '${s.serverUrl}|${s.database}|${s.userId}';

  /// Returns the major version of the active session's server.
  ///
  /// Taken from the session when it records one, else asked from the server,
  /// else [fallbackMajor].
  static Future<int> major() async {
    AppSessionData? session;
    try {
      session = await OdooSessionManager.getCurrentSession();
    } catch (_) {
      return fallbackMajor;
    }
    if (session == null) return fallbackMajor;

    final parsed = parseMajor(session.odooSession.serverVersion);
    if (parsed != null) return parsed;

    final cached = _resolved[_identityOf(session)];
    if (cached != null) return cached;

    return _discover(session);
  }

  /// Asks the server for its version, sharing one request between concurrent
  /// callers.
  ///
  /// The shared future must be cleared once it settles. A failed request
  /// answers [fallbackMajor], and keeping that would give every later caller
  /// the wrong field names for the rest of the session.
  static Future<int> _discover(AppSessionData session) {
    final key = _identityOf(session);
    final inFlight = _discovery;
    if (inFlight != null && _discoveryKey == key) return inFlight;

    // The limit matters: a request dropped by an account change never answers,
    // and would block every later call for that account.
    final future = _queryServerVersion(
      session,
    ).timeout(const Duration(seconds: 30), onTimeout: () => fallbackMajor);
    _discoveryKey = key;
    _discovery = future;
    future.whenComplete(() {
      if (identical(_discovery, future)) {
        _discovery = null;
        _discoveryKey = null;
      }
    });
    return future;
  }

  /// Reads the release from the version of the `base` module, such as
  /// `16.0.1.3`.
  ///
  /// Sent without a company context: the version belongs to the database, not
  /// to the selected company.
  static Future<int> _queryServerVersion(AppSessionData session) async {
    try {
      final result = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'ir.module.module',
        'method': 'search_read',
        'args': [
          [
            ['name', '=', 'base'],
          ],
          ['latest_version'],
        ],
        'kwargs': {'limit': 1},
      });

      if (result is List && result.isNotEmpty) {
        final raw = (result.first as Map)['latest_version'];
        final parsed = parseMajor(raw is String ? raw : null);
        if (parsed != null) {
          _resolved[_identityOf(session)] = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // Unanswered: use the fallback below.
    }
    return fallbackMajor;
  }

  /// Drops every version read from a server. Call on logout or account switch.
  static void reset() {
    _resolved.clear();
    _discoveryKey = null;
    _discovery = null;
  }
}
