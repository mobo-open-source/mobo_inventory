import 'odoo_session_manager.dart';

/// Thrown when an account cannot be added or switched to because its server
/// lacks the Inventory module, so the caller can show the matching dialog.
class InventoryModuleMissingException implements Exception {
  const InventoryModuleMissingException();

  @override
  String toString() => InventoryAccessService.moduleMissingMessage;
}

/// Thrown when an account cannot be added or switched to because it is a portal
/// user, so the caller can say why.
class InventoryAccessDeniedException implements Exception {
  const InventoryAccessDeniedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Checks whether the signed-in user may use this app: the `stock` module must
/// be installed on the server, and the user must not be a portal or public
/// user.
///
/// Nothing is cached. Both checks ask the server about the current session on
/// every call, so an account is never judged by another one's answer.
class InventoryAccessService {
  static String? _pendingSignOutMessage;

  /// Keeps [message] for the server-setup screen to show after a forced
  /// sign-out.
  static void setPendingSignOutMessage(String message) {
    _pendingSignOutMessage = message;
  }

  /// Returns the message kept by [setPendingSignOutMessage] and clears it, so
  /// it is shown only once.
  static String? consumePendingSignOutMessage() {
    final message = _pendingSignOutMessage;
    _pendingSignOutMessage = null;
    return message;
  }

  /// Shown when a portal user is refused.
  static const String portalUserMessage =
      'Portal users cannot use this app. Please log in with an internal '
      'user account.';

  /// Shown when the server lacks the Inventory module.
  static const String moduleMissingMessage =
      'The required "Inventory" module is not installed on this server. '
      'Please contact your administrator to enable it.';

  /// The module every screen in this app depends on.
  static const List<String> requiredModules = ['stock'];

  /// Whether the module this app needs is installed on the server.
  ///
  /// Asks without a company first and then with the current one. Returns false
  /// only when both requests answer "not found". A failed request counts as
  /// installed, because portal users cannot read `ir.module.module` at all, and
  /// [isPortalUser] gives them the right message.
  Future<bool> isInventoryModuleInstalled() async {
    final domain = [
      ['name', 'in', requiredModules],
      ['state', '=', 'installed'],
    ];
    final checks = [
      () => OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'ir.module.module',
        'method': 'search_count',
        'args': [domain],
        'kwargs': const {},
      }),
      () => OdooSessionManager.callKwWithCompany({
        'model': 'ir.module.module',
        'method': 'search_count',
        'args': [domain],
        'kwargs': const {},
      }),
    ];

    bool sawRpcFailure = false;

    for (final check in checks) {
      try {
        final result = await check();
        if ((result is int ? result : 0) > 0) {
          return true;
        }
      } catch (_) {
        sawRpcFailure = true;
      }
    }

    if (sawRpcFailure) {
      return true;
    }

    return false;
  }

  /// Whether the current user is a portal or public user (`res.users.share`).
  ///
  /// Users may always read `share` on their own record in Odoo 17 to 19
  /// (`SELF_READABLE_FIELDS`), so it is reliable where a group lookup is not.
  ///
  /// Returns false when the request fails, so that a passing error never locks
  /// a user out. The check runs again on every login, switch and resume.
  Future<bool> isPortalUser() async {
    try {
      final session = await OdooSessionManager.getCurrentSession();
      final userId = session?.userId;
      if (userId == null) return false;

      final read = await OdooSessionManager.callKwWithCompany({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId],
          ['share'],
        ],
        'kwargs': const {},
      });
      if (read is List && read.isNotEmpty) {
        final row = read.first;
        if (row is Map && row['share'] == true) {
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
