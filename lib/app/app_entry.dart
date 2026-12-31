import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../shared/widgets/loaders/loading_indicator.dart';
import '../features/login/pages/server_setup_screen.dart';
import '../features/login/pages/app_lock_screen.dart';
import '../features/login/pages/login_layout.dart' show DatabaseExpiry;
import '../core/services/session_service.dart';
import '../core/services/odoo_session_manager.dart';
import '../core/services/biometric_context_service.dart';
import '../core/services/connectivity_service.dart';
import '../core/services/inventory_access_service.dart';
import '../core/utils/module_missing_dialog.dart';
import '../core/routing/app_routes.dart';

/// Decides where a launch lands: login, Get Started, the app lock or the
/// Dashboard.
class AppEntry extends StatefulWidget {
  /// True when the app lock has just been passed, so it is not asked for again.
  final bool skipBiometric;

  const AppEntry({super.key, this.skipBiometric = false});

  @override
  State<AppEntry> createState() => _AppEntryState();
}

/// Runs the launch checks once the session service is ready.
class _AppEntryState extends State<AppEntry> {
  Future<Map<String, dynamic>>? _postLoginFuture;
  bool _moduleDialogShown = false;

  @override
  void initState() {
    super.initState();

    ConnectivityService.instance.startMonitoring();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SessionService>().initialize();
    });
  }

  /// Validates the stored session and reads the launch flags.
  ///
  /// Signs the account out when its database has expired, the Inventory module
  /// is missing or the user is a portal user. Every check fails open on RPC
  /// errors, so being offline never signs anyone out.
  Future<Map<String, dynamic>> _checkInitialStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final hasSeenGetStarted = prefs.getBool('hasSeenGetStarted') ?? false;
    final biometricEnabled = prefs.getBool('biometric_enabled') ?? false;

    bool sessionValid = await OdooSessionManager.isSessionValid();
    bool moduleMissingOnResume = false;

    if (sessionValid && await DatabaseExpiry.isCurrentSessionExpired()) {
      await OdooSessionManager.logout();
      sessionValid = false;
      InventoryAccessService.setPendingSignOutMessage(DatabaseExpiry.message);
    }

    // The expiry check is the first request of the launch. If the server had
    // ended the session, that request has already signed the account out.
    if (sessionValid && !await OdooSessionManager.isSessionValid()) {
      sessionValid = false;
    }

    if (sessionValid) {
      // Checked on every launch: Inventory may have been uninstalled, or the
      // user turned into a portal user, since the last sign-in.
      final accessService = InventoryAccessService();
      final inventoryInstalled = await accessService
          .isInventoryModuleInstalled();
      final isPortalUser = inventoryInstalled
          ? await accessService.isPortalUser()
          : false;

      if (!inventoryInstalled || isPortalUser) {
        // Signed out here rather than by the dialog's button, or every later
        // launch would fail the same way. The saved account list is kept.
        await OdooSessionManager.logout();
        sessionValid = false;
        if (!inventoryInstalled) {
          moduleMissingOnResume = true;
        } else {
          InventoryAccessService.setPendingSignOutMessage(
            InventoryAccessService.portalUserMessage,
          );
        }
      }
    }

    return {
      'sessionValid': sessionValid,
      'biometricEnabled': biometricEnabled,
      'hasSeenGetStarted': hasSeenGetStarted,
      'moduleMissingOnResume': moduleMissingOnResume,
    };
  }

  @override
  Widget build(BuildContext context) {
    final sessionService = context.watch<SessionService>();

    if (!sessionService.isInitialized) {
      return const Scaffold(body: Center(child: LoadingIndicator()));
    }

    _postLoginFuture ??= _checkInitialStatus();

    return FutureBuilder<Map<String, dynamic>>(
      future: _postLoginFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: LoadingIndicator()));
        }

        if (snapshot.hasError || snapshot.data == null) {
          return const PopScope(canPop: false, child: ServerSetupScreen());
        }

        final hasSeenGetStarted = snapshot.data!['hasSeenGetStarted'] as bool;
        final sessionValid = snapshot.data!['sessionValid'] as bool;
        final biometricEnabled = snapshot.data!['biometricEnabled'] as bool;
        final moduleMissingOnResume =
            snapshot.data!['moduleMissingOnResume'] as bool? ?? false;

        // The account is already signed out; the dialog only says why. Checked
        // before the no-session branch, which shows the login screen silently.
        if (moduleMissingOnResume) {
          if (!_moduleDialogShown) {
            _moduleDialogShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) showModuleMissingDialog(context, actionLabel: 'OK');
            });
          }
          return const PopScope(canPop: false, child: ServerSetupScreen());
        }

        if (!hasSeenGetStarted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.goNamed(AppRoutes.getStarted);
            }
          });
          return const Scaffold(body: Center(child: LoadingIndicator()));
        }

        if (!sessionService.hasValidSession || !sessionValid) {
          if (_postLoginFuture != null && !sessionService.hasValidSession) {
            _postLoginFuture = null;
          }
          return const PopScope(canPop: false, child: ServerSetupScreen());
        }

        final biometricContext = BiometricContextService();
        final shouldSkipBiometric =
            widget.skipBiometric || biometricContext.shouldSkipBiometric;

        if (biometricEnabled && !shouldSkipBiometric) {
          return PopScope(
            canPop: false,
            child: AppLockScreen(
              onAuthenticationSuccess: () {
                if (!mounted) return;
                context.goNamed(AppRoutes.app, extra: {'skipBiometric': true});
              },
            ),
          );
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.goNamed(AppRoutes.dashboard);
            }
          });
          return const Scaffold(body: Center(child: LoadingIndicator()));
        }
      },
    );
  }
}
