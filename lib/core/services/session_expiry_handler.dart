import 'package:go_router/go_router.dart';
import 'odoo_session_manager.dart';
import 'session_service.dart';
import 'inventory_access_service.dart';
import '../routing/app_router.dart';
import '../routing/app_routes.dart';

/// Signs the user out when the server has ended their session, and opens the
/// server-setup screen with [SessionEndedException.userMessage].
///
/// The server ends a session when the user logs it out in Odoo (Preferences >
/// Devices), changes the password, or when `db_name` moves the server to
/// another database. The session must not be renewed with the saved password:
/// one the user ended in Odoo has to stay ended, as it does in the browser.
class SessionExpiryHandler {
  SessionExpiryHandler._();

  /// Registers the sign-out with [OdooSessionManager]. Call once at start-up.
  static void init() {
    OdooSessionManager.onSessionEnded = _signOut;
  }

  /// Signs out of the ended account only. The other saved accounts and the
  /// remembered server and database are kept. `AccountChangeListener` resets
  /// the account's providers when the session is cleared.
  static Future<void> _signOut() async {
    await SessionService.instance.endSessionKeepingAccounts();
    InventoryAccessService.setPendingSignOutMessage(
      SessionEndedException.userMessage,
    );

    final context = AppRouter.rootNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      context.goNamed(AppRoutes.serverSetup);
    }
  }
}
