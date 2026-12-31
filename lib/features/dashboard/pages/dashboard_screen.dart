import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/dashboard_provider.dart';
import '../widgets/dashboard_stat_card.dart';
import '../widgets/recent_items_widget.dart';
import '../providers/last_opened_provider.dart';
import '../widgets/dashboard_greeting_card.dart';
import '../widgets/dashboard_stats_shimmer.dart';
import '../widgets/negative_quants_list.dart';
import '../widgets/today_activities_list.dart';
import '../widgets/operations_today_summary.dart';
import '../widgets/replenishment_needs_list.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/routing/refresh_on_tab_enter.dart';
import '../../profile/providers/profile_provider.dart';
import '../../company/providers/company_provider.dart';
import '../../replenishment/providers/replenishment_provider.dart';
import '../../../core/services/access_rights_service.dart';
import '../../../core/services/session_service.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../core/services/error_manager.dart';

/// The Dashboard tab: overview counts, recent items, stock alerts and
/// activities.
///
/// Shows only the sections the user may read in Odoo.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

/// Loads the sections, and reloads them when the tab opens or the company or
/// access rights change.
class _DashboardScreenState extends State<DashboardScreen>
    with RefreshOnTabEnter {
  /// Vertical gap between dashboard sections.
  static const double _sectionGap = 24;

  late final CompanyProvider _companyProvider;
  late final AccessRightsService _access;

  /// The company scope the dashboard last loaded for (see [_scopeOf]).
  String? _companyScope;

  /// Models the dashboard reads.
  static const List<String> _readModels = [
    'stock.warehouse',
    'stock.location',
    'stock.picking',
    'stock.quant',
    'mrp.production',
    'stock.warehouse.orderpoint',
  ];

  /// The [_readModels] the user may not read.
  Set<String> _unreadable = const {};

  @override
  int get tabBranch => AccessRightsService.dashboardBranch;

  /// Reloads every section, so records added in Odoo meanwhile show up.
  @override
  Future<void> onTabEntered() async =>
      _fetchData(context.read<DashboardProvider>());

  @override
  void initState() {
    super.initState();
    _companyProvider = context.read<CompanyProvider>();
    _companyScope = _scopeOf(_companyProvider);
    _companyProvider.addListener(_onCompanyChanged);
    _access = context.read<AccessRightsService>();
    _unreadable = _unreadableModels();
    _access.addListener(_onAccessChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<DashboardProvider>();
      _fetchData(provider);
    });
  }

  @override
  void dispose() {
    _companyProvider.removeListener(_onCompanyChanged);
    _access.removeListener(_onAccessChanged);
    super.dispose();
  }

  Set<String> _unreadableModels() => {
    for (final model in _readModels)
      if (!_access.can(model, 'read')) model,
  };

  /// Reloads when a model the user could not read becomes readable.
  ///
  /// Losing a right needs no reload: its cards are hidden on rebuild.
  void _onAccessChanged() {
    if (!mounted) return;
    final unreadable = _unreadableModels();
    final regained = _unreadable.difference(unreadable);
    _unreadable = unreadable;
    if (regained.isNotEmpty) context.read<DashboardProvider>().refreshAll();
  }

  /// The selected and allowed companies, or null while none is selected.
  static String? _scopeOf(CompanyProvider company) {
    final selected = company.selectedCompanyId;
    if (selected == null) return null;
    final allowed = [...company.selectedAllowedCompanyIds]..sort();
    return '$selected:${allowed.join(',')}';
  }

  /// Reloads everything once the company scope settles on a new value.
  ///
  /// Each call uses the company scope of the moment it is sent. After sign-in
  /// the company list may settle only after the first load has gone out, and
  /// opening the company picker can narrow the allowed companies. Either way
  /// the counts are for the old scope.
  void _onCompanyChanged() {
    if (!mounted) return;
    if (_companyProvider.isLoading || _companyProvider.isSwitching) return;
    final scope = _scopeOf(_companyProvider);
    if (scope == _companyScope) return;
    _companyScope = scope;
    if (scope == null) return;
    context.read<DashboardProvider>().refreshAll();
  }

  /// Loads every section and the user's profile.
  void _fetchData(DashboardProvider provider) {
    provider.fetchStats();
    provider.fetchRecentActivities(limit: 4);
    provider.fetchNegativeQuants(limit: 4);
    provider.fetchTodayActivities(limit: 4);
    provider.fetchTodayOperationsCounts();
    provider.fetchReplenishmentNeeds(limit: 4);
    context.read<ProfileProvider>().fetchUserProfile();
  }

  Future<void> _onRefresh() async {
    await Future.wait([
      context.read<DashboardProvider>().refreshAll(),
      _retryProfileAndCompany(),
    ]);
  }

  /// Reloads the app bar's profile, and the companies when none are loaded.
  ///
  /// Without this, a company list that failed to load at app start would leave
  /// the selector empty.
  Future<void> _retryProfileAndCompany() async {
    final profile = context.read<ProfileProvider>();
    final futures = <Future<void>>[profile.fetchUserProfile()];
    final company = context.read<CompanyProvider>();
    if (company.companies.isEmpty) {
      futures.add(company.initialize());
    }
    await Future.wait(futures);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    context.watch<SessionService>();
    // Rebuild when Odoo's answers about the user's rights arrive.
    context.watch<AccessRightsService>();

    return Consumer2<DashboardProvider, ProfileProvider>(
      builder: (context, provider, profile, child) {
        return Scaffold(
          body: RefreshIndicator(
            onRefresh: _onRefresh,
            color: theme.primaryColor,
            child: _buildBody(isDark, theme, provider, profile),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    bool isDark,
    ThemeData theme,
    DashboardProvider provider,
    ProfileProvider profile,
  ) {
    if (provider.error != null &&
        !provider.hasLoadedData &&
        !provider.isLoading) {
      final info = ErrorManager.analyzeError(provider.error!);
      final lottiePath = info.type == ErrorType.moduleNotInstalled
          ? 'assets/lotties/socialv no data.json'
          : 'assets/lotties/Error 404.json';

      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: EmptyState(
                title: info.title,
                subtitle: info.message,
                lottieAsset: lottiePath,
                actionLabel: 'Retry',
                onAction: () {
                  provider.fetchStats(forceRefresh: true);
                  _retryProfileAndCompany();
                },
              ),
            ),
          ),
        ],
      );
    }

    if (provider.isLoading || !provider.hasLoadedData) {
      // Nothing loaded and nothing on its way, e.g. after an account change.
      if (!provider.isLoading && provider.error == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fetchData(provider);
        });
      }

      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: DashboardGreetingCard(
              userName: profile.userData?['name']?.toString(),
              userAvatar: profile.userAvatarBase64,
              isLoading: true,
            ),
          ),
          SliverToBoxAdapter(child: const DashboardStatsShimmer()),
        ],
      );
    }

    // Each card is shown only to users who may read what it counts.
    final stats = provider.stats;
    final canReadPickings =
        stats.showPickings && _access.can('stock.picking', 'read');
    final statCards = <Widget>[
      if (stats.showWarehouses && _access.can('stock.warehouse', 'read'))
        DashboardStatCard(
          title: 'Total Warehouses',
          icon: HugeIcons.strokeRoundedWarehouse,
          count: stats.totalWarehouses.toString(),
          color: theme.primaryColor,
          subtitle: 'Manage your company warehouses',
          onTap: () => context.pushNamed(AppRoutes.warehouseList),
        ),
      if (stats.showLocations && _access.can('stock.location', 'read'))
        DashboardStatCard(
          title: 'Locations',
          icon: HugeIcons.strokeRoundedLocation01,
          count: stats.totalLocations.toString(),
          color: StatusColors.blue,
          subtitle: 'Manage warehouse locations',
          onTap: () => context.pushNamed(
            AppRoutes.locationList,
            extra: {'title': 'Locations'},
          ),
        ),
      if (canReadPickings) ...[
        DashboardStatCard(
          title: 'Delivery Orders',
          icon: HugeIcons.strokeRoundedDeliveryTruck01,
          count: stats.deliveryOrders.toString(),
          subtitle: 'To Process',
          color: StatusColors.orange,
          onTap: () => context.pushNamed(AppRoutes.deliveryList),
        ),
        DashboardStatCard(
          title: 'Receipts',
          icon: HugeIcons.strokeRoundedPackageReceive,
          count: stats.receipts.toString(),
          subtitle: 'To Process',
          color: StatusColors.green,
          onTap: () => context.pushNamed(AppRoutes.receiptList),
        ),
        DashboardStatCard(
          title: 'Internal Transfers',
          icon: HugeIcons.strokeRoundedArrowDataTransferHorizontal,
          count: stats.internalTransfers.toString(),
          subtitle: 'To Process',
          color: theme.primaryColor,
          onTap: () => context.pushNamed(AppRoutes.internalTransferList),
        ),
        // Kept apart from Delivery Orders, as in Odoo's Inventory Overview.
        if (stats.showPosOrders)
          DashboardStatCard(
            title: 'PoS Orders',
            icon: HugeIcons.strokeRoundedStore01,
            count: stats.posOrders.toString(),
            subtitle: 'To Process',
            color: StatusColors.blue,
            onTap: () => context.pushNamed(AppRoutes.posOrderList),
          ),
      ],
      if (stats.showManufacturing && _access.can('mrp.production', 'read'))
        DashboardStatCard(
          title: 'Manufacturing Orders',
          icon: HugeIcons.strokeRoundedFactory,
          count: stats.manufacturingOrders.toString(),
          subtitle: '${stats.readyToProduce} Ready',
          color: StatusColors.green,
          onTap: () => context.pushNamed(AppRoutes.manufacturingList),
        ),
    ];

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: DashboardGreetingCard(
            userName: profile.userData?['name']?.toString(),
            userAvatar: profile.userAvatarBase64,
            isLoading: profile.isLoading,
            isOffline:
                provider.error != null &&
                (provider.error!.toLowerCase().contains('offline') ||
                    provider.error!.toLowerCase().contains('no internet') ||
                    provider.error!.toLowerCase().contains('network')),
          ),
        ),

        if (statCards.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Business Overview',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DashboardStatCard.rows(statCards),
                ],
              ),
            ),
          ),

        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, _sectionGap, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Consumer<LastOpenedProvider>(
              builder: (context, lastOpenedProvider, _) {
                return RecentItemsWidget(
                  recentItems: lastOpenedProvider.items
                      .where((item) => item.canOpen(_access))
                      .toList(),
                  isLoading: false,
                  isDark: isDark,
                  onItemTap: (item) {
                    if (item.route == AppRoutes.replenishment) {
                      final searchQuery =
                          item.data?['initialSearchQuery'] as String?;
                      if (searchQuery != null) {
                        context.read<ReplenishmentProvider>().fetch(
                          searchQuery: searchQuery,
                          forceRefresh: true,
                        );
                      }

                      context.goNamed(AppRoutes.replenishment);
                    } else {
                      context.pushNamed(item.route, extra: item.data);
                    }
                  },
                );
              },
            ),
          ),
        ),

        if (canReadPickings)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, _sectionGap, 16, 0),
            sliver: SliverToBoxAdapter(
              child: OperationsTodaySummary(
                incomingCount: provider.incomingToday,
                outgoingCount: provider.outgoingToday,
                isLoading: provider.isLoadingOpsToday,
              ),
            ),
          ),

        if (_access.can('stock.warehouse.orderpoint', 'read'))
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, _sectionGap, 16, 0),
            sliver: SliverToBoxAdapter(
              child: ReplenishmentNeedsList(
                items: provider.replenishmentNeeds,
                isLoading: provider.isLoadingReplenishment,
                // A "See all" would open the Replenish tab, which not every
                // user can see.
                onSeeAll: null,
              ),
            ),
          ),

        if (_access.can('stock.quant', 'read'))
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, _sectionGap, 16, 0),
            sliver: SliverToBoxAdapter(
              child: NegativeQuantsList(
                items: provider.negativeQuants,
                isLoading: provider.isLoadingNegative,
                onSeeAll: null,
              ),
            ),
          ),

        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, _sectionGap, 16, 0),
          sliver: SliverToBoxAdapter(
            child: TodayActivitiesList(
              items: provider.todayActivities,
              isLoading: provider.isLoadingToday,
            ),
          ),
        ),

        const SliverPadding(padding: EdgeInsets.only(bottom: _sectionGap)),
      ],
    );
  }
}
