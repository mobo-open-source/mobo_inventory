import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../shared/widgets/shared_bottom_nav_bar.dart';
import '../shared/widgets/global_network_banner.dart';
import '../shared/widgets/layout/collapsible_header_layout.dart';
import '../core/services/access_rights_service.dart';
import '../features/profile/providers/profile_provider.dart';
import '../core/services/connectivity_service.dart';
import '../core/services/odoo_session_manager.dart';
import '../core/routing/app_routes.dart';
import '../core/routing/refresh_on_tab_enter.dart';
import '../shared/widgets/app_bar_profile_actions.dart';
import '../shared/widgets/dialogs/app_update_alert.dart';
import '../core/services/review_service.dart';
import '../main.dart';

/// Frame of the signed-in app: app bar, network banner and bottom navigation
/// around the tab screens.
class MainShell extends StatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainShell({super.key, required this.navigationShell});

  @override
  State<MainShell> createState() => _MainShellState();
}

/// Keeps the open tab within the user's access rights, and checks the session
/// again when the app returns to the foreground.
class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  /// App bar titles, indexed by shell branch: the same indices as
  /// [AccessRightsService]'s branch constants, whichever tabs are visible.
  static const List<String> _titles = [
    'Dashboard',
    'Inventory',
    'Transfer',
    'Replenishment',
    'History',
  ];

  /// App bar height on a short (landscape phone) screen; the default 56
  /// elsewhere.
  static const double _compactToolbarHeight = 48;

  final AccessRightsService _access = AccessRightsService.instance;

  /// Whether a move to an allowed branch is waiting for the end of the frame.
  bool _branchFixScheduled = false;

  /// Set when the app goes to the background, so coming back asks the server
  /// once whether the session still holds.
  bool _wasPaused = false;

  @override
  void initState() {
    super.initState();
    assert(_titles.length == AccessRightsService.branchCount);

    WidgetsBinding.instance.addObserver(this);
    _access.addListener(_onAccessChanged);
    _keepOnAllowedBranch();

    OdooSessionManager.getCurrentSession().then((session) {
      ConnectivityService.instance.setCurrentServerUrl(session?.serverUrl);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ProfileProvider>().fetchUserProfile();
      }
      _access.ensureLoaded();

      // Leaves the first screen time to settle before a rating prompt.
      Future.delayed(const Duration(seconds: 3), () {
        ReviewService().trackAppOpen();

        // The shell may be gone by then, so the root navigator's context is
        // used.
        final targetContext = navigatorKey.currentContext;
        if (targetContext != null && targetContext.mounted) {
          ReviewService().checkAndShowRating(targetContext);
        }
      });
    });
  }

  @override
  void didUpdateWidget(covariant MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Navigation (a dashboard card, a deep link) may land on a hidden tab.
    _keepOnAllowedBranch();

    // Reloads the opened tab, so records added in Odoo show up. After the
    // frame: the reload notifies listeners, which must not happen in a build.
    final opened = widget.navigationShell.currentIndex;
    if (opened != oldWidget.navigationShell.currentIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        TabEnterNotifier.instance.entered(opened);
      });
    }
  }

  @override
  void dispose() {
    _access.removeListener(_onAccessChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Rebuilds the tabs when the user's access rights change.
  void _onAccessChanged() {
    if (!mounted) return;
    setState(() {});
    _keepOnAllowedBranch();
  }

  /// Moves to the first allowed branch when the user's access rights no longer
  /// allow the current one. The Dashboard is always allowed.
  ///
  /// Runs after the frame: switching branches notifies the router, which must
  /// not happen during a build.
  void _keepOnAllowedBranch() {
    if (_branchFixScheduled) return;
    final current = widget.navigationShell.currentIndex;
    if (AccessRightsService.resolveBranch(current, _access.visibleBranches) ==
        current) {
      return;
    }
    _branchFixScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _branchFixScheduled = false;
      if (!mounted) return;
      final now = widget.navigationShell.currentIndex;
      final target = AccessRightsService.resolveBranch(
        now,
        _access.visibleBranches,
      );
      if (target != now) widget.navigationShell.goBranch(target);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused) _wasPaused = true;
    if (state == AppLifecycleState.resumed) {
      if (_wasPaused) {
        _wasPaused = false;
        // The device may have been logged out in Odoo meanwhile.
        unawaited(OdooSessionManager.verifySession());
      }
      _validateSession();
      // Picks up access rights changed in Odoo while the app was away.
      _access.refresh();
      if (mounted) {
        context.read<ProfileProvider>().fetchUserProfile();
      }
    }
  }

  /// Opens the server-setup screen when no account is signed in any more.
  Future<void> _validateSession() async {
    try {
      final isValid = await OdooSessionManager.isSessionValid();
      if (!isValid && mounted) {
        context.goNamed(AppRoutes.serverSetup);
      }
    } catch (_) {
      // Unreadable prefs: keep the current session rather than sign out.
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    final selectedIndex = widget.navigationShell.currentIndex;
    final title = _titles[selectedIndex];
    final isReplenishment =
        selectedIndex == AccessRightsService.replenishmentBranch;
    final visibleBranches = _access.visibleBranches;
    final compact = isCompactHeight(context);

    // The update check sits on the shell rather than above the navigator: the
    // shell opens on the Dashboard only after sign-in and the app lock, so the
    // dialog never covers either.
    return BackToDashboardScope(
      navigationShell: widget.navigationShell,
      child: AppUpdateAlert(
        child: Scaffold(
          appBar: isReplenishment
              ? null
              : AppBar(
                  automaticallyImplyLeading: false,
                  toolbarHeight: compact ? _compactToolbarHeight : null,
                  title: Text(
                    title,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  actions: const [AppBarProfileActions()],
                  backgroundColor: theme.scaffoldBackgroundColor,
                  foregroundColor: theme.primaryColor,
                  elevation: 0,
                  centerTitle: false,
                  surfaceTintColor: Colors.transparent,
                ),
          body: widget.navigationShell,
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GlobalNetworkBanner(),
              // A bar with Dashboard alone would offer nothing to switch to.
              if (visibleBranches.length > 1)
                SharedBottomNavBar(
                  navigationShell: widget.navigationShell,
                  visibleBranches: visibleBranches,
                  compact: compact,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Makes Back return to the Dashboard from any other tab instead of closing the
/// app, as switching tabs leaves nothing on the back stack.
///
/// A page opened inside a tab is popped first: go_router asks the tab's own
/// navigator before this one.
class BackToDashboardScope extends StatelessWidget {
  const BackToDashboardScope({
    super.key,
    required this.navigationShell,
    required this.child,
  });

  final StatefulNavigationShell navigationShell;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          navigationShell.currentIndex == AccessRightsService.dashboardBranch,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        navigationShell.goBranch(AccessRightsService.dashboardBranch);
      },
      child: child,
    );
  }
}
