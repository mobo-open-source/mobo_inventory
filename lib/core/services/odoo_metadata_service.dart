import 'odoo_session_manager.dart';
import 'connectivity_service.dart';

/// Tells which Odoo models exist on the connected server.
class OdooMetadataService {
  /// Definite answers by model name, kept until [reset].
  static final Map<String, bool> _modelCache = {};

  /// Whether [model] exists on the server.
  ///
  /// Asks `ir.model` first, then calls `fields_get` on the model itself, as the
  /// user may not be allowed to read `ir.model`. Only definite answers are
  /// cached. Connection errors are rethrown.
  ///
  /// Any other failure is ambiguous (access rights, an expired session, a
  /// passing server error). It must not be cached as missing, which would hide
  /// the feature until the next login. It counts as present, so that the real
  /// request shows its own error instead of an "install this app" message.
  static Future<bool> hasModel(String model) async {
    if (_modelCache.containsKey(model)) return _modelCache[model] ?? false;
    try {
      final res = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'ir.model',
        'method': 'search_count',
        'args': [
          [
            ['model', '=', model],
          ],
        ],
        'kwargs': const {},
      });
      final ok = (res is int ? res : 0) > 0;
      _modelCache[model] = ok;
      return ok;
    } catch (e) {
      if (e is NoInternetException || e is ServerUnreachableException) {
        rethrow;
      }

      try {
        final res = await OdooSessionManager.callKwWithCompany({
          'model': model,
          'method': 'fields_get',
          'args': [],
          'kwargs': {
            'attributes': ['string'],
          },
        });
        final ok = res is Map<String, dynamic> && res.isNotEmpty;
        _modelCache[model] = ok;
        return ok;
      } catch (e2) {
        if (e2 is NoInternetException || e2 is ServerUnreachableException) {
          rethrow;
        }

        final errStr = e2.toString().toLowerCase();
        final confirmedMissing =
            errStr.contains('invalid model name') ||
            errStr.contains("keyerror: '${model.toLowerCase()}'") ||
            errStr.contains('object has no attribute') ||
            (errStr.contains('model') &&
                (errStr.contains('does not exist') ||
                    errStr.contains('not found')));

        if (confirmedMissing) {
          _modelCache[model] = false;
          return false;
        }

        return true;
      }
    }
  }

  /// Forgets every answer. Call it when the server or account changes.
  static void reset() {
    _modelCache.clear();
  }
}
