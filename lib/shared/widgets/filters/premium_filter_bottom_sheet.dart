import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/const/app_colors.dart' as app_colors;
import '../../../core/theme/app_theme.dart';
import '../forms/mobo_date_picker.dart';
import '../layout/collapsible_header_layout.dart';
import '../snackbars/custom_snackbar.dart';
import 'date_range_filter_fields.dart';

/// One choice in a [FilterGroup].
///
/// [value] is whether the option is on. [selectedValue] holds its extra data:
/// the picked [DateTime] of a date option, or the period (`'day'`,
/// `'month'`...) of a date to group by. The sheet does not use [type],
/// [options] or [rangeData], and shows [subtitle] only on the Group By tab.
class FilterOption {
  final String title;
  final String? subtitle;
  bool value;
  final String? type;
  final List<Map<String, dynamic>>? options;
  final Map<String, dynamic>? rangeData;
  dynamic selectedValue;

  FilterOption({
    required this.title,
    this.subtitle,
    required this.value,
    this.type = 'checkbox',
    this.options,
    this.rangeData,
    this.selectedValue,
  });
}

/// A set of related filter options, such as "Status".
///
/// An empty [title] draws the group as a plain section under a separator line;
/// give it an [id] then, since the values [PremiumFilterBottomSheet.onApply]
/// reports are keyed by it. A [title] containing "date" draws the options as
/// date fields instead of chips. [isExpanded] has no effect.
class FilterGroup {
  final String title;
  final List<FilterOption> options;
  bool isExpanded;

  /// Prefix of this group's keys in the applied values.
  ///
  /// Defaults to the [title] in snake case: "Stock Status" gives
  /// `stock_status_in_stock`.
  final String? id;

  /// Allows one option at most: choosing one turns the others off.
  final bool singleSelect;

  FilterGroup({
    required this.title,
    required this.options,
    this.isExpanded = false,
    this.id,
    this.singleSelect = false,
  });

  /// The key prefix in use: [id], or the [title] in snake case.
  String get valuePrefix => id ?? title.toLowerCase().replaceAll(' ', '_');
}

/// Bottom sheet with a Filter tab and a Group By tab.
///
/// Open it with [show]. The sheet edits copies of the groups, so closing it
/// without applying changes nothing.
///
/// [onApply] runs for both "Apply" and "Clear All". Its map holds, for every
/// option, `<group>_<option>` with whether it is on, and
/// `<group>_<option>_value` with its [FilterOption.selectedValue] if it has
/// one, using the titles in snake case. An option that was turned off can still
/// have a `_value` entry, so check the on/off entry before using it. [clearAll]
/// has no effect.
class PremiumFilterBottomSheet extends StatefulWidget {
  final List<FilterGroup> filterGroups;
  final List<FilterGroup> groupByOptions;
  final Function(Map<String, dynamic>) onApply;
  final String title;
  final Color primaryColor;
  final bool clearAll;

  const PremiumFilterBottomSheet({
    super.key,
    required this.filterGroups,
    this.groupByOptions = const [],
    required this.onApply,
    this.clearAll = true,
    this.title = 'Filters',
    this.primaryColor = app_colors.primaryColor,
  });

  /// Opens the sheet over the whole app; it closes itself after [onApply] runs.
  static void show({
    required BuildContext context,
    required List<FilterGroup> filterGroups,
    List<FilterGroup> groupByOptions = const [],
    required Function(Map<String, dynamic>) onApply,
    String title = 'Filters',
    Color primaryColor = app_colors.primaryColor,
  }) {
    showModalBottomSheet(
      isScrollControlled: true,
      useRootNavigator: true,
      // Keeps the sheet below the status bar when it takes nearly the full
      // height of a short screen.
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: _maxSheetWidth),
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return PremiumFilterBottomSheet(
          filterGroups: filterGroups,
          groupByOptions: groupByOptions,
          onApply: onApply,
          title: title,
          primaryColor: primaryColor,
        );
      },
    );
  }

  /// Widest the sheet gets, so its rows and buttons are not stretched across a
  /// wide screen. This is the Material 3 default for bottom sheets.
  static const double _maxSheetWidth = 640;

  @override
  State<PremiumFilterBottomSheet> createState() =>
      _PremiumFilterBottomSheetState();
}

