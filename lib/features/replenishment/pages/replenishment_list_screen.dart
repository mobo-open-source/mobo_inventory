import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/routing/refresh_on_tab_enter.dart';
import '../../../core/services/access_rights_service.dart';
import '../models/replenishment_orderpoint.dart';
import '../providers/replenishment_provider.dart';
import '../services/replenishment_service.dart';
import '../utils/replenishment_error.dart';
import '../../../shared/widgets/mobo/mobo_button.dart';
import '../../dashboard/providers/last_opened_provider.dart';
import '../widgets/replenishment_list_tile.dart';
import '../widgets/edit_orderpoint_values_sheet.dart';
import '../../../shared/widgets/filters/premium_filter_bottom_sheet.dart';
import '../../../shared/widgets/pagination/pagination_controls.dart';
import '../../../shared/widgets/loaders/list_shimmer.dart';
import '../../../shared/widgets/snackbars/custom_snackbar.dart';
import '../widgets/snooze_bottom_sheet.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/filters/active_filters_badge.dart';
import '../../../shared/widgets/filters/group_by_pill.dart';
import '../../../shared/widgets/layout/collapsible_header_layout.dart';
import '../../../shared/widgets/search/mobo_search_filter_bar.dart';
import '../../../core/utils/debouncer.dart';
import '../../../core/services/haptics_service.dart';

import '../../../shared/widgets/app_bar_profile_actions.dart';
import '../../../core/services/error_manager.dart';
import '../../../core/theme/app_theme.dart';

/// Replenishment list: reordering rules with search, filters and grouping.
///
/// Rules can be ordered, automated, snoozed and edited from the list.
class ReplenishmentListScreen extends StatefulWidget {
  /// The search to open with, instead of the one the provider holds.
  final String? initialSearchQuery;

  const ReplenishmentListScreen({super.key, this.initialSearchQuery});

  @override
  State<ReplenishmentListScreen> createState() =>
      _ReplenishmentListScreenState();
}

