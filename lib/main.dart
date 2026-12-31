import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'features/inventory/providers/inventory_product_provider.dart';
import 'features/dashboard/providers/dashboard_provider.dart';
import 'features/dashboard/providers/last_opened_provider.dart';
import 'features/settings/providers/settings_provider.dart';
import 'features/profile/providers/profile_provider.dart';
import 'features/transfer/providers/transfer_provider.dart';
import 'features/adjustment/providers/adjustment_provider.dart';
import 'features/move_history/providers/move_history_provider.dart';
import 'features/company/providers/company_provider.dart';
import 'features/replenishment/providers/replenishment_provider.dart';
import 'core/theme/theme_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/services/session_service.dart';
import 'core/services/access_rights_service.dart';
import 'core/services/device_user_agent.dart';
import 'core/services/session_expiry_handler.dart';
import 'shared/widgets/connectivity_listener_widget.dart';
import 'core/routing/app_router.dart';
import 'app/account_change_listener.dart';

/// Key of the root navigator, for services that have no [BuildContext] of their
/// own, such as `ReviewService`.
final GlobalKey<NavigatorState> navigatorKey = AppRouter.rootNavigatorKey;

/// Shows snack bars from code that has no [BuildContext] of its own.
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Notifies subscribers when a route covers or uncovers them.
final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

/// Prepares the user agent and the session-expiry handler, then runs the app
/// with its app-wide providers.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before the first request, so Odoo's Devices list names this phone.
  await DeviceUserAgent.init();
  SessionExpiryHandler.init();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AccessRightsService>.value(
          value: AccessRightsService.instance,
        ),
        ChangeNotifierProvider(create: (_) => InventoryProductProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => ProfileProvider()),
        ChangeNotifierProvider(create: (_) => TransferProvider()),
        ChangeNotifierProvider(create: (_) => AdjustmentProvider()),
        ChangeNotifierProvider(create: (_) => MoveHistoryProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => CompanyProvider()..initialize()),
        ChangeNotifierProvider(create: (_) => ReplenishmentProvider()),
        ChangeNotifierProvider(create: (_) => LastOpenedProvider()),
        ChangeNotifierProvider<SessionService>.value(
          value: SessionService.instance,
        ),
      ],
      child: const MyApp(),
    ),
  );
}

/// Root widget: theme, routing, connectivity monitoring and the reset of
/// account data when the signed-in account changes.
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AccountChangeListener(
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return ConnectivityListenerWidget(
            child: MaterialApp.router(
              scaffoldMessengerKey: scaffoldMessengerKey,
              debugShowCheckedModeBanner: false,
              title: 'Mobo Inv App',
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeProvider.themeMode,
              routerConfig: AppRouter.build(),
            ),
          );
        },
      ),
    );
  }
}