/// Holds the edited copy of the groups until it is applied.
class _PremiumFilterBottomSheetState extends State<PremiumFilterBottomSheet>
    with TickerProviderStateMixin {
  late List<FilterGroup> _tempFilterGroups;
  late List<FilterGroup> _tempGroupByOptions;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      setState(() {});
    });

    _tempFilterGroups = widget.filterGroups.map((group) {
      return FilterGroup(
        title: group.title,
        id: group.id,
        isExpanded: group.isExpanded,
        singleSelect: group.singleSelect,
        options: group.options.map((option) {
          return FilterOption(
            title: option.title,
            subtitle: option.subtitle,
            value: option.value,
            type: option.type,
            options: option.options,
            rangeData: option.rangeData,
            selectedValue: option.selectedValue,
          );
        }).toList(),
      );
    }).toList();

    _tempGroupByOptions = widget.groupByOptions.map((group) {
      return FilterGroup(
        title: group.title,
        id: group.id,
        isExpanded: group.isExpanded,
        singleSelect: group.singleSelect,
        options: group.options.map((option) {
          return FilterOption(
            title: option.title,
            subtitle: option.subtitle,
            value: option.value,
            type: option.type,
            options: option.options,
            rangeData: option.rangeData,
            selectedValue: option.selectedValue,
          );
        }).toList(),
      );
    }).toList();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Builds the map passed to [PremiumFilterBottomSheet.onApply].
  Map<String, dynamic> _collectValues() {
    Map<String, dynamic> result = {};

    for (var group in _tempFilterGroups) {
      String groupPrefix = '${group.valuePrefix}_';
      for (var option in group.options) {
        String key = option.title.toLowerCase().replaceAll(' ', '_');
        result['$groupPrefix$key'] = option.value;
        if (option.selectedValue != null) {
          result['$groupPrefix${key}_value'] = option.selectedValue;
        }
      }
    }

    for (var group in _tempGroupByOptions) {
      String groupPrefix = '${group.valuePrefix}_';
      for (var option in group.options) {
        String key = option.title.toLowerCase().replaceAll(' ', '_');
        result['$groupPrefix$key'] = option.value;
        if (option.selectedValue != null) {
          result['$groupPrefix${key}_value'] = option.selectedValue;
        }
      }
    }

    return result;
  }

  /// Gap left above the sheet on a short screen, so it still reads as a sheet
  /// rather than a new page.
  static const double _compactTopGap = 8;

  /// Side inset shared by everything in the sheet, so the title, options and
  /// buttons all start and end on the same line.
  static const double _inset = 16;

  /// Whether [group] is a date group of exactly a start and an end option,
  /// which is shown as one validated From / To pair.
  static bool _isDateRangePair(FilterGroup group) =>
      group.title.toLowerCase().contains('date') && group.options.length == 2;

  /// False when a From / To pair has its start after its end; such a range is
  /// never applied.
  bool _dateRangesValid() {
    for (final group in _tempFilterGroups.where(_isDateRangePair)) {
      final start = group.options[0].selectedValue;
      final end = group.options[1].selectedValue;
      if (!DateRangeFilterFields.isValid(
        start is DateTime ? start : null,
        end is DateTime ? end : null,
      )) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final decoration = BoxDecoration(
      color: isDark ? const Color(0xFF1E1E1E) : Colors.grey[50],
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
    );

    if (isCompactHeight(context)) {
      return _buildCompactSheet(isDark, decoration);
    }

    return _buildSurface(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildDragHandle(isDark),
          _buildHeader(isDark),
          _buildTabBar(isDark),
          Expanded(child: _buildTabBarView(isDark)),
          _buildBottomActions(isDark),
        ],
      ),
    );
  }

  /// The sheet's rounded, coloured surface.
  ///
  /// The transparent [Material] gives the tiles, chips and date fields a place
  /// above that colour to paint their ripples. Without it they land on the
  /// route's own Material underneath and never show.
  Widget _buildSurface({
    required double height,
    required BoxDecoration decoration,
    required Widget child,
  }) {
    return Container(
      height: height,
      decoration: decoration,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }

  /// Layout for a short screen, such as a phone in landscape.
  ///
  /// A fixed title, tabs and footer would leave the options almost no room.
  /// Here the sheet takes nearly the full height, the title and tabs scroll
  /// away with the options, and only the drag handle and the footer stay
  /// pinned.
  Widget _buildCompactSheet(bool isDark, BoxDecoration decoration) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return _buildSurface(
          height: available - _compactTopGap,
          decoration: decoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildDragHandle(isDark),
              Expanded(
                child: NestedScrollView(
                  headerSliverBuilder: (context, _) => [
                    SliverToBoxAdapter(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildHeader(isDark, compact: true),
                          _buildTabBar(isDark),
                        ],
                      ),
                    ),
                  ],
                  // The tabs' scroll views have no controller of their own, so
                  // they pick up the NestedScrollView's and move the header.
                  body: _buildTabBarView(isDark),
                ),
              ),
              _buildBottomActions(isDark, compact: true),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDragHandle(bool isDark) {
    return Container(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[700] : Colors.grey[300],
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBarView(bool isDark) {
    return TabBarView(
      controller: _tabController,
      children: [_buildFiltersTab(isDark), _buildGroupByTab(isDark)],
    );
  }

  Widget _buildHeader(bool isDark, {bool compact = false}) {
    return Container(
      padding: EdgeInsets.fromLTRB(_inset, 0, _inset - 8, compact ? 4 : 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.title,
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black87,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(
              Icons.close,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
            splashRadius: 20,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(bool isDark) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: _inset),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[850] : Colors.grey[100],
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: widget.primaryColor,
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorPadding: const EdgeInsets.all(4),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: isDark ? Colors.grey[400] : Colors.grey[600],
        // TabBar applies these as-is, without the theme's font.
        labelStyle: GoogleFonts.manrope(
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
        unselectedLabelStyle: GoogleFonts.manrope(
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
        tabs: const [
          Tab(height: 48, text: 'Filter'),
          Tab(height: 48, text: 'Group By'),
        ],
        onTap: (index) {
          setState(() {});
        },
      ),
    );
  }

  Widget _buildFiltersTab(bool isDark) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(_inset, 10, _inset, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildActiveSelections(isDark),
          ...List.generate(_tempFilterGroups.length, (groupIndex) {
            return _buildFilterGroup(groupIndex, isDark);
          }),
        ],
      ),
    );
  }

  /// The "Active Filters" chips, one for each group with an option on.
  ///
  /// Closing a chip turns off every option of its group.
  Widget _buildActiveSelections(bool isDark) {
    List<Widget> activeChips = [];

    for (var group in _tempFilterGroups) {
      int count = 0;
      for (var option in group.options) {
        if (option.value == true) count++;
      }
      if (count > 0) {
        activeChips.add(
          _buildActiveChip(
            // An untitled group is named by its choices: "Goods or Services".
            label: group.title.isEmpty
                ? group.options
                      .where((option) => option.value == true)
                      .map((option) => option.title)
                      .join(' or ')
                : group.singleSelect
                ? '${group.title}: ${group.options.firstWhere((option) => option.value == true).title}'
                : '${group.title} ($count)',
            isDark: isDark,
            onRemove: () {
              setState(() {
                for (var opt in group.options) {
                  opt.value = false;
                  opt.selectedValue = null;
                }
              });
            },
          ),
        );
      }
    }

    if (activeChips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Active Filters',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: widget.primaryColor,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: activeChips),
        ],
      ),
    );
  }

  Widget _buildActiveChip({
    required String label,
    required bool isDark,
    required VoidCallback onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkActiveFill : AppTheme.primaryWashSolid,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? AppTheme.darkActiveBorder
              : widget.primaryColor.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkActiveText : widget.primaryColor,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: Icon(
              Icons.close,
              size: 14,
              color: isDark ? AppTheme.darkActiveText : widget.primaryColor,
            ),
          ),
        ],
      ),
    );
  }

  /// One group: its title or separator line, then its chips or date fields.
  Widget _buildFilterGroup(int groupIndex, bool isDark) {
    final group = _tempFilterGroups[groupIndex];
    final isDateField = group.title.toLowerCase().contains('date');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (group.title.isEmpty)
          groupIndex == 0
              ? const SizedBox(height: 12)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: isDark ? Colors.grey[800] : Colors.grey[200],
                  ),
                )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 24, 0, 12),
            child: Text(
              group.title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          ),
        if (isDateField)
          _buildDateRangeGroup(group)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: group.options.asMap().entries.map((entry) {
              return _buildChipOption(groupIndex, entry.key, isDark);
            }).toList(),
          ),
      ],
    );
  }

  /// The date fields of a group: a From / To pair, or one field per option when
  /// the group does not have exactly two.
  Widget _buildDateRangeGroup(FilterGroup group) {
    if (_isDateRangePair(group)) {
      final start = group.options[0];
      final end = group.options[1];
      void setDate(FilterOption option, DateTime? date) {
        setState(() {
          option.selectedValue = date;
          option.value = date != null;
        });
      }

      return DateRangeFilterFields(
        startDate: start.selectedValue is DateTime
            ? start.selectedValue as DateTime
            : null,
        endDate: end.selectedValue is DateTime
            ? end.selectedValue as DateTime
            : null,
        startPlaceholder: start.title,
        endPlaceholder: end.title,
        onStartChanged: (date) => setDate(start, date),
        onEndChanged: (date) => setDate(end, date),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: group.options.asMap().entries.map((entry) {
        final index = entry.key;
        final option = entry.value;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: index < group.options.length - 1 ? 8 : 0,
            ),
            child: DateFilterField(
              text: option.selectedValue is DateTime
                  ? DateFormat('MMM dd, yyyy').format(option.selectedValue)
                  : option.title,
              isSet: option.selectedValue != null,
              onTap: () async {
                final date = await MoboDatePicker.show(
                  context: context,
                  initialDate: option.selectedValue ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (date != null) {
                  setState(() {
                    option.selectedValue = date;
                    option.value = true;
                  });
                }
              },
              onClear: () {
                setState(() {
                  option.selectedValue = null;
                  option.value = false;
                });
              },
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildChipOption(int groupIndex, int optionIndex, bool isDark) {
    final group = _tempFilterGroups[groupIndex];
    final option = group.options[optionIndex];

    return _buildChoiceChip(
      label: option.title,
      selected: option.value,
      isDark: isDark,
      onSelected: (val) {
        setState(() {
          if (val && group.singleSelect) {
            for (final other in group.options) {
              other.value = false;
            }
          }
          option.value = val;
        });
      },
    );
  }

  /// The sheet's selectable chip: filled with the brand colour when on, and a
  /// faint tint (light mode) or neutral grey (dark mode) when off.
  Widget _buildChoiceChip({
    required String label,
    required bool selected,
    required bool isDark,
    required ValueChanged<bool> onSelected,
    double fontSize = 13,
  }) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: selected || isDark ? FontWeight.w600 : FontWeight.w400,
          color: selected || isDark ? Colors.white : Colors.black87,
        ),
      ),
      selected: selected,
      selectedColor: widget.primaryColor,
      // Must be opaque: the chip's canvas shows through a translucent colour.
      backgroundColor: isDark
          ? AppTheme.darkOptionFill
          : AppTheme.primaryWashSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected
              ? widget.primaryColor
              : (isDark ? AppTheme.darkOptionBorder : Colors.grey[300]!),
        ),
      ),
      onSelected: onSelected,
      showCheckmark: false,
    );
  }

  Widget _buildGroupByTab(bool isDark) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: _inset, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Group by',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[200] : Colors.grey[800],
            ),
          ),
          const SizedBox(height: 20),
          _buildNoneGroupByOption(isDark),
          const SizedBox(height: 10),
          Divider(
            color: isDark ? Colors.grey[700] : Colors.grey[300],
            thickness: 1,
            height: 1,
          ),
          const SizedBox(height: 10),
          ...List.generate(_tempGroupByOptions.length, (groupIndex) {
            return _buildGroupByGroup(groupIndex, isDark);
          }),
        ],
      ),
    );
  }

  /// The "None" row, selected while no grouping is on.
  Widget _buildNoneGroupByOption(bool isDark) {
    bool isNoneSelected = true;
    for (var group in _tempGroupByOptions) {
      for (var option in group.options) {
        if (option.value == true) {
          isNoneSelected = false;
          break;
        }
      }
    }

    return RadioListTile<bool>(
      title: Text(
        'None',
        style: TextStyle(
          color: isDark ? Colors.white : Colors.black87,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        'Display as a simple list',
        style: TextStyle(
          color: isDark ? Colors.grey[400] : Colors.grey[600],
          fontSize: 12,
        ),
      ),
      value: true,
      groupValue: isNoneSelected,
      onChanged: (value) {
        setState(() {
          for (var group in _tempGroupByOptions) {
            for (var option in group.options) {
              option.value = false;
            }
          }
        });
      },
      activeColor: widget.primaryColor,
      contentPadding: EdgeInsets.zero,
    );
  }

  /// The radio rows of one group on the Group By tab.
  ///
  /// An option whose title names a date also shows chips for the period to
  /// group by while it is selected, starting at day.
  Widget _buildGroupByGroup(int groupIndex, bool isDark) {
    final group = _tempGroupByOptions[groupIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (group.title.isNotEmpty && group.title != 'Group By')
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              group.title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          ),
        ...group.options.asMap().entries.map((entry) {
          final option = entry.value;
          final isDateField =
              option.title.toLowerCase().contains('date') ||
              option.title.toLowerCase().contains('deadline') ||
              option.title.toLowerCase().contains('last stage');

          return Column(
            children: [
              RadioListTile<String>(
                title: Text(
                  option.title,
                  style: TextStyle(
                    color: isDark ? Colors.white : Colors.black87,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  option.subtitle ?? 'Group by ${option.title.toLowerCase()}',
                  style: TextStyle(
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
                value: option.title,
                groupValue: _getSelectedGroupByTitle(),
                onChanged: (value) {
                  setState(() {
                    for (var g in _tempGroupByOptions) {
                      for (var opt in g.options) {
                        opt.value = opt.title == value;
                        if (opt.value && isDateField) {
                          opt.selectedValue ??= 'day';
                        }
                      }
                    }
                  });
                },
                activeColor: widget.primaryColor,
                contentPadding: EdgeInsets.zero,
              ),
              if (option.value && isDateField)
                Padding(
                  padding: const EdgeInsets.only(left: 32, bottom: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['Year', 'Quarter', 'Month', 'Week', 'Day'].map((
                      unit,
                    ) {
                      final selected =
                          option.selectedValue == unit.toLowerCase();
                      return _buildChoiceChip(
                        label: unit,
                        selected: selected,
                        isDark: isDark,
                        fontSize: 12,
                        onSelected: (val) {
                          if (val) {
                            setState(() {
                              option.selectedValue = unit.toLowerCase();
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }

  String? _getSelectedGroupByTitle() {
    for (var group in _tempGroupByOptions) {
      for (var option in group.options) {
        if (option.value) return option.title;
      }
    }
    return null;
  }

  /// The pinned "Clear All" and "Apply" buttons.
  ///
  /// Both apply and close the sheet, but "Apply" stops at a reversed date
  /// range.
  Widget _buildBottomActions(bool isDark, {bool compact = false}) {
    final vertical = compact ? 10.0 : 12.0;
    return Container(
      padding: EdgeInsets.only(
        left: _inset,
        right: _inset,
        bottom: vertical + MediaQuery.of(context).padding.bottom,
        top: vertical,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.grey[50],
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.grey[700]! : Colors.grey[200]!,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: () {
                  for (var group in _tempFilterGroups) {
                    for (var opt in group.options) {
                      opt.value = false;
                      opt.selectedValue = null;
                    }
                  }
                  for (var group in _tempGroupByOptions) {
                    for (var opt in group.options) {
                      opt.value = false;
                      opt.selectedValue = null;
                    }
                  }
                  widget.onApply(_collectValues());
                  Navigator.pop(context);
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  side: BorderSide(color: widget.primaryColor, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  foregroundColor: widget.primaryColor,
                ),
                child: const Text(
                  'Clear All',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  if (!_dateRangesValid()) {
                    CustomSnackbar.showError(
                      context,
                      DateRangeFilterFields.rangeError,
                    );
                    return;
                  }
                  widget.onApply(_collectValues());
                  Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Apply',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
