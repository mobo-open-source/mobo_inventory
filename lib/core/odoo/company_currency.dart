import '../services/odoo_session_manager.dart';

/// The currency symbol of the active company, for amounts that come without a
/// currency of their own.
class CompanyCurrency {
  CompanyCurrency._();

  /// Symbols read so far, keyed `serverUrl|database|companyId`.
  static final Map<String, String> _byCompany = {};

  /// Returns the symbol, such as `€`, or null when it cannot be read.
  static Future<String?> symbol() async {
    final session = await OdooSessionManager.getCurrentSession();
    if (session == null) return null;
    final companyId = session.companyId;
    final key = '${session.serverUrl}|${session.database}|$companyId';
    final known = _byCompany[key];
    if (known != null) return known;

    try {
      final company = await _readField('res.company', companyId, 'currency_id');
      if (company is! List || company.isEmpty) return null;
      final symbol = await _readField('res.currency', company.first, 'symbol');
      if (symbol is! String || symbol.isEmpty) return null;
      return _byCompany[key] = symbol;
    } catch (_) {
      // The amount is shown without a symbol; the next call tries again.
      return null;
    }
  }

  static Future<dynamic> _readField(
    String model,
    dynamic id,
    String field,
  ) async {
    final rows = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'read',
      'args': [
        [id],
        [field],
      ],
      'kwargs': {},
    });
    return rows is List && rows.isNotEmpty ? (rows.first as Map)[field] : null;
  }
}
