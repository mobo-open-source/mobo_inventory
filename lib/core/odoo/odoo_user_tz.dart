import '../services/odoo_session_manager.dart';

/// The signed-in user's timezone (`res.users.tz`), which Odoo's web client
/// sends in the context of every request.
///
/// Odoo 16 to 19 bucket a datetime group-by (`date:day`, `date:month`, ...) in
/// the context's timezone, and in UTC without one, which puts a move done just
/// after local midnight on the day before. Odoo 20 falls back to the user's own
/// timezone, so sending it there changes nothing.
class OdooUserTz {
  OdooUserTz._();

  static const Duration _timeout = Duration(seconds: 30);

  /// One lookup per account, keyed `serverUrl|database|userId`.
  static final Map<String, Future<String?>> _byAccount = {};

  /// Returns the timezone, or null when the user has none or it cannot be read.
  /// Odoo then groups in UTC.
  static Future<String?> current() async {
    final session = await OdooSessionManager.getCurrentSession();
    if (session == null) return null;
    final uid = session.userId;
    final key = '${session.serverUrl}|${session.database}|$uid';
    // The limit matters: a request dropped by an account change never answers,
    // and would block every later call for that account.
    return _byAccount[key] ??= _read(uid).timeout(_timeout).catchError((
      Object _,
    ) {
      // Not cached, so the next call tries again.
      _byAccount.remove(key);
      return null;
    });
  }

  /// Forgets the timezones read so far, for when the user has changed theirs.
  static void clear() => _byAccount.clear();

  static Future<String?> _read(int uid) async {
    final rows = await OdooSessionManager.callKwWithCompany({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [uid],
      ],
      'kwargs': {
        'fields': ['tz'],
      },
    });
    if (rows is! List || rows.isEmpty || rows.first is! Map) return null;
    final tz = (rows.first as Map)['tz'];
    return tz is String && tz.isNotEmpty ? tz : null;
  }
}
