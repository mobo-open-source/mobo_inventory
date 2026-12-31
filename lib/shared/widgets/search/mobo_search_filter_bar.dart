import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/app_theme.dart';
import '../layout/collapsible_header_layout.dart';

/// An icon button placed inside the search field of a [MoboSearchFilterBar],
/// such as voice search or barcode scanning.
class SearchBarAction {
  final Widget icon;
  final VoidCallback? onTap;
  final String tooltip;

  const SearchBarAction({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });
}

/// The search field and filter button at the top of every list page.
///
/// The field holds the search icon, the text, any [extraActions] and, while
/// there is text, a clear button. The square filter button beside it shows only
/// when [onFilterTap] is set. In dark mode both get a grey outline, because
/// their fill is the same colour as the cards. [readOnly] also disables the
/// actions and the filter button.
class MoboSearchFilterBar extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;

  /// Called as the user types, and with an empty string when they clear the
  /// text.
  final ValueChanged<String>? onChanged;
  final VoidCallback? onFilterTap;

  /// Has no effect on the look of the bar.
  ///
  /// The badge under the bar shows how many filters are on.
  final bool hasActiveFilter;

  /// Icon buttons shown in the field, before the clear button.
  final List<SearchBarAction> extraActions;
  final bool readOnly;

  const MoboSearchFilterBar({
    super.key,
    required this.controller,
    this.hintText = 'Search...',
    this.onChanged,
    this.onFilterTap,
    this.hasActiveFilter = false,
    this.extraActions = const [],
    this.readOnly = false,
  });

  /// Height of the field and side of the filter button.
  static const double height = 48;

  /// The height on a short screen, such as a phone in landscape, which leaves
  /// room for the first card of the list.
  static const double compactHeight = 40;

  /// Corner radius of the field and the filter button.
  static const double radius = AppRadius.md;

  /// Icon colour for the [extraActions].
  static Color actionIconColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Colors.white
      : const Color(0xFF1A1A1A);

  @override
  State<MoboSearchFilterBar> createState() => _MoboSearchFilterBarState();
}

/// Listens to the text, so the clear button shows only while there is some.
class _MoboSearchFilterBarState extends State<MoboSearchFilterBar> {
  static const double _radius = MoboSearchFilterBar.radius;

  /// Soft shadow under the field and the filter button.
  static const List<BoxShadow> _designShadow = AppShadows.search;

  /// Dark-mode outline, painted over the box so it takes no layout space.
  ///
  /// It is transparent in light mode, where the white box already stands out.
  BoxDecoration _restingOutline(bool isDark) => BoxDecoration(
    borderRadius: BorderRadius.circular(_radius),
    border: Border.all(color: AppTheme.restingBorderColor(isDark)),
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(MoboSearchFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_rebuild);
      widget.controller.addListener(_rebuild);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    super.dispose();
  }

  /// Keeps the clear button in step with text the page itself sets.
  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// The control height for the current screen height.
  double get _height => isCompactHeight(context)
      ? MoboSearchFilterBar.compactHeight
      : MoboSearchFilterBar.height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? Colors.grey[850]! : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1E1E1E);
    final hintColor = isDark
        ? Colors.white.withValues(alpha: 0.55)
        : const Color(0xFF99A1AF);
    final iconColor = isDark
        ? Colors.white.withValues(alpha: 0.70)
        : const Color(0xFF99A1AF);

    return Row(
      children: [
        Expanded(
          child: _buildSearchField(
            isDark,
            surface,
            textColor,
            hintColor,
            iconColor,
          ),
        ),
        if (widget.onFilterTap != null) ...[
          const SizedBox(width: 10),
          _buildFilterButton(isDark, surface),
        ],
      ],
    );
  }

  Widget _buildSearchField(
    bool isDark,
    Color surface,
    Color textColor,
    Color hintColor,
    Color iconColor,
  ) {
    final showClear = widget.controller.text.isNotEmpty;
    final hasSuffix = showClear || widget.extraActions.isNotEmpty;

    return Container(
      height: _height,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: _designShadow,
      ),
      foregroundDecoration: _restingOutline(isDark),
      child: TextField(
        controller: widget.controller,
        readOnly: widget.readOnly,
        onChanged: widget.onChanged,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        style: TextStyle(fontSize: 14, color: textColor),
        decoration: InputDecoration(
          isCollapsed: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: (_height - 20) / 2,
          ),
          hintText: widget.hintText,
          hintStyle: TextStyle(
            color: hintColor,
            fontWeight: FontWeight.w400,
            fontSize: 14,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 14, right: 8),
            child: Icon(
              Icons.search,
              size: 22,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 0,
            minHeight: 0,
          ),
          suffixIcon: hasSuffix
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (final action in widget.extraActions)
                      IconButton(
                        splashRadius: 20,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        tooltip: action.tooltip,
                        icon: action.icon,
                        onPressed: widget.readOnly ? null : action.onTap,
                      ),
                    if (showClear)
                      IconButton(
                        splashRadius: 20,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        tooltip: 'Clear search',
                        icon: Icon(
                          HugeIcons.strokeRoundedCancel01,
                          size: 18,
                          color: iconColor,
                        ),
                        onPressed: widget.readOnly
                            ? null
                            : () {
                                widget.controller.clear();
                                widget.onChanged?.call('');
                              },
                      ),
                    const SizedBox(width: 12),
                  ],
                )
              : null,
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          filled: false,
        ),
      ),
    );
  }

  Widget _buildFilterButton(bool isDark, Color surface) {
    return Container(
      width: _height,
      height: _height,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: _designShadow,
      ),
      foregroundDecoration: _restingOutline(isDark),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(_radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(_radius),
          onTap: widget.readOnly ? null : widget.onFilterTap,
          child: Tooltip(
            message: 'Filter & Group By',
            child: Center(
              child: Icon(
                Icons.filter_alt_outlined,
                size: 22,
                color: isDark ? Colors.white70 : const Color(0xFF5F5F5F),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
