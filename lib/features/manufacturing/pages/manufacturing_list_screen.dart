import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:provider/provider.dart';
import '../../../core/odoo/odoo_read_group.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../../../shared/widgets/loaders/list_shimmer.dart';
import '../../../shared/widgets/pagination/pagination_controls.dart';
import '../providers/manufacturing_provider.dart';
import '../widgets/manufacturing_list_tile.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../core/services/error_manager.dart';
import '../../../shared/widgets/filters/active_filters_badge.dart';
import '../../../shared/widgets/filters/group_by_pill.dart';
import '../../../shared/widgets/filters/premium_filter_bottom_sheet.dart';
import '../../../shared/widgets/search/mobo_search_filter_bar.dart';
import '../../../shared/widgets/layout/collapsible_header_layout.dart';
import '../../../core/utils/debouncer.dart';
import '../../../core/services/haptics_service.dart';

/// Manufacturing order list with search, filters, grouping and paging.
class ManufacturingListScreen extends StatefulWidget {
  const ManufacturingListScreen({super.key});

  @override
  State<ManufacturingListScreen> createState() =>
      _ManufacturingListScreenState();
}

/// Holds the search box and which groups are open or loading.
class _ManufacturingListScreenState extends State<ManufacturingListScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Debouncer _searchDebouncer = Debouncer(milliseconds: 500);
  final Map<String, bool> _expandedGroups = {};
  bool _allGroupsExpanded = false;

  /// Expanded groups whose first orders are being fetched.
  final Set<String> _loadingGroups = {};

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<ManufacturingProvider>();
      provider.fetchProductions();
      if (provider.selectedGroupBy != null) {
        provider.fetchGroupSummary();
      }
    });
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
      final provider = context.read<ManufacturingProvider>();
      final query = _searchController.text.trim();
      if (query == provider.searchQuery) return;
      provider.fetchProductions(searchQuery: query, forceRefresh: true);
      if (provider.selectedGroupBy != null) provider.fetchGroupSummary();
      HapticsService.light();
    });
  }

  /// Reloads the list, bringing the default Confirmed filter back when no
  /// filter is on.
  Future<void> _onRefresh() async {
    final provider = context.read<ManufacturingProvider>();
    provider.restoreDefaultFilters();
    await provider.fetchProductions(forceRefresh: true);
    if (provider.selectedGroupBy != null) await provider.fetchGroupSummary();
  }

  bool _hasActiveFilter(ManufacturingProvider provider) {
    return provider.states.isNotEmpty ||
        provider.startDate != null ||
        provider.endDate != null ||
        provider.selectedGroupBy != null ||
        _searchController.text.trim().isNotEmpty;
  }

  void _clearAllFilters() {
    _searchController.clear();
    final provider = context.read<ManufacturingProvider>();
    provider.clearFilters();
    provider.fetchProductions(forceRefresh: true);
  }

  static const List<String> _allStates = [
    'draft',
    'confirmed',
    'planned',
    'progress',
    'to_close',
    'done',
    'cancel',
  ];

  static String _stateLabel(String s) {
    switch (s) {
      case 'draft':
        return 'Draft';
      case 'confirmed':
        return 'Confirmed';
      case 'planned':
        return 'Planned';
      case 'progress':
        return 'In Progress';
      case 'to_close':
        return 'To Close';
      case 'done':
        return 'Done';
      case 'cancel':
        return 'Cancelled';
      default:
        return s;
    }
  }

  /// The key the filter sheet uses for an option title, such as `in_progress`.
  static String _snake(String s) => s.toLowerCase().replaceAll(' ', '_');

  void _showFilterBottomSheet() {
    final provider = context.read<ManufacturingProvider>();

    final statusGroup = FilterGroup(
      title: 'Status',
      options: _allStates
          .map(
            (s) => FilterOption(
              title: _stateLabel(s),
              value: provider.states.contains(s),
            ),
          )
          .toList(),
    );

    final dateRangeGroup = FilterGroup(
      title: 'Date Range',
      options: [
        FilterOption(
          title: 'Start Date',
          value: provider.startDate != null,
          selectedValue: provider.startDate,
        ),
        FilterOption(
          title: 'End Date',
          value: provider.endDate != null,
          selectedValue: provider.endDate,
        ),
      ],
    );

    // A date grouping is stored as `create_date:<unit>`; the sheet shows it as
    // the Date option with that unit selected.
    final dateUnit = OdooReadGroup.dateUnitOf(
      provider.selectedGroupBy,
      'create_date',
    );
    final groupByGroup = FilterGroup(
      title: 'Group By',
      options: [
        FilterOption(
          title: 'Status',
          subtitle: 'Group by manufacturing status',
          value: provider.selectedGroupBy == 'state',
        ),
        FilterOption(
          title: 'Date',
          subtitle: 'Group by created date',
          value: dateUnit != null,
          selectedValue: dateUnit,
        ),
      ],
    );

    PremiumFilterBottomSheet.show(
      context: context,
      title: 'Filter & Group By',
      filterGroups: [statusGroup, dateRangeGroup],
      groupByOptions: [groupByGroup],
      onApply: (values) {
        final selectedStates = _allStates
            .where((s) => values['status_${_snake(_stateLabel(s))}'] == true)
            .toList();

        final startDate = values['date_range_start_date'] == true
            ? values['date_range_start_date_value'] as DateTime?
            : null;
        final endDate = values['date_range_end_date'] == true
            ? values['date_range_end_date_value'] as DateTime?
            : null;

        String? groupBy;
        if (values['group_by_status'] == true) {
          groupBy = 'state';
        } else if (values['group_by_date'] == true) {
          // Always with a unit: Odoo groups a bare `create_date` by month.
          groupBy = OdooReadGroup.dateGroupBy(
            'create_date',
            values['group_by_date_value'] as String?,
          );
        }

        provider.setGroupBy(groupBy);
        provider.fetchProductions(
          updateDates: true,
          states: selectedStates,
          startDate: startDate,
          endDate: endDate,
          forceRefresh: true,
        );
        if (groupBy != null) {
          provider.fetchGroupSummary();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        backgroundColor: theme.scaffoldBackgroundColor,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(
            HugeIcons.strokeRoundedArrowLeft01,
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
        title: Text(
          'Manufacturing Orders',
          style: TextStyle(
            color: isDark ? Colors.white : Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      // On a short screen the header scrolls away with the list.
      body: CollapsibleHeaderLayout(
        header: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Consumer<ManufacturingProvider>(
              builder: (context, provider, child) {
                return Container(
                  padding: const EdgeInsets.all(16),
                  color: theme.scaffoldBackgroundColor,
                  child: MoboSearchFilterBar(
                    controller: _searchController,
                    hintText: 'Search manufacturing orders...',
                    hasActiveFilter: _hasActiveFilter(provider),
                    onFilterTap: _showFilterBottomSheet,
                    onChanged: (_) => setState(() {}),
                  ),
                );
              },
            ),

            Consumer<ManufacturingProvider>(
              builder: (context, provider, child) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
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
                      // A grouped list shows its group count, not a page range.
                      if (provider.selectedGroupBy != null) ...[
                        if (provider.groupSummary.isNotEmpty)
                          PaginationControls(
                            canGoToPreviousPage: false,
                            canGoToNextPage: false,
                            onPreviousPage: () {},
                            onNextPage: () {},
                            paginationText: PaginationControls.groupsText(
                              provider.groupSummary.length,
                            ),
                            isDark: isDark,
                            theme: theme,
                          ),
                      ] else if (provider.totalCount > 0 &&
                          provider.items.isNotEmpty)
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
        body: Consumer<ManufacturingProvider>(
          builder: (context, provider, child) {
            if (provider.isLoading && provider.items.isEmpty) {
              return ListShimmer.buildListShimmer(
                context,
                itemCount: 8,
                type: ShimmerType.standard,
              );
            }

            if (provider.error != null && provider.items.isEmpty) {
              final info = ErrorManager.analyzeError(provider.error!);
              final lottiePath = info.type == ErrorType.moduleNotInstalled
                  ? 'assets/lotties/socialv no data.json'
                  : 'assets/lotties/Error 404.json';

              return RefreshIndicator(
                onRefresh: _onRefresh,
                child: ListView(
                  children: [
                    const SizedBox(height: 48),
                    EmptyState(
                      title: info.title,
                      subtitle: info.message,
                      lottieAsset: lottiePath,
                      actionLabel: 'Retry',
                      onAction: () => _onRefresh(),
                    ),
                  ],
                ),
              );
            }

            if (provider.items.isEmpty) {
              if (_hasActiveFilter(provider)) return _buildNoResults();
              return ListView(
                children: [
                  const SizedBox(height: 48),
                  EmptyState(
                    title: 'No manufacturing orders found',
                    subtitle: 'Manufacturing orders will appear here',
                    lottieAsset: 'assets/lotties/empty ghost.json',
                    actionLabel: 'Refresh',
                    onAction: _onRefresh,
                  ),
                ],
              );
            }

            if (provider.selectedGroupBy != null) {
              if (provider.isLoading && provider.groupSummary.isEmpty) {
                return SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: ListShimmer.buildGroupedListShimmer(
                      context,
                      groupCount: 4,
                      itemsPerGroup: 2,
                      type: ShimmerType.standard,
                    ),
                  ),
                );
              }

              for (final groupKey in provider.groupSummary.keys) {
                _expandedGroups.putIfAbsent(groupKey, () => false);
              }

              if (provider.groupSummary.isEmpty) return _buildNoResults();

              // On a short screen the toolbar is the list's first item, so that
              // it scrolls away with the header.
              final compact = isCompactHeight(context);
              final groupKeys = provider.groupSummary.keys.toList();
              final groupList = RefreshIndicator(
                onRefresh: _onRefresh,
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: groupKeys.length + (compact ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (compact && index == 0) {
                      return _buildGroupsToolbar(
                        provider,
                        isDark,
                        padding: const EdgeInsets.only(bottom: 8),
                      );
                    }
                    return _buildGroupTile(
                      provider,
                      groupKeys[compact ? index - 1 : index],
                      isDark,
                    );
                  },
                ),
              );

              if (compact) return groupList;

              return Column(
                children: [
                  _buildGroupsToolbar(
                    provider,
                    isDark,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  Expanded(child: groupList),
                ],
              );
            }

            return RefreshIndicator(
              onRefresh: _onRefresh,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 16,
                ),
                itemCount: provider.items.length,
                itemBuilder: (context, index) {
                  final item = provider.items[index];
                  return ManufacturingListTile(item: item, isDark: isDark);
                },
              ),
            );
          },
        ),
      ),
    );
  }

  /// The group count with the Expand All and Collapse All actions.
  Widget _buildGroupsToolbar(
    ManufacturingProvider provider,
    bool isDark, {
    required EdgeInsetsGeometry padding,
  }) {
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            provider.groupSummary.length == 1
                ? '1 group'
                : '${provider.groupSummary.length} groups',
            style: TextStyle(
              color: isDark ? Colors.grey[400] : Colors.grey[600],
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          Row(
            children: [
              if (!_allGroupsExpanded && provider.groupSummary.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    setState(() {
                      for (final key in provider.groupSummary.keys) {
                        _expandedGroups[key] = true;
                      }
                      _allGroupsExpanded = true;
                    });
                    for (final key in provider.groupSummary.keys) {
                      if (provider.loadedGroups[key] == null ||
                          provider.loadedGroups[key]!.isEmpty) {
                        await _loadGroup(provider, key);
                      }
                    }
                  },
                  icon: const Icon(Icons.expand_more, size: 18),
                  label: const Text('Expand All'),
                  style: TextButton.styleFrom(
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              if (_expandedGroups.values.any((expanded) => expanded))
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      for (final key in provider.groupSummary.keys) {
                        _expandedGroups[key] = false;
                      }
                      _allGroupsExpanded = false;
                    });
                  },
                  icon: const Icon(Icons.expand_less, size: 18),
                  label: const Text('Collapse All'),
                  style: TextButton.styleFrom(
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// One collapsible group, with its orders below it once expanded.
  Widget _buildGroupTile(
    ManufacturingProvider provider,
    String groupKey,
    bool isDark,
  ) {
    final count = provider.groupSummary[groupKey]!;
    final isExpanded = _expandedGroups[groupKey] ?? false;
    final loadedItems = provider.loadedGroups[groupKey] ?? [];

    return GroupSectionCard(
      title: groupKey,
      subtitle: count == 1 ? '1 order' : '$count orders',
      isExpanded: isExpanded,
      isLoading: _loadingGroups.contains(groupKey),
      onToggle: () async {
        setState(() {
          _expandedGroups[groupKey] = !isExpanded;
        });
        if (!isExpanded && loadedItems.isEmpty) {
          await _loadGroup(provider, groupKey);
        }
      },
      body: Column(
        children: loadedItems
            .map((item) => ManufacturingListTile(item: item, isDark: isDark))
            .toList(),
      ),
    );
  }

  /// Loads the first orders of [groupKey], showing the group's spinner
  /// meanwhile.
  Future<void> _loadGroup(
    ManufacturingProvider provider,
    String groupKey,
  ) async {
    if (!mounted) return;
    setState(() => _loadingGroups.add(groupKey));
    try {
      await provider.loadGroupProductions(groupKey);
    } finally {
      if (mounted) setState(() => _loadingGroups.remove(groupKey));
    }
  }

  /// Empty state for a search, filter or grouping without a match.
  ///
  /// Its one button clears them all.
  Widget _buildNoResults() {
    return RefreshIndicator(
      onRefresh: _onRefresh,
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

  Widget _buildGroupByPill(ManufacturingProvider provider, ThemeData theme) {
    final label = _groupByLabel(provider.selectedGroupBy);
    return GroupByPill(label: label, theme: theme);
  }

  String _groupByLabel(String? key) {
    switch (key?.split(':').first) {
      case 'state':
        return 'Status';
      case 'create_date':
        final unit = OdooReadGroup.dateUnitOf(key, 'create_date')!;
        return 'Date (${unit[0].toUpperCase()}${unit.substring(1)})';
      default:
        return 'None';
    }
  }

  Widget _buildActiveFiltersBadge(
    ManufacturingProvider provider,
    ThemeData theme,
  ) {
    int count = 0;
    if (provider.states.isNotEmpty) count++;
    if (provider.startDate != null) count++;
    if (provider.endDate != null) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    final hasGroupBy = provider.selectedGroupBy != null;
    return ActiveFiltersBadge(
      count: count,
      theme: theme,
      hasGroupBy: hasGroupBy,
    );
  }
}
