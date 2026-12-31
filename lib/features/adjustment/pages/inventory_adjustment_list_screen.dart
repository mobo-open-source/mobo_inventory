import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/loaders/list_shimmer.dart';
import '../../../shared/widgets/pagination/pagination_controls.dart';
import '../../../shared/widgets/errors/universal_error_widget.dart';
import '../models/inventory_adjustment_model.dart';
import '../providers/adjustment_provider.dart';
import '../widgets/adjustment_list_tile_widget.dart';
import '../widgets/adjustment_dialog_widget.dart';
import '../../../shared/widgets/filters/premium_filter_bottom_sheet.dart';
import '../../../shared/widgets/filters/active_filters_badge.dart';
import '../../../shared/widgets/filters/group_by_pill.dart';
import '../../../shared/widgets/layout/collapsible_header_layout.dart';
import '../../../shared/widgets/search/mobo_search_filter_bar.dart';

/// Stock count list with search, filters, grouping and paging.
class InventoryAdjustmentListScreen extends StatefulWidget {
  const InventoryAdjustmentListScreen({super.key});

  @override
  State<InventoryAdjustmentListScreen> createState() =>
      _InventoryAdjustmentListScreenState();
}

/// Holds the search box and which groups are open.
class _InventoryAdjustmentListScreenState
    extends State<InventoryAdjustmentListScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  final Map<String, bool> _expandedGroups = {};
  bool _allGroupsExpanded = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<AdjustmentProvider>();
      provider.fetchAdjustments();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        final query = _searchController.text.trim();
        final provider = context.read<AdjustmentProvider>();
        if (query != provider.searchQuery) provider.search(query);
      }
    });
  }

  Future<void> _refreshAdjustments() async {
    final provider = context.read<AdjustmentProvider>();
    await provider.refresh();
  }

  /// The key the filter sheet uses for an option title, such as `on_hand`.
  static String _filterKey(String s) => s.toLowerCase().replaceAll(' ', '_');

  /// Group-by options, as label to `stock.quant` field.
  static const Map<String, String> _groupByFields = {
    'Location': 'location_id',
    'Product': 'product_id',
    'Category': 'product_categ_id',
    'Company': 'company_id',
    'Lot/Serial': 'lot_id',
  };

  static const Map<String, String> _groupBySubtitles = {
    'Location': 'Group by stock location',
    'Product': 'Group by product',
    'Category': 'Group by product category',
    'Company': 'Group by company',
    'Lot/Serial': 'Group by lot or serial number',
  };

  void _showFilterBottomSheet() {
    final provider = context.read<AdjustmentProvider>();

    final locationTypeGroup = FilterGroup(
      title: 'Location Type',
      options: [
        FilterOption(
          title: 'Internal',
          value: provider.filterInternalLocations,
        ),
        FilterOption(title: 'Transit', value: provider.filterTransitLocations),
      ],
    );

    final stockStatusGroup = FilterGroup(
      title: 'Stock Status',
      options: [
        FilterOption(title: 'On Hand', value: provider.onHandFlag),
        FilterOption(title: 'In Stock', value: provider.filterInStock),
        FilterOption(
          title: 'Negative Stock',
          value: provider.filterNegativeStock,
        ),
        FilterOption(
          title: 'Quantity Positive',
          value: provider.quantityPositive,
        ),
      ],
    );

    final countStatusGroup = FilterGroup(
      title: 'Count Status',
      options: [
        FilterOption(title: 'To Count', value: provider.filterToCount),
        FilterOption(title: 'Counted Set', value: provider.countedSet),
        FilterOption(title: 'To Apply', value: provider.filterToApply),
      ],
    );

    final otherGroup = FilterGroup(
      title: 'Other',
      options: [
        FilterOption(title: 'Conflicts', value: provider.filterConflicts),
        FilterOption(title: 'Reserved Only', value: provider.reservedOnly),
        FilterOption(title: 'Mine Only', value: provider.mineOnly),
        FilterOption(
          title: 'Incoming To Today',
          value: provider.incomingDateToToday,
        ),
      ],
    );

    final incomingDateGroup = FilterGroup(
      title: 'Incoming Date',
      options: [
        FilterOption(
          title: 'Start Date',
          value: provider.incomingDateStart != null,
          selectedValue: provider.incomingDateStart,
        ),
        FilterOption(
          title: 'End Date',
          value: provider.incomingDateEnd != null,
          selectedValue: provider.incomingDateEnd,
        ),
      ],
    );

    final groupByGroup = FilterGroup(
      title: 'Group By',
      options: _groupByFields.entries
          .map(
            (entry) => FilterOption(
              title: entry.key,
              subtitle: _groupBySubtitles[entry.key],
              value: provider.selectedGroupBy == entry.value,
            ),
          )
          .toList(),
    );

    PremiumFilterBottomSheet.show(
      context: context,
      title: 'Filter & Group By',
      filterGroups: [
        locationTypeGroup,
        stockStatusGroup,
        countStatusGroup,
        otherGroup,
        incomingDateGroup,
      ],
      groupByOptions: [groupByGroup],
      onApply: (values) {
        bool flag(String key) => values[key] == true;

        final tempInternal = flag('location_type_internal');
        final tempTransit = flag('location_type_transit');
        // With neither location type chosen, both are listed.
        final finalInternal = tempInternal || (!tempInternal && !tempTransit);
        final finalTransit = tempTransit || (!tempInternal && !tempTransit);

        final onHandFlag = flag('stock_status_on_hand');
        final inStock = flag('stock_status_in_stock');
        final negativeStock = flag('stock_status_negative_stock');
        final quantityPositive = flag('stock_status_quantity_positive');

        final toCount = flag('count_status_to_count');
        final countedSet = flag('count_status_counted_set');
        final toApply = flag('count_status_to_apply');

        final conflicts = flag('other_conflicts');
        final reservedOnly = flag('other_reserved_only');
        final mineOnly = flag('other_mine_only');
        final incomingDateToToday = flag('other_incoming_to_today');

        final incomingDateStart =
            values['incoming_date_start_date_value'] as DateTime?;
        final incomingDateEnd =
            values['incoming_date_end_date_value'] as DateTime?;

        String? groupBy;
        for (final entry in _groupByFields.entries) {
          if (flag('group_by_${_filterKey(entry.key)}')) {
            groupBy = entry.value;
            break;
          }
        }

        provider.setGroupBy(groupBy);
        provider.fetchAdjustments(
          searchQuery: provider.searchQuery,
          locationId: null,
          internalLocations: finalInternal,
          transitLocations: finalTransit,
          onHand: provider.filterOnHand,
          onHandFlag: onHandFlag,
          quantityPositive: quantityPositive,
          toCount: toCount,
          countedSet: countedSet,
          toApply: toApply,
          inStock: inStock,
          conflicts: conflicts,
          negativeStock: negativeStock,
          reservedOnly: reservedOnly,
          mineOnly: mineOnly,
          incomingDateStart: incomingDateStart,
          incomingDateEnd: incomingDateEnd,
          incomingDateToToday: incomingDateToToday,
          updateFilters: true,
        );
      },
    );
  }

  Widget _buildGroupByPill(ThemeData theme, String? key) {
    final label = _groupByLabel(key);
    return GroupByPill(label: label, theme: theme);
  }

  /// Whether a filter, a grouping or a search is on.
  ///
  /// The location types are not counted, as they are on by default.
  bool _hasActiveFilter(AdjustmentProvider provider) {
    return provider.onHandFlag ||
        provider.quantityPositive ||
        provider.filterNegativeStock ||
        provider.incomingDateToToday ||
        provider.filterConflicts ||
        provider.countedSet ||
        provider.filterToApply ||
        provider.filterToCount ||
        provider.filterInStock ||
        provider.reservedOnly ||
        provider.mineOnly ||
        provider.incomingDateStart != null ||
        provider.incomingDateEnd != null ||
        provider.selectedGroupBy != null ||
        _searchController.text.trim().isNotEmpty;
  }

  String _groupByLabel(String? key) {
    switch (key) {
      case 'location_id':
        return 'Location';
      case 'product_id':
        return 'Product';
      case 'product_categ_id':
        return 'Category';
      case 'company_id':
        return 'Company';
      case 'lot_id':
        return 'Lot/Serial';
      default:
        return 'Custom';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    final compact = isCompactHeight(context);

    return Scaffold(
      body: CollapsibleHeaderLayout(
        header: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Consumer<AdjustmentProvider>(
              builder: (context, provider, child) {
                return Container(
                  padding: const EdgeInsets.all(16),
                  color: theme.scaffoldBackgroundColor,
                  child: MoboSearchFilterBar(
                    controller: _searchController,
                    hintText: 'Search products...',
                    hasActiveFilter: _hasActiveFilter(provider),
                    onFilterTap: _showFilterBottomSheet,
                    onChanged: (_) => setState(() {}),
                  ),
                );
              },
            ),

            Consumer<AdjustmentProvider>(
              builder: (context, provider, child) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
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
                                _buildGroupByPill(
                                  theme,
                                  provider.selectedGroupBy,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      // Groups are built from the page on screen, so a grouped
                      // list still pages its records.
                      if (provider.totalCount > 0 &&
                          provider.adjustments.isNotEmpty)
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

        body: Consumer<AdjustmentProvider>(
          builder: (context, provider, child) {
            if (provider.isLoading && provider.adjustments.isEmpty) {
              return ListShimmer.buildListShimmer(
                context,
                itemCount: 8,
                type: ShimmerType.standard,
              );
            }

            if (provider.error != null && provider.adjustments.isEmpty) {
              return UniversalErrorWidget(
                error: provider.error!,
                onRetry: () async {
                  await provider.refresh();
                },
              );
            }

            if (provider.adjustments.isEmpty) {
              if (_hasActiveFilter(provider)) return _buildNoResults();

              return RefreshIndicator(
                onRefresh: _refreshAdjustments,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    EmptyState(
                      title: 'No Adjustments',
                      subtitle: 'No inventory adjustments found',
                      lottieAsset: 'assets/lotties/empty ghost.json',
                      actionLabel: 'Refresh',
                      onAction: _refreshAdjustments,
                    ),
                  ],
                ),
              );
            }

            if (provider.selectedGroupBy != null) {
              final groupedAdjustments = <String, List<InventoryAdjustment>>{};

              for (final adjustment in provider.adjustments) {
                String groupKey;
                switch (provider.selectedGroupBy) {
                  case 'location_id':
                    groupKey = adjustment.location ?? 'Unknown Location';
                    break;
                  case 'product_id':
                    groupKey = adjustment.productName ?? 'Unknown Product';
                    break;
                  case 'product_categ_id':
                    groupKey = adjustment.category ?? 'No Category';
                    break;
                  case 'company_id':
                    groupKey = adjustment.company ?? 'No Company';
                    break;
                  case 'lot_id':
                    groupKey = adjustment.lotSerial ?? 'No Lot/Serial';
                    break;
                  default:
                    groupKey = 'Other';
                }
                groupedAdjustments
                    .putIfAbsent(groupKey, () => [])
                    .add(adjustment);
              }

              for (final key in groupedAdjustments.keys) {
                _expandedGroups.putIfAbsent(key, () => false);
              }

              if (groupedAdjustments.isEmpty) return _buildNoResults();

              final sortedKeys = groupedAdjustments.keys.toList()..sort();

              // Pinned above the list, or its first item on a short screen so
              // that it scrolls away with the header.
              final summary = Container(
                padding: compact
                    ? const EdgeInsets.only(bottom: 4)
                    : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      sortedKeys.length == 1
                          ? '1 group'
                          : '${sortedKeys.length} groups',
                      style: TextStyle(
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Row(
                      children: [
                        if (!_allGroupsExpanded && sortedKeys.isNotEmpty)
                          TextButton.icon(
                            onPressed: () async {
                              setState(() {
                                for (final key in sortedKeys) {
                                  _expandedGroups[key] = true;
                                }
                                _allGroupsExpanded = true;
                              });
                            },
                            icon: const Icon(Icons.expand_more, size: 18),
                            label: const Text('Expand All'),
                            style: TextButton.styleFrom(
                              foregroundColor: isDark
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                          ),
                        if (_expandedGroups.values.any((expanded) => expanded))
                          TextButton.icon(
                            onPressed: () {
                              setState(() {
                                for (final key in sortedKeys) {
                                  _expandedGroups[key] = false;
                                }
                                _allGroupsExpanded = false;
                              });
                            },
                            icon: const Icon(Icons.expand_less, size: 18),
                            label: const Text('Collapse All'),
                            style: TextButton.styleFrom(
                              foregroundColor: isDark
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );

              final groupList = RefreshIndicator(
                onRefresh: _refreshAdjustments,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, compact ? 8 : 16, 16, 16),
                  itemCount: sortedKeys.length + (compact ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (compact && index == 0) return summary;
                    final groupKey = sortedKeys[compact ? index - 1 : index];
                    final items = groupedAdjustments[groupKey]!;
                    final isExpanded = _expandedGroups[groupKey] ?? false;

                    return GroupSectionCard(
                      title: groupKey,
                      subtitle:
                          '${items.length} ${items.length == 1 ? 'adjustment' : 'adjustments'}',
                      isExpanded: isExpanded,
                      onToggle: () {
                        setState(() {
                          _expandedGroups[groupKey] = !isExpanded;
                          _allGroupsExpanded = _expandedGroups.values.every(
                            (expanded) => expanded,
                          );
                        });
                      },
                      body: Column(
                        children: items
                            .map(
                              (adj) => AdjustmentListTile(
                                key: ValueKey('adjustment_${adj.id}'),
                                adjustment: adj,
                                isDark: isDark,
                                onTap: () => _showAdjustmentDialog(adj),
                                isInGroup: true,
                              ),
                            )
                            .toList(),
                      ),
                    );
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

            return RefreshIndicator(
              onRefresh: _refreshAdjustments,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: provider.adjustments.length,
                itemBuilder: (context, index) {
                  final adjustment = provider.adjustments[index];
                  return AdjustmentListTile(
                    key: ValueKey('adjustment_${adjustment.id}_$index'),
                    adjustment: adjustment,
                    isDark: isDark,
                    onTap: () => _showAdjustmentDialog(adjustment),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  void _showAdjustmentDialog(dynamic adjustment) {
    showDialog(
      context: context,
      builder: (context) => AdjustmentDialog(adjustment: adjustment),
    );
  }

  void _clearAllFilters() {
    final provider = context.read<AdjustmentProvider>();
    _searchController.clear();
    provider.clearFilters();
    provider.fetchAdjustments();
  }

  /// Empty state for a search, filter or grouping without a match.
  ///
  /// Its one button clears them all.
  Widget _buildNoResults() {
    return RefreshIndicator(
      onRefresh: _refreshAdjustments,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 48),
          EmptyState(
            title: 'No results found',
            subtitle: 'Try adjusting your filters or group by',
            lottieAsset: 'assets/lotties/empty ghost.json',
            actionLabel: 'Clear All Filters',
            onAction: _clearAllFilters,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFiltersBadge(
    AdjustmentProvider provider,
    ThemeData theme,
  ) {
    int count = 0;
    if (provider.onHandFlag) count++;
    if (provider.quantityPositive) count++;
    if (provider.filterNegativeStock) count++;
    if (provider.incomingDateToToday) count++;
    if (provider.filterConflicts) count++;
    if (provider.countedSet) count++;
    if (provider.filterToApply) count++;
    if (provider.filterToCount) count++;
    if (provider.filterInStock) count++;
    if (provider.reservedOnly) count++;
    if (provider.mineOnly) count++;
    if (provider.incomingDateStart != null) count++;
    if (provider.incomingDateEnd != null) count++;
    final hasGroupBy = provider.selectedGroupBy != null;
    return ActiveFiltersBadge(
      count: count,
      theme: theme,
      hasGroupBy: hasGroupBy,
    );
  }
}