/// Holds the search box and which groups are open.
class _ReplenishmentListScreenState extends State<ReplenishmentListScreen>
    with RefreshOnTabEnter {
  late final TextEditingController _searchController;
  final Debouncer _searchDebouncer = Debouncer(milliseconds: 500);

  final Map<String, bool> _expandedGroups = {};
  bool _allGroupsExpanded = false;
  @override
  int get tabBranch => AccessRightsService.replenishmentBranch;

  /// Picks up orderpoints changed in Odoo since the last visit, keeping the
  /// search and the filters.
  @override
  Future<void> onTabEntered() =>
      context.read<ReplenishmentProvider>().fetch(syncShortages: true);

  @override
  void initState() {
    super.initState();

    // The provider may already hold a search; the box must match the list.
    _searchController = TextEditingController(
      text:
          widget.initialSearchQuery ??
          context.read<ReplenishmentProvider>().searchQuery,
    );
    _searchController.addListener(_onSearchChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<ReplenishmentProvider>();
      _fetchData(provider);
    });
  }

  /// Loads the initial search, or the whole list when the provider holds no
  /// items.
  void _fetchData(ReplenishmentProvider provider) {
    if (widget.initialSearchQuery != null) {
      provider.fetch(
        searchQuery: widget.initialSearchQuery,
        forceRefresh: true,
      );
    } else if (provider.items.isEmpty && !provider.isLoading) {
      provider.fetch(syncShortages: true);
    }
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _searchDebouncer.run(() {
      if (!mounted) return;
      context.read<ReplenishmentProvider>().fetch(
        searchQuery: _searchController.text.trim(),
        forceRefresh: true,
      );
      HapticsService.light();
    });
  }

  bool _hasActiveFilter(ReplenishmentProvider provider) {
    return provider.isGrouped || _activeFilterCount(provider) > 0;
  }

  /// Opens the edit sheet for [item] and saves the result.
  Future<void> _edit(ReplenishmentOrderpoint item) async {
    context.read<LastOpenedProvider>().trackReplenishmentAccess(
      replenishmentId: item.id.toString(),
      productName: item.productName,
      locationName: item.locationName,
      data: item.toJson(),
    );

    final provider = context.read<ReplenishmentProvider>();
    final res = await EditOrderpointValuesSheet.show(
      context,
      initialMin: item.minQty,
      initialMax: item.maxQty,
      initialToOrder: item.toOrder,
      initialLocationId: item.locationId,
      initialLocationName: item.locationName,
      loadLocations: () => provider.fetchLocations(companyId: item.companyId),
    );
    if (res == null || !mounted) return;
    try {
      await provider.updateOrderpointValues(
        id: item.id,
        minQty: res.minQty,
        maxQty: res.maxQty,
        manualToOrderQty: res.manualToOrderQty,
        locationId: res.locationId,
      );
      if (!mounted) return;
      CustomSnackbar.showSuccess(context, 'Saved changes');
    } catch (err) {
      // Odoo refuses a location that already has a rule for this product.
      if (mounted) {
        CustomSnackbar.showError(
          context,
          'Failed to save: ${ReplenishmentError.from(err).message}',
        );
      }
    }
  }

  Widget _tile(ReplenishmentOrderpoint item, bool isDark) {
    return ReplenishmentListTile(
      item: item,
      isDark: isDark,
      onOrder: () => _order(item),
      onAutomate: () => _automate(item),
      onSnooze: () => _snooze(item),
      onEdit: () => _edit(item),
    );
  }

  /// Reloads the list, bringing Odoo's default filters back when none is on.
  Future<void> _refresh() async {
    final provider = context.read<ReplenishmentProvider>();
    provider.restoreDefaultFilters();
    await provider.fetch(forceRefresh: true, syncShortages: true);
  }

  /// Odoo's "Order" button for one orderpoint.
  Future<void> _order(ReplenishmentOrderpoint item) =>
      _runReplenishment(item, automate: false);

  /// Odoo's "Automate" button: switches the orderpoint to automatic and orders
  /// at once.
  Future<void> _automate(ReplenishmentOrderpoint item) =>
      _runReplenishment(item, automate: true);

  /// Orders [item], shows the outcome and reloads the list.
  ///
  /// The list is reloaded after a failure too.
  Future<void> _runReplenishment(
    ReplenishmentOrderpoint item, {
    required bool automate,
  }) async {
    final provider = context.read<ReplenishmentProvider>();
    final productLabel = item.productName.isNotEmpty
        ? item.productName
        : 'item #${item.id}';

    try {
      final orderName = automate
          ? await provider.actionReplenishAuto(ids: [item.id])
          : await provider.actionReplenish(ids: [item.id]);
      if (!mounted) return;

      final done = automate
          ? 'Replenishment automated for $productLabel'
          : 'Replenishment ordered for $productLabel';
      CustomSnackbar.showSuccess(
        context,
        orderName != null ? '$done — $orderName created' : done,
      );
    } catch (err) {
      if (!mounted) return;
      await _showReplenishmentError(ReplenishmentError.from(err));
    } finally {
      // Odoo recomputes the quantities and may delete the orderpoint. A stale
      // "To Order" figure would invite a second, duplicate order.
      if (mounted) await provider.fetch(forceRefresh: true);
    }
  }

  /// Odoo's "Snooze" button: hides the orderpoint until the date the user
  /// picks.
  Future<void> _snooze(ReplenishmentOrderpoint item) async {
    final res = await SnoozeBottomSheet.show(context);
    if (res == null || !mounted) return;

    final provider = context.read<ReplenishmentProvider>();
    try {
      final until = await provider.snoozeOrderpoints(
        ids: [item.id],
        predefinedDate: res.predefinedDate,
        customDate: res.customDate,
      );
      if (!mounted) return;
      final date =
          '${until.year}-${until.month.toString().padLeft(2, '0')}-'
          '${until.day.toString().padLeft(2, '0')}';
      CustomSnackbar.showSuccess(context, 'Snoozed until $date');
    } catch (err) {
      if (!mounted) return;
      await _showReplenishmentError(
        ReplenishmentError.from(err),
        title: 'Cannot Snooze',
      );
    } finally {
      if (mounted) await provider.fetch(forceRefresh: true);
    }
  }

  /// Shows Odoo's own reason for a failure, such as a missing route or vendor.
  ///
  /// A dialog, as the reason can be too long for a snackbar.
  Future<void> _showReplenishmentError(
    ReplenishmentError error, {
    String title = 'Cannot Replenish',
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        elevation: 0,
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 30),
        title: Row(
          children: [
            const Icon(Icons.error_outline, color: StatusColors.red, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Text(
            error.message,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: isDark ? Colors.grey[300] : Colors.black87,
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          MoboButton.filled(
            label: 'OK',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        ],
      ),
    );
  }

  /// Group-by options, as orderpoint field to label.
  static const Map<String, String> _groupByLabels = {
    'warehouse_id': 'Warehouse',
    'location_id': 'Location',
    'product_id': 'Product',
    'product_category_id': 'Category',
  };

  static const Map<String, String> _groupBySubtitles = {
    'warehouse_id': 'Group by warehouse',
    'location_id': 'Group by stock location',
    'product_id': 'Group by product',
    'product_category_id': 'Group by product category',
  };

  void _showFilterBottomSheet() {
    final provider = context.read<ReplenishmentProvider>();

    // Odoo's Trigger side panel: one choice, on top of the filters.
    final panel = provider.panelTrigger;
    final panelGroup = FilterGroup(
      title: 'Trigger',
      singleSelect: true,
      options: [
        FilterOption(title: 'All', value: panel == null),
        FilterOption(title: 'Auto', value: panel == 'auto'),
        FilterOption(title: 'Manual', value: panel == 'manual'),
      ],
    );

    // Odoo's Filters menu: Manual and Automatic are alternatives, the other
    // sections narrow each other.
    final filterSections = [
      FilterGroup(
        title: '',
        id: 'odoo_trigger',
        options: [
          FilterOption(
            title: 'Manual',
            value: provider.triggers.contains('manual'),
          ),
          FilterOption(
            title: 'Automatic',
            value: provider.triggers.contains('auto'),
          ),
        ],
      ),
      FilterGroup(
        title: '',
        id: 'odoo_reorder',
        options: [FilterOption(title: 'To Reorder', value: provider.toReorder)],
      ),
      FilterGroup(
        title: '',
        id: 'odoo_snoozed',
        options: [
          FilterOption(title: 'Not Snoozed', value: provider.notSnoozed),
        ],
      ),
      FilterGroup(
        title: '',
        id: 'odoo_archived',
        options: [FilterOption(title: 'Archived', value: provider.archived)],
      ),
    ];

    final groupByGroup = FilterGroup(
      title: 'Group By',
      options: _groupByLabels.entries
          .map(
            (e) => FilterOption(
              title: e.value,
              subtitle: _groupBySubtitles[e.key],
              value: provider.selectedGroupBy == e.key,
            ),
          )
          .toList(),
    );

    PremiumFilterBottomSheet.show(
      context: context,
      title: 'Filter & Group By',
      filterGroups: [panelGroup, ...filterSections],
      groupByOptions: [groupByGroup],
      onApply: (values) {
        final triggers = {
          if (values['odoo_trigger_manual'] == true) 'manual',
          if (values['odoo_trigger_automatic'] == true) 'auto',
        };
        final panelTrigger = values['trigger_manual'] == true
            ? 'manual'
            : values['trigger_auto'] == true
            ? 'auto'
            : null;

        String? groupBy;
        for (final e in _groupByLabels.entries) {
          if (values['group_by_${e.value.toLowerCase()}'] == true) {
            groupBy = e.key;
          }
        }

        _expandedGroups.clear();
        _allGroupsExpanded = false;
        provider.applyFilters(
          notSnoozed: values['odoo_snoozed_not_snoozed'] == true,
          toReorder: values['odoo_reorder_to_reorder'] == true,
          triggers: triggers,
          panelTrigger: panelTrigger,
          clearPanelTrigger: panelTrigger == null,
          archived: values['odoo_archived_archived'] == true,
          groupBy: groupBy,
        );
      },
    );
  }

  /// The screen's own title bar, as the shell shows none on this tab.
  ///
  /// With [inHeader] it is part of the scrolling header of a short screen. The
  /// body's [SafeArea] already clears the status bar there, and the bar must
  /// not tint itself as "scrolled under" when the list scrolls.
  AppBar _buildAppBar(bool isDark, ThemeData theme, {bool inHeader = false}) {
    return AppBar(
      primary: !inHeader,
      notificationPredicate: inHeader
          ? (_) => false
          : defaultScrollNotificationPredicate,
      // Matches the shell's app bar, which is shorter in landscape.
      toolbarHeight: isCompactHeight(context) ? 48 : null,
      automaticallyImplyLeading: false,
      title: Text(
        'Replenishment',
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    final compact = isCompactHeight(context);

    return Consumer<ReplenishmentProvider>(
      builder: (context, provider, _) => Scaffold(
        backgroundColor: Colors.transparent,
        // On a short screen the title bar is part of the scrolling header.
        appBar: compact ? null : _buildAppBar(isDark, theme),
        // Keeps the list below the status bar when there is no app bar.
        body: SafeArea(
          left: false,
          right: false,
          bottom: false,
          child: CollapsibleHeaderLayout(
            header: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (compact) _buildAppBar(isDark, theme, inHeader: true),
                Container(
                  padding: const EdgeInsets.all(16),
                  color: theme.scaffoldBackgroundColor,
                  child: MoboSearchFilterBar(
                    controller: _searchController,
                    hintText: 'Search replenishment...',
                    hasActiveFilter: _hasActiveFilter(provider),
                    onFilterTap: _showFilterBottomSheet,
                    onChanged: (_) => setState(() {}),
                  ),
                ),

                Consumer<ReplenishmentProvider>(
                  builder: (context, provider, _) {
                    return Container(
                      // The space below keeps cards from touching the pills as
                      // they scroll under this row.
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      color: theme.scaffoldBackgroundColor,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildActiveFiltersBadge(provider, theme),
                                  if (provider.selectedGroupBy != null) ...[
                                    const SizedBox(width: 8),
                                    _buildGroupByPill(provider, theme),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          // A grouped list shows its group count, not a page
                          // range.
                          if (provider.isGrouped) ...[
                            if (provider.groups.isNotEmpty)
                              PaginationControls(
                                canGoToPreviousPage: false,
                                canGoToNextPage: false,
                                onPreviousPage: () {},
                                onNextPage: () {},
                                paginationText: PaginationControls.groupsText(
                                  provider.groups.length,
                                ),
                                isDark: isDark,
                                theme: theme,
                              ),
                          ] else if (provider.items.isNotEmpty &&
                              !provider.isLoading)
                            PaginationControls(
                              canGoToPreviousPage: provider.canGoToPreviousPage,
                              canGoToNextPage: provider.canGoToNextPage,
                              onPreviousPage: () => provider.goToPreviousPage(),
                              onNextPage: () => provider.goToNextPage(),
                              paginationText: provider.getPaginationText(),
                              isDark: isDark,
                              theme: theme,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),

            body: Consumer<ReplenishmentProvider>(
              builder: (context, provider, _) {
                if (!provider.isLoading &&
                    !provider.hasLoadedOnce &&
                    provider.error == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _fetchData(provider);
                  });
                }

                if (!provider.hasLoadedOnce && provider.isEmpty) {
                  return ListShimmer.buildListShimmer(
                    context,
                    itemCount: 8,
                    type: ShimmerType.standard,
                  );
                }

                if (provider.isLoading && provider.isEmpty) {
                  return ListShimmer.buildListShimmer(
                    context,
                    itemCount: 8,
                    type: ShimmerType.standard,
                  );
                }

                if (provider.error != null && provider.isEmpty) {
                  final info = ErrorManager.analyzeError(provider.error!);
                  final lottiePath = info.type == ErrorType.moduleNotInstalled
                      ? 'assets/lotties/socialv no data.json'
                      : 'assets/lotties/Error 404.json';

                  return RefreshIndicator(
                    onRefresh: () => _refresh(),
                    child: ListView(
                      children: [
                        const SizedBox(height: 48),
                        EmptyState(
                          title: info.title,
                          subtitle: info.message,
                          lottieAsset: lottiePath,
                          actionLabel: 'Retry',
                          onAction: () => _refresh(),
                        ),
                      ],
                    ),
                  );
                }

                if (provider.isEmpty && provider.hasLoadedOnce) {
                  final hasActiveFilters = _hasActiveFilter(provider);
                  return ListView(
                    children: [
                      const SizedBox(height: 48),
                      hasActiveFilters
                          ? EmptyState(
                              title: 'No results found',
                              subtitle:
                                  'Try adjusting your filters or group by',
                              lottieAsset: 'assets/lotties/empty ghost.json',
                              actionLabel: 'Clear All Filters',
                              onAction: () async {
                                _searchController.removeListener(
                                  _onSearchChanged,
                                );
                                _searchController.clear();
                                _searchController.addListener(_onSearchChanged);
                                _expandedGroups.clear();
                                _allGroupsExpanded = false;
                                provider.clearFilters();
                                await provider.fetch(forceRefresh: true);
                              },
                            )
                          : EmptyState(
                              title: 'No replenishment items',
                              subtitle: 'Replenishment rules will appear here',
                              lottieAsset: 'assets/lotties/empty ghost.json',
                              actionLabel: 'Refresh',
                              onAction: _refresh,
                            ),
                    ],
                  );
                }

                if (provider.isGrouped) {
                  return _buildGroupedList(
                    provider,
                    isDark,
                    theme,
                    compact: compact,
                  );
                }

                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: provider.items.length,
                    itemBuilder: (context, index) {
                      return _tile(provider.items[index], isDark);
                    },
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupByPill(ReplenishmentProvider provider, ThemeData theme) {
    final label = _groupByLabel(provider.selectedGroupBy);
    return GroupByPill(label: label, theme: theme);
  }

  String _groupByLabel(String? key) => _groupByLabels[key] ?? 'None';

  /// The provider's filters, plus one for a search.
  int _activeFilterCount(ReplenishmentProvider provider) {
    int count = provider.activeFilterCount;
    if (_searchController.text.trim().isNotEmpty) count++;
    return count;
  }

  /// The grouped list with its summary row.
  ///
  /// The row is pinned above the list or, when [compact], is its first item so
  /// that it scrolls away with the header.
  Widget _buildGroupedList(
    ReplenishmentProvider provider,
    bool isDark,
    ThemeData theme, {
    required bool compact,
  }) {
    final groups = provider.groups;
    final mutedColor = isDark ? Colors.grey[400] : Colors.grey[600];

    final summary = Padding(
      padding: compact
          ? const EdgeInsets.only(bottom: 4)
          : const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${groups.length} groups · ${provider.totalCount} rules',
              style: TextStyle(
                color: mutedColor,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _allGroupsExpanded = !_allGroupsExpanded;
                for (final g in groups) {
                  _expandedGroups[g.key] = _allGroupsExpanded;
                }
              });
            },
            icon: Icon(
              _allGroupsExpanded ? Icons.expand_less : Icons.expand_more,
              size: 18,
            ),
            label: Text(_allGroupsExpanded ? 'Collapse All' : 'Expand All'),
            style: TextButton.styleFrom(
              foregroundColor: isDark ? Colors.white : Colors.black87,
            ),
          ),
        ],
      ),
    );

    final groupList = RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        itemCount: groups.length + (compact ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (compact && i == 0) return summary;
          final group = groups[compact ? i - 1 : i];
          return _buildGroupCard(provider, group, isDark, theme);
        },
      ),
    );

    if (compact) return groupList;
    return Column(
      children: [
        summary,
        Expanded(child: groupList),
      ],
    );
  }

  Widget _buildGroupCard(
    ReplenishmentProvider provider,
    ReplenishmentGroup group,
    bool isDark,
    ThemeData theme,
  ) {
    final isExpanded = _expandedGroups[group.key] ?? false;
    final items = provider.itemsForGroup(group.key);

    // Rows load when an open group is first built. The list builds only the
    // visible cards, so Expand All does not fire one request per group.
    final failed = provider.isGroupFailed(group.key);
    if (isExpanded &&
        items == null &&
        !failed &&
        !provider.isGroupLoading(group.key)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) provider.loadGroup(group.key);
      });
    }

    return GroupSectionCard(
      title: group.label,
      subtitle: '${group.count} ${group.count == 1 ? 'rule' : 'rules'}',
      isExpanded: isExpanded,
      onToggle: () {
        setState(() {
          _expandedGroups[group.key] = !isExpanded;
          _allGroupsExpanded = provider.groups.every(
            (g) => _expandedGroups[g.key] ?? false,
          );
        });
      },
      isLoading: items == null && !failed,
      body: failed
          ? TextButton.icon(
              onPressed: () => provider.loadGroup(group.key),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text("Couldn't load this group. Retry"),
            )
          : Column(
              children: [
                ...?items?.map(
                  (e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: _tile(e, isDark),
                  ),
                ),
                if (items != null && group.count > items.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Showing ${items.length} of ${group.count}. '
                      'Search or filter to narrow this group.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildActiveFiltersBadge(
    ReplenishmentProvider provider,
    ThemeData theme,
  ) {
    final hasGroupBy = provider.selectedGroupBy != null || provider.isGrouped;
    return ActiveFiltersBadge(
      count: _activeFilterCount(provider),
      theme: theme,
      hasGroupBy: hasGroupBy,
    );
  }
}
